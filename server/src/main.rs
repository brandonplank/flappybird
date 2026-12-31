//! The leaderboard server. See the README.

mod admin;
mod api;
mod auth;
mod db;
mod game;
mod mode;
mod names;
mod plist;
mod replay;
#[cfg(test)]
mod tests;

use auth::{Limits, Role};
use axum::http::{HeaderName, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post};
use axum::{Json, Router, middleware};
use db::Db;
use rusqlite::Connection;
use serde_json::{Value, json};
use std::net::SocketAddr;
use std::process::ExitCode;
use std::sync::Arc;
use tokio::sync::Semaphore;

// MARK: App

pub struct Config {
    /// Whether to believe the address that a proxy adds.
    pub is_behind_proxy: bool,
    /// Better scores than this wait for someone to look at them.
    pub review_above: usize,
    pub blocked_names: names::Blocked,
}

pub struct Shared {
    pub db: Db,
    pub config: Config,
    pub limits: Limits,
    /// How many rounds are checked at once.
    pub checks: Arc<Semaphore>,
    pub network_salt: String,
}

pub type App = Arc<Shared>;

fn make_app(db: Db, config: Config) -> rusqlite::Result<App> {
    let cores = std::thread::available_parallelism().map_or(2, usize::from);

    Ok(Arc::new(Shared {
        network_salt: db.network_salt()?,
        db,
        config,
        limits: Limits::default(),
        checks: Arc::new(Semaphore::new(cores)),
    }))
}

/// Runs queries away from the threads that answer requests.
pub async fn blocking<T: Send + 'static>(
    app: &App,
    work: impl FnOnce(&Connection) -> Result<T, Failure> + Send + 'static,
) -> Result<T, Failure> {
    let db = app.db.clone();
    tokio::task::spawn_blocking(move || db.with(work))
        .await
        .unwrap_or_else(|_| Err(Failure::new(500, "internal", "Something went wrong.")))
}

// MARK: Failures

/// An answer that something didn't work. The code is for the app.
#[derive(Debug)]
pub struct Failure {
    status: u16,
    code: &'static str,
    message: String,
    extra: Value,
}

impl Failure {
    pub fn new(status: u16, code: &'static str, message: impl Into<String>) -> Self {
        Self { status, code, message: message.into(), extra: json!({}) }
    }

    pub fn with(mut self, extra: Value) -> Self {
        self.extra = extra;
        self
    }
}

impl From<rusqlite::Error> for Failure {
    fn from(error: rusqlite::Error) -> Self {
        // For the log, not for whoever asked.
        eprintln!("database: {error}");
        Self::new(500, "internal", "Something went wrong.")
    }
}

