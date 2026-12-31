//! What the staff can do. Everything that changes something is logged.

use crate::api::{name_taken, parse};
use crate::names::clean_name;
use crate::auth::{Role, Staff, add_staff, token_hash};
use crate::db::{self, now};
use crate::{App, Failure, blocking};
use axum::body::Bytes;
use axum::extract::{Path, Query, State};
use axum::{Extension, Json};
use rusqlite::types::ValueRef;
use rusqlite::{Connection, OptionalExtension, Params, params};
use serde::Deserialize;
use serde_json::{Map, Value, json};

type Answer = Result<Json<Value>, Failure>;

const MODERATOR_DAYS: i64 = 30;
const DAY: i64 = 24 * 60 * 60;
const PAGE: i64 = 100;

fn log(
    db: &Connection,
    staff: &Staff,
    action: &str,
    target: impl ToString,
    detail: &str,
) -> rusqlite::Result<()> {
    write_log(db, &staff.name, action, &target.to_string(), detail)
}

pub fn write_log(
    db: &Connection,
    staff: &str,
    action: &str,
    target: &str,
    detail: &str,
) -> rusqlite::Result<()> {
    db.execute(
        "INSERT INTO audit (at, staff, action, target, detail) VALUES (?, ?, ?, ?, ?)",
        params![now(), staff, action, target, detail],
    )?;
    Ok(())
}

fn missing() -> Failure {
    Failure::new(404, "not_found", "There is no such thing.")
}

/// The rows as objects with the names of the columns.
fn rows(db: &Connection, sql: &str, params: impl Params) -> Result<Value, Failure> {
    let mut statement = db.prepare(sql)?;
    let names: Vec<String> = statement.column_names().map(|name| name.to_string()).collect();
    let rows = statement
        .query_map(params, |row| {
            let mut object = Map::new();

            for (index, name) in names.iter().enumerate() {
                let value = match row.get_ref(index)? {
                    ValueRef::Integer(int) => json!(int),
                    ValueRef::Real(real) => json!(real),
                    ValueRef::Text(text) => json!(String::from_utf8_lossy(text)),
                    _ => Value::Null,
                };
                object.insert(name.clone(), value);
            }

            Ok(Value::Object(object))
        })?
        .collect::<Result<_, _>>()?;
    Ok(Value::Array(rows))
}

pub async fn me(Extension(staff): Extension<Staff>) -> Json<Value> {
    Json(json!({ "name": staff.name, "role": staff.role.name() }))
}

// MARK: Scores

#[derive(Deserialize)]
pub struct ScoreFilter {
    status: Option<String>,
    player: Option<String>,
    board: Option<String>,
}

pub async fn scores(State(app): State<App>, Query(filter): Query<ScoreFilter>) -> Answer {
    blocking(&app, move |db| {
        let rows = rows(
            db,
            "SELECT s.id, s.player, p.name, s.board, s.score, s.created, s.seconds, s.status,
                    s.note, b.name AS build
             FROM scores s JOIN players p ON p.id = s.player LEFT JOIN builds b ON b.id = s.build
             WHERE (?1 IS NULL OR s.status = ?1) AND (?2 IS NULL OR s.player = ?2)
               AND (?3 IS NULL OR s.board = ?3)
             ORDER BY s.id DESC LIMIT ?4",
            params![filter.status, filter.player, filter.board, PAGE],
        )?;
        Ok(Json(rows))
    })
    .await
}

#[derive(Deserialize, Default)]
pub struct Reason {
    #[serde(default)]
    reason: String,
}

fn reason(body: &[u8]) -> Result<String, Failure> {
    let reason = parse::<Reason>(body)?.reason.trim().to_owned();

    if (3..=200).contains(&reason.chars().count()) {
        Ok(reason)
    } else {
        Err(Failure::new(400, "reason_needed", "Give a reason of 3 to 200 characters."))
    }
}

/// `approve` and `restore` put a score on the leaderboard, and `remove` takes it off.
/// It's never deleted, so mistakes can be undone.
pub async fn change_score(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path((id, action)): Path<(i64, String)>,
    body: Bytes,
) -> Answer {
    let (from, to, note) = match action.as_str() {
        "approve" => ("pending", "live", None),
        "restore" => ("removed", "live", None),
        "remove" => ("", "removed", Some(reason(&body)?)),
        _ => return Err(missing()),
    };

    blocking(&app, move |db| {
        let changed = db.execute(
            "UPDATE scores SET status = ?1, note = COALESCE(?2, note)
             WHERE id = ?3 AND status <> ?1 AND (?4 = '' OR status = ?4)",
            params![to, note, id, from],
        )?;

        if changed == 0 {
            return Err(missing());
        }

        log(db, &staff, &format!("score {action}"), id, note.as_deref().unwrap_or(""))?;
        Ok(Json(json!({ "status": to })))
    })
    .await
}

/// To watch it in the game.
pub async fn replay(State(app): State<App>, Path(id): Path<i64>) -> Result<Vec<u8>, Failure> {
    blocking(&app, move |db| {
        db.query_row("SELECT replay FROM scores WHERE id = ?", [id], |row| row.get(0))
            .optional()?
            .ok_or_else(missing)
    })
    .await
}

// MARK: Players

#[derive(Deserialize)]
pub struct Search {
    #[serde(default)]
    q: String,
}

pub async fn players(State(app): State<App>, Query(search): Query<Search>) -> Answer {
    blocking(&app, move |db| {
        let rows = rows(
            db,
            &format!(
                "SELECT p.id, p.name, p.created, p.deleted,
                    (SELECT COUNT(*) FROM scores s WHERE s.player = p.id) AS scores,
                    (SELECT COUNT(*) FROM players o WHERE o.network = p.network AND o.id <> p.id
                        AND p.network <> '') AS same_network,
                    EXISTS (SELECT 1 FROM bans b WHERE b.player = p.id AND {}) AS banned
                 FROM players p WHERE instr(p.name, :query) > 0 OR p.id = lower(:query)
                 ORDER BY p.created DESC LIMIT :limit",
                db::IN_FORCE
            ),
            rusqlite::named_params! {
                ":query": search.q.trim().to_ascii_uppercase(), ":now": now(), ":limit": PAGE
            },
        )?;
        Ok(Json(rows))
    })
    .await
}

#[derive(Deserialize)]
pub struct NewName {
    name: String,
}

pub async fn rename(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path(id): Path<String>,
    body: Bytes,
) -> Answer {
    let name = clean_name(&parse::<NewName>(&body)?.name, &app.config.blocked_names)?;

    blocking(&app, move |db| {
        let old: String = db
            .query_row("SELECT name FROM players WHERE id = ? AND deleted IS NULL", [&id], |row| {
                row.get(0)
            })
            .optional()?
            .ok_or_else(missing)?;
        db.execute("UPDATE players SET name = ? WHERE id = ?", [&name, &id]).map_err(name_taken)?;
        log(db, &staff, "player rename", &id, &format!("{old} -> {name}"))?;
        Ok(Json(json!({ "name": name })))
    })
    .await
}

// MARK: Bans

#[derive(Deserialize)]
pub struct NewBan {
    /// Nil for forever.
    days: Option<i64>,
    /// Also keeps new players from the same address out.
    #[serde(default)]
    network: bool,
}

pub async fn ban(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path(player): Path<String>,
    body: Bytes,
) -> Answer {
    let reason = reason(&body)?;
    let new: NewBan = parse(&body)?;

    if new.days.is_some_and(|days| !(1..=3650).contains(&days)) {
        return Err(Failure::new(400, "bad_days", "A ban lasts 1 to 3650 days, or forever."));
    }

    if new.network || new.days.is_none_or(|days| days > MODERATOR_DAYS) {
        staff.needs(Role::Admin)?;
    }

    blocking(&app, move |db| {
        let network: String = db
            .query_row("SELECT network FROM players WHERE id = ?", [&player], |row| row.get(0))
            .optional()?
            .ok_or_else(missing)?;
        let expires = new.days.map(|days| now() + days * DAY);
        let insert = |player: Option<&str>, network: Option<&str>| {
            db.execute(
                "INSERT INTO bans (player, network, reason, created, created_by, expires)
                 VALUES (?, ?, ?, ?, ?, ?)",
                params![player, network, reason, now(), staff.name, expires],
            )
        };

        insert(Some(&player), None)?;

        if new.network && !network.is_empty() {
            insert(None, Some(&network))?;
        }

        let length = new.days.map_or("forever".into(), |days| format!("{days} days"));
        let kind = if new.network { "player and network ban" } else { "player ban" };
        log(db, &staff, kind, &player, &format!("{length}: {reason}"))?;
        Ok(Json(json!({ "expires": expires })))
    })
    .await
}

#[derive(Deserialize)]
pub struct BanFilter {
    #[serde(default)]
    all: bool,
}

/// The ban list.
pub async fn bans(State(app): State<App>, Query(filter): Query<BanFilter>) -> Answer {
    blocking(&app, move |db| {
        let rows = rows(
            db,
            &format!(
                "SELECT b.id, b.player, p.name, b.network IS NOT NULL AS is_network, b.reason,
                        b.created, b.created_by, b.expires, b.lifted, b.lifted_by,
                        {force} AS active
                 FROM bans b LEFT JOIN players p ON p.id = b.player
                 WHERE :all OR {force} ORDER BY b.id DESC LIMIT 500",
                force = db::IN_FORCE
            ),
            rusqlite::named_params! { ":all": filter.all, ":now": now() },
        )?;
        Ok(Json(rows))
    })
    .await
}