impl IntoResponse for Failure {
    fn into_response(self) -> Response {
        let status = StatusCode::from_u16(self.status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
        let mut body = json!({
            "error": self.code, "message": self.message, "time": db::now()
        });

        if let (Some(body), Value::Object(extra)) = (body.as_object_mut(), self.extra) {
            body.extend(extra);
        }

        (status, Json(body)).into_response()
    }
}

// MARK: Routes

fn router(app: App) -> Router {
    let game = Router::new()
        .route("/v1/players", post(api::register))
        .route("/v1/me", get(api::me).delete(api::delete_me))
        .route("/v1/me/name", post(api::rename))
        .route("/v1/me/code", post(api::new_code))
        .route("/v1/me/device", delete(api::remove_device))
        .route("/v1/devices", post(api::add_device))
        .route("/v1/scores", get(api::scores))
        .route("/v1/rounds", post(api::new_round))
        .route("/v1/rounds/{id}/score", post(api::submit))
        .route("/v1/scores/{id}/replay", get(api::watch))
        .layer(axum::extract::DefaultBodyLimit::max(auth::LONGEST_BODY))
        .route_layer(middleware::from_fn_with_state(app.clone(), auth::app_only));

    let staff = Router::new()
        .route("/admin/api/me", get(admin::me))
        .route("/admin/api/scores", get(admin::scores))
        .route("/admin/api/scores/{id}/replay", get(admin::replay))
        .route("/admin/api/scores/{id}/{action}", post(admin::change_score))
        .route("/admin/api/players", get(admin::players))
        .route("/admin/api/players/{id}/name", post(admin::rename))
        .route("/admin/api/players/{id}/ban", post(admin::ban))
        .route("/admin/api/bans", get(admin::bans))
        .route("/admin/api/bans/{id}/lift", post(admin::lift))
        .route("/admin/api/audit", get(admin::audit))
        .route("/admin/api/staff", get(admin::staff_list).post(admin::staff_add))
        .route("/admin/api/staff/{id}/{action}", post(admin::staff_change))
        .route("/admin/api/builds", get(admin::builds))
        .route("/admin/api/builds/{id}/{action}", post(admin::build_change))
        .layer(axum::extract::DefaultBodyLimit::max(16 * 1024))
        .route_layer(middleware::from_fn_with_state(app.clone(), auth::staff_only));

    let public = Router::new()
        .route("/public/scores", get(api::public_scores))
        .route_layer(middleware::from_fn_with_state(app.clone(), auth::public));

    let page = |kind: &'static str, content: &'static str| {
        get(move || async move { ([(header::CONTENT_TYPE, kind)], content) })
    };

    Router::new()
        .route("/health", get(|| async { "ok" }))
        .route("/", page("text/html; charset=utf-8", include_str!("../web/index.html")))
        .route("/app.js", page("text/javascript", include_str!("../web/app.js")))
        .route("/style.css", page("text/css", include_str!("../web/style.css")))
        .route("/admin", page("text/html; charset=utf-8", include_str!("../admin/index.html")))
        .route("/admin/app.js", page("text/javascript", include_str!("../admin/app.js")))
        .route("/admin/style.css", page("text/css", include_str!("../admin/style.css")))
        .merge(public)
        .merge(game)
        .merge(staff)
        .layer(middleware::map_response(add_headers))
        .with_state(app)
}

async fn add_headers(mut response: Response) -> Response {
    let headers = response.headers_mut();

    for (name, value) in [
        (header::CACHE_CONTROL, "no-store"),
        (header::X_CONTENT_TYPE_OPTIONS, "nosniff"),
        (header::REFERRER_POLICY, "no-referrer"),
        (
            header::CONTENT_SECURITY_POLICY,
            "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; \
             form-action 'none'; base-uri 'none'; frame-ancestors 'none'",
        ),
        (HeaderName::from_static("x-frame-options"), "DENY"),
    ] {
        headers.insert(name, value.parse().expect("the headers are valid"));
    }

    response
}

// MARK: Command Line

const HELP: &str = "The leaderboard server of Flappy Bird.

  flappy-server serve                      Runs the server.
  flappy-server build add NAME FILE        Lets in builds made with the SCORE_KEY in FILE,
                                           such as ../Local.xcconfig, or - for the input.
  flappy-server build list
  flappy-server build disable ID           Shuts out a build. `enable` lets it back in.
  flappy-server staff add NAME ROLE        Prints the token of a new moderator, admin or owner.
  flappy-server names check                Lists players whose names wouldn't be allowed now.
  flappy-server backup FILE                Copies the database, also while the server runs.
  flappy-server health                     Fails if the server doesn't answer.

Settings, as environment variables:
  FLAPPY_DB            The database (flappy.db)
  FLAPPY_BIND          Where to listen (127.0.0.1:8787)
  FLAPPY_BEHIND_PROXY  1 if a proxy adds X-Forwarded-For. Otherwise anyone could fake it.
  FLAPPY_REVIEW_ABOVE  Better scores wait for approval (300)
  FLAPPY_BLOCKED_NAMES More words that names can't have, separated by commas";

type Outcome = Result<(), Box<dyn std::error::Error>>;

fn setting(name: &str, fallback: &str) -> String {
    std::env::var(name).ok().filter(|value| !value.is_empty()).unwrap_or(fallback.into())
}

#[tokio::main]
async fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().skip(1).collect();

    match run(&arguments.iter().map(String::as_str).collect::<Vec<_>>()).await {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("{error}");
            ExitCode::FAILURE
        }
    }
}