pub async fn lift(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path(id): Path<i64>,
) -> Answer {
    blocking(&app, move |db| {
        let (is_network, created, expires) = db
            .query_row(
                &format!(
                    "SELECT network IS NOT NULL, created, expires FROM bans b
                     WHERE id = :id AND {}",
                    db::IN_FORCE
                ),
                rusqlite::named_params! { ":id": id, ":now": now() },
                |row| Ok((row.get::<_, bool>(0)?, row.get::<_, i64>(1)?, row.get::<_, Option<i64>>(2)?)),
            )
            .optional()?
            .ok_or_else(missing)?;

        // Not what a moderator couldn't have done.
        if is_network || expires.is_none_or(|expires| expires - created > MODERATOR_DAYS * DAY) {
            staff.needs(Role::Admin)?;
        }

        db.execute(
            "UPDATE bans SET lifted = ?, lifted_by = ? WHERE id = ?",
            params![now(), staff.name, id],
        )?;
        log(db, &staff, "ban lift", id, "")?;
        Ok(Json(json!({ "lifted": true })))
    })
    .await
}

// MARK: Log

pub async fn audit(State(app): State<App>, Extension(staff): Extension<Staff>) -> Answer {
    staff.needs(Role::Admin)?;
    blocking(&app, |db| {
        rows(db, "SELECT at, staff, action, target, detail FROM audit ORDER BY id DESC LIMIT 500", [])
            .map(Json)
    })
    .await
}

// MARK: Staff

pub async fn staff_list(State(app): State<App>, Extension(staff): Extension<Staff>) -> Answer {
    staff.needs(Role::Owner)?;
    blocking(&app, |db| {
        rows(db, "SELECT id, name, role, created FROM staff ORDER BY id", []).map(Json)
    })
    .await
}

#[derive(Deserialize)]
pub struct NewStaff {
    name: String,
    role: String,
}

fn role(name: &str) -> Result<Role, Failure> {
    Role::named(name)
        .ok_or(Failure::new(400, "bad_role", "The roles are moderator, admin and owner."))
}

pub async fn staff_add(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    body: Bytes,
) -> Answer {
    staff.needs(Role::Owner)?;
    let new: NewStaff = parse(&body)?;
    let (name, role) = (new.name.trim().to_owned(), role(&new.role)?);

    if !(2..=30).contains(&name.chars().count()) {
        return Err(Failure::new(400, "bad_name", "Names have 2 to 30 characters."));
    }

    blocking(&app, move |db| {
        let token = add_staff(db, &name, role).map_err(name_taken)?;
        log(db, &staff, "staff add", &name, role.name())?;
        Ok(Json(json!({ "token": token })))
    })
    .await
}

#[derive(Deserialize)]
pub struct NewRole {
    role: String,
}

/// `role`, `token` for a new one, and `remove`. There is always an owner left.
pub async fn staff_change(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path((id, action)): Path<(i64, String)>,
    body: Bytes,
) -> Answer {
    staff.needs(Role::Owner)?;

    blocking(&app, move |db| {
        let name: String = db
            .query_row("SELECT name FROM staff WHERE id = ?", [id], |row| row.get(0))
            .optional()?
            .ok_or_else(missing)?;
        let mut answer = json!({});
        let mut detail = "";

        match action.as_str() {
            "role" => {
                let role = role(&parse::<NewRole>(&body)?.role)?;
                db.execute("UPDATE staff SET role = ? WHERE id = ?", params![role.name(), id])?;
                detail = role.name();
            }
            "token" => {
                let token = format!("flappy_{}", db::random_hex(32));
                db.execute(
                    "UPDATE staff SET token_hash = ? WHERE id = ?",
                    params![token_hash(&token), id],
                )?;
                answer = json!({ "token": token });
            }
            "remove" => {
                db.execute("DELETE FROM staff WHERE id = ?", [id])?;
            }
            _ => return Err(missing()),
        }

        let owners: i64 =
            db.query_row("SELECT COUNT(*) FROM staff WHERE role = 'owner'", [], |row| row.get(0))?;

        // Failing takes the change back.
        if owners == 0 {
            return Err(Failure::new(409, "last_owner", "There has to be an owner."));
        }

        log(db, &staff, &format!("staff {action}"), name, detail)?;
        Ok(Json(answer))
    })
    .await
}

// MARK: Builds

pub async fn builds(State(app): State<App>, Extension(staff): Extension<Staff>) -> Answer {
    staff.needs(Role::Owner)?;
    // Never the key.
    blocking(&app, |db| {
        rows(db, "SELECT id, name, enabled, created FROM builds ORDER BY created DESC", []).map(Json)
    })
    .await
}

/// `enable` and `disable`, for when the key of a build got out.
pub async fn build_change(
    State(app): State<App>,
    Extension(staff): Extension<Staff>,
    Path((id, action)): Path<(String, String)>,
) -> Answer {
    staff.needs(Role::Owner)?;
    let is_enabled = match action.as_str() {
        "enable" => true,
        "disable" => false,
        _ => return Err(missing()),
    };

    blocking(&app, move |db| {
        if db.execute("UPDATE builds SET enabled = ? WHERE id = ?", params![is_enabled, id])? == 0 {
            return Err(missing());
        }

        log(db, &staff, &format!("build {action}"), &id, "")?;
        Ok(Json(json!({ "enabled": is_enabled })))
    })
    .await
}