async fn run(arguments: &[&str]) -> Outcome {
    let open = || Db::open(&setting("FLAPPY_DB", "flappy.db"));

    match arguments {
        ["serve"] => serve(open()?).await,
        ["build", "add", name, file] => {
            let file = match *file {
                "-" => std::io::read_to_string(std::io::stdin())?,
                file => std::fs::read_to_string(file)?,
            };
            let key = score_key(&file).ok_or("There is no SCORE_KEY in that file.")?;
            let id = open()?.with(|db| {
                admin::write_log(db, "command line", "build add", name, "")?;
                db::add_build(db, name, key)
            })?;
            println!("Added {name} as {id}.");
            Ok(())
        }
        ["backup", file] => {
            if std::path::Path::new(file).exists() {
                return Err("There already is a file with that name.".into());
            }

            db::back_up(&setting("FLAPPY_DB", "flappy.db"), file)?;
            println!("Saved {file}. It has the keys of the builds, so keep it private.");
            Ok(())
        }
        ["names", "check"] => open()?.with(|db| {
            let blocked = blocked_names();
            let mut statement =
                db.prepare("SELECT id, name FROM players WHERE deleted IS NULL ORDER BY name")?;
            let mut rows = statement.query([])?;

            while let Some(row) = rows.next()? {
                let name: String = row.get(1)?;

                if blocked.has(&name) {
                    println!("{}  {name}", row.get::<_, String>(0)?);
                }
            }

            Ok(())
        }),
        ["health"] => health(),
        ["build", "list"] => open()?.with(|db| {
            let mut statement = db.prepare("SELECT id, name, enabled FROM builds")?;
            let mut rows = statement.query([])?;

            while let Some(row) = rows.next()? {
                let state = if row.get(2)? { "enabled" } else { "disabled" };
                println!("{}  {state}  {}", row.get::<_, String>(0)?, row.get::<_, String>(1)?);
            }

            Ok(())
        }),
        ["build", action @ ("enable" | "disable"), id] => {
            let changed = open()?.with(|db| {
                admin::write_log(db, "command line", &format!("build {action}"), id, "")?;
                db.execute(
                    "UPDATE builds SET enabled = ? WHERE id = ?",
                    rusqlite::params![*action == "enable", id],
                )
            })?;
            if changed == 0 { Err("There is no such build.".into()) } else { Ok(()) }
        }
        ["staff", "add", name, role] => {
            let role = Role::named(role).ok_or("The roles are moderator, admin and owner.")?;
            let token = open()?.with(|db| {
                admin::write_log(db, "command line", "staff add", name, role.name())?;
                auth::add_staff(db, name, role)
            })?;
            println!("{token}\n\nKeep it safe. It can't be shown again.");
            Ok(())
        }
        _ => {
            println!("{HELP}");
            Ok(())
        }
    }
}

/// From a line such as `SCORE_KEY = abc`.
fn score_key(file: &str) -> Option<&str> {
    file.lines()
        .filter_map(|line| line.split_once('='))
        .find(|(name, _)| name.trim() == "SCORE_KEY")
        .map(|(_, key)| key.trim())
        .filter(|key| key.len() >= 16)
}

/// For Docker.
fn health() -> Outcome {
    use std::io::{Read, Write};
    use std::time::Duration;

    let address = setting("FLAPPY_BIND", "127.0.0.1:8787");
    let port: u16 = address.rsplit(':').next().unwrap_or_default().parse()?;
    let mut stream = std::net::TcpStream::connect(("127.0.0.1", port))?;
    stream.set_read_timeout(Some(Duration::from_secs(3)))?;
    stream.write_all(b"GET /health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")?;
    let mut answer = String::new();
    stream.read_to_string(&mut answer)?;

    if answer.starts_with("HTTP/1.1 200") { Ok(()) } else { Err("It isn't healthy.".into()) }
}

/// Ctrl-C, or `docker stop`.
async fn asked_to_stop() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};

        if let Ok(mut terminate) = signal(SignalKind::terminate()) {
            tokio::select! {
                _ = terminate.recv() => {}
                _ = tokio::signal::ctrl_c() => {}
            }
            return;
        }
    }

    let _ = tokio::signal::ctrl_c().await;
}

fn blocked_names() -> names::Blocked {
    names::Blocked::new(&setting("FLAPPY_BLOCKED_NAMES", ""))
}

async fn serve(db: Db) -> Outcome {
    let config = Config {
        is_behind_proxy: setting("FLAPPY_BEHIND_PROXY", "0") == "1",
        review_above: setting("FLAPPY_REVIEW_ABOVE", "300").parse()?,
        blocked_names: blocked_names(),
    };
    let address = setting("FLAPPY_BIND", "127.0.0.1:8787");
    let listener = tokio::net::TcpListener::bind(&address).await?;
    println!("Listening on {address}. The leaderboard is at /, and the panel at /admin.");

    axum::serve(
        listener,
        router(make_app(db, config)?).into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(asked_to_stop())
    .await?;
    Ok(())
}
