//! What the app can do.

use crate::auth::{Caller, verify_signature};
use crate::board::{self, Board, FEATURED};
use crate::db::{self, Entry, now};
use crate::replay::{Refusal, Replay};
use crate::{App, Failure, blocking};
use axum::body::Bytes;
use axum::extract::{Path, Query, State};
use axum::{Extension, Json};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

type Answer = Result<Json<Value>, Failure>;

// MARK: Players

#[derive(Deserialize)]
pub struct NewPlayer {
    name: String,
    /// Ed25519, in Base64.
    public_key: String,
}

/// Only what the pixel font has, in one case, so that names can't be mixed up.
pub fn clean_name(name: &str) -> Result<String, Failure> {
    let name = name.split_whitespace().collect::<Vec<_>>().join(" ").to_ascii_uppercase();
    let is_fine = (3..=14).contains(&name.len())
        && name.bytes().all(|b| b.is_ascii_uppercase() || b.is_ascii_digit() || b" -.".contains(&b))
        && name.bytes().any(|b| b.is_ascii_alphanumeric())
        && !name.starts_with("DELETED");

    is_fine.then_some(name).ok_or(Failure::new(
        400,
        "bad_name",
        "Names have 3 to 14 letters, digits, spaces, dots and dashes.",
    ))
}

pub fn name_taken(error: rusqlite::Error) -> Failure {
    match error.sqlite_error_code() {
        Some(rusqlite::ErrorCode::ConstraintViolation) => {
            Failure::new(409, "taken", "That name is taken.")
        }
        _ => error.into(),
    }
}

fn check_ban(db: &Connection, player: Option<&str>, network: &str) -> Result<(), Failure> {
    match db::active_ban(db, player, network)? {
        None => Ok(()),
        Some(ban) => Err(Failure::new(403, "banned", ban.reason).with(json!({
            "expires": ban.expires
        }))),
    }
}

pub async fn register(
    State(app): State<App>,
    Extension(caller): Extension<Caller>,
    body: Bytes,
) -> Answer {
    let new: NewPlayer = parse(&body)?;
    let name = clean_name(&new.name)?;

    // Whoever sends a key has to own it.
    if !verify_signature(&new.public_key, &caller.signed, &caller.signature) {
        return Err(Failure::new(401, "bad_signature", "The request isn't signed with that key."));
    }

    app.limits.check(&caller.network, "register", 5, 3600)?;

    blocking(&app, move |db| {
        check_ban(db, None, &caller.network)?;

        // The answer got lost the last time. The signature shows that it's them.
        let known: Option<String> = db
            .query_row(
                "SELECT id FROM players WHERE public_key = ? AND deleted IS NULL",
                [&new.public_key],
                |row| row.get(0),
            )
            .optional()?;

        if let Some(id) = known {
            check_ban(db, Some(&id), &caller.network)?;
            db.execute("UPDATE players SET name = ? WHERE id = ?", [&name, &id])
                .map_err(name_taken)?;
            return Ok(Json(json!({ "player_id": id, "name": name })));
        }

        let id = db::random_hex(16);
        db.execute(
            "INSERT INTO players (id, name, public_key, created, network) VALUES (?, ?, ?, ?, ?)",
            params![id, name, new.public_key, now(), caller.network],
        )
        .map_err(name_taken)?;
        Ok(Json(json!({ "player_id": id, "name": name })))
    })
    .await
}

pub async fn me(State(app): State<App>, Extension(caller): Extension<Caller>) -> Answer {
    let player = caller.player()?.to_owned();

    blocking(&app, move |db| {
        let name: String =
            db.query_row("SELECT name FROM players WHERE id = ?", [&player], |row| row.get(0))?;
        let ban = db::active_ban(db, Some(&player), &caller.network)?;
        let boards: Vec<String> = db
            .prepare("SELECT DISTINCT board FROM scores WHERE player = ? AND status = 'live'")?
            .query_map([&player], |row| row.get(0))?
            .collect::<Result<_, _>>()?;
        let mut best = Vec::new();

        for id in boards {
            if let Some(board) = Board::parse(&id)
                && let Some(entry) = db::rank_of(db, &board, 0, &player)?
            {
                best.push(json!({ "board": id, "score": entry.score, "rank": entry.rank }));
            }
        }

        Ok(Json(json!({ "player_id": player, "name": name, "ban": ban, "best": best })))
    })
    .await
}

#[derive(Deserialize)]
pub struct NewName {
    name: String,
}

pub async fn rename(
    State(app): State<App>,
    Extension(caller): Extension<Caller>,
    body: Bytes,
) -> Answer {
    let player = caller.player()?.to_owned();
    let name = clean_name(&parse::<NewName>(&body)?.name)?;
    app.limits.check(&player, "rename", 3, 24 * 3600)?;

    blocking(&app, move |db| {
        check_ban(db, Some(&player), &caller.network)?;
        db.execute("UPDATE players SET name = ? WHERE id = ?", [&name, &player])
            .map_err(name_taken)?;
        Ok(Json(json!({ "name": name })))
    })
    .await
}

/// Deletes the player and their scores. A ban outlives it.
pub async fn delete_me(State(app): State<App>, Extension(caller): Extension<Caller>) -> Answer {
    let player = caller.player()?.to_owned();

    blocking(&app, move |db| {
        // The key stays only if it has to be kept out.
        let is_banned = db::active_ban(db, Some(&player), "")?.is_some();
        db.execute("DELETE FROM scores WHERE player = ?", [&player])?;
        db.execute("DELETE FROM rounds WHERE player = ?", [&player])?;
        db.execute(
            "UPDATE players SET name = 'DELETED ' || id, deleted = ?, network = '',
                 public_key = CASE WHEN ? THEN public_key END WHERE id = ?",
            params![now(), is_banned, player],
        )?;
        Ok(Json(json!({ "deleted": true })))
    })
    .await
}

// MARK: Boards

pub async fn boards() -> Json<Value> {
    Json(json!({ "boards": FEATURED, "windows": ["all", "month", "week", "day"] }))
}

#[derive(Deserialize)]
pub struct Page {
    window: Option<String>,
    offset: Option<i64>,
    limit: Option<i64>,
}

#[derive(Serialize)]
pub struct Ranking {
    board: String,
    window: String,
    entries: Vec<Entry>,
    you: Option<Entry>,
}

pub async fn board(
    State(app): State<App>,
    Extension(caller): Extension<Caller>,
    Path(id): Path<String>,
    Query(page): Query<Page>,
) -> Result<Json<Ranking>, Failure> {
    ranking(&app, &id, page, caller.player).await.map(Json)
}

/// For the website: only what it shows.
pub async fn public_board(
    State(app): State<App>,
    Path(id): Path<String>,
    Query(page): Query<Page>,
) -> Answer {
    let ranking = ranking(&app, &id, page, None).await?;
    let entries: Vec<Value> = ranking
        .entries
        .iter()
        .map(|entry| {
            json!({
                "rank": entry.rank, "name": entry.name, "score": entry.score, "at": entry.at
            })
        })
        .collect();

    Ok(Json(json!({ "board": ranking.board, "window": ranking.window, "entries": entries })))
}

async fn ranking(
    app: &App,
    id: &str,
    page: Page,
    player: Option<String>,
) -> Result<Ranking, Failure> {
    let unknown = || Failure::new(404, "unknown_board", "There is no such board.");
    let board = Board::parse(id).ok_or_else(unknown)?;
    let window = page.window.unwrap_or_else(|| "all".into());
    let since = board::window_seconds(&window).ok_or_else(unknown)?;
    let since = since.map_or(0, |seconds| now() - seconds);
    let offset = page.offset.unwrap_or(0).clamp(0, 1_000_000);
    let limit = page.limit.unwrap_or(50).clamp(1, 100);

    blocking(app, move |db| {
        Ok(Ranking {
            board: board.id(),
            window,
            entries: db::top(db, &board, since, offset, limit)?,
            you: match &player {
                Some(player) => db::rank_of(db, &board, since, player)?,
                None => None,
            },
        })
    })
    .await
}

// MARK: Rounds

/// How long a round can be kept before it's played and sent.
const ROUND_LIFE: i64 = 12 * 60 * 60;

/// How many rounds can be open at once. Nobody gets to pick from many levels.
const OPEN_ROUNDS: i64 = 3;

/// The server picks the level, right before it's played. So a round can't be
/// worked out in advance, sent twice, or sent by someone else.
pub async fn new_round(State(app): State<App>, Extension(caller): Extension<Caller>) -> Answer {
    let player = caller.player()?.to_owned();
    app.limits.check(&player, "rounds", 40, 60)?;

    blocking(&app, move |db| {
        check_ban(db, Some(&player), &caller.network)?;

        let mut seed = [0; 8];
        getrandom::fill(&mut seed)
            .map_err(|_| Failure::new(500, "internal", "No random numbers."))?;
        let seed = i64::from_le_bytes(seed);
        let (id, expires) = (db::random_hex(16), now() + ROUND_LIFE);

        db.execute(
            "INSERT INTO rounds (id, player, seed, issued, expires) VALUES (?, ?, ?, ?, ?)",
            params![id, player, seed, now(), expires],
        )?;
        // The oldest ones make room.
        db.execute(
            "DELETE FROM rounds WHERE player = ?1 AND used IS NULL AND id NOT IN (
                 SELECT id FROM rounds WHERE player = ?1 AND used IS NULL
                 ORDER BY issued DESC, rowid DESC LIMIT ?2)",
            params![player, OPEN_ROUNDS],
        )?;
        db.execute("DELETE FROM rounds WHERE expires < ?", [now() - 24 * 3600])?;
        db.execute("UPDATE players SET network = ? WHERE id = ?", [&caller.network, &player])?;

        // Text, because JSON numbers aren't exact everywhere.
        Ok(Json(json!({
            "round_id": id, "seed": (seed as u64).to_string(), "expires": expires
        })))
    })
    .await
}

fn refused() -> Failure {
    Failure::new(422, "refused", "The score couldn't be verified.")
}

pub async fn submit(
    State(app): State<App>,
    Extension(caller): Extension<Caller>,
    Path(round): Path<String>,
    body: Bytes,
) -> Answer {
    let player = caller.player()?.to_owned();
    app.limits.check(&player, "scores", 40, 60)?;
    let body_hash = db::hex(&Sha256::digest(&body));

    // Take the round first, so that there's only one try.
    let taken = blocking(&app, {
        let (player, round, network) = (player.clone(), round.clone(), caller.network.clone());
        move |db| {
            check_ban(db, Some(&player), &network)?;
            take_round(db, &player, &round, &body_hash)
        }
    })
    .await?;

    let (seed, issued) = match taken {
        Taken::Now { seed, issued } => (seed, issued),
        // The answer got lost on the way.
        Taken::Before(result) => return Ok(Json(result)),
    };

    // Flying takes a moment, so only a few at a time.
    let permit = app
        .checks
        .clone()
        .acquire_owned()
        .await
        .map_err(|_| Failure::new(503, "busy", "The server is shutting down."))?;
    let received = now();
    let key = caller.score_key.clone();
    let checked = tokio::task::spawn_blocking(move || {
        let _permit = permit;
        let result = check(&body, seed, received - issued, &key);
        (result, body)
    })
    .await;

    let (replay, body) = match checked {
        Ok((Ok(replay), body)) => (replay, body),
        Ok((Err(reason), _)) => {
            eprintln!("refused: player {player}, round {round}: {reason}");
            return Err(refused());
        }
        Err(_) => {
            eprintln!("refused: player {player}, round {round}: the check crashed");
            return Err(refused());
        }
    };

    let review_above = app.config.review_above;
    blocking(&app, move |db| {
        // They may have been banned in the meantime.
        check_ban(db, Some(&player), &caller.network)?;
        let result = save(db, &player, &caller.build, &replay, &body, review_above)?;
        db.execute(
            "UPDATE rounds SET result = ? WHERE id = ?",
            [&result.to_string(), &round],
        )?;
        Ok(Json(result))
    })
    .await
}

enum Taken {
    Now { seed: u64, issued: i64 },
    Before(Value),
}

fn take_round(
    db: &Connection,
    player: &str,
    round: &str,
    body_hash: &str,
) -> Result<Taken, Failure> {
    let gone = || Failure::new(409, "round_gone", "This round was already sent, or is too old.");
    let (seed, issued, expires, used, hash, result) = db
        .query_row(
            "SELECT seed, issued, expires, used, body_hash, result FROM rounds
             WHERE id = ? AND player = ?",
            [round, player],
            |row| {
                Ok((
                    row.get::<_, i64>(0)? as u64,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, Option<i64>>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, Option<String>>(5)?,
                ))
            },
        )
        .optional()?
        .ok_or_else(gone)?;

    if used.is_some() {
        return result
            .filter(|_| hash.as_deref() == Some(body_hash))
            .and_then(|result| serde_json::from_str(&result).ok())
            .map(Taken::Before)
            .ok_or_else(gone);
    }

    if expires < now() {
        return Err(gone());
    }

    db.execute(
        "UPDATE rounds SET used = ?, body_hash = ? WHERE id = ?",
        params![now(), body_hash, round],
    )?;
    Ok(Taken::Now { seed, issued })
}

fn check(body: &[u8], seed: u64, elapsed: i64, key: &str) -> Result<Replay, String> {
    let describe = |refusal: Refusal| format!("{refusal:?}");
    let replay = Replay::read(body).map_err(describe)?;

    if replay.seed != seed {
        return Err("another level".into());
    }

    replay.check(key.as_bytes()).map_err(describe)?;

    // A second for rounding, as times are in whole seconds.
    if replay.real_seconds() > elapsed as f64 + 1.0 {
        return Err(format!("{:.1} s of play in {elapsed} s", replay.real_seconds()));
    }

    Ok(replay)
}

/// More flaps than this in half a second are more than a finger can do.
const MOST_FLAPS: usize = 8;

fn save(
    db: &Connection,
    player: &str,
    build: &str,
    replay: &Replay,
    body: &[u8],
    review_above: usize,
) -> Result<Value, Failure> {
    let board = replay.board();
    let score = replay.score as i64;
    let answer = |status: &str, rank: Option<i64>| {
        json!({ "status": status, "board": board.id(), "score": score, "rank": rank })
    };

    // Only keep what can show up on a board: the best of the last day.
    let best_today: Option<i64> = db.query_row(
        "SELECT MAX(score) FROM scores
         WHERE player = ? AND board = ? AND status <> 'removed' AND created >= ?",
        params![player, board.id(), now() - 24 * 3600],
        |row| row.get(0),
    )?;

    if score == 0 || best_today.is_some_and(|best| best >= score) {
        let rank = db::rank_of(db, &board, 0, player)?.map(|entry| entry.rank);
        return Ok(answer("not_better", rank));
    }

    let mut notes = Vec::new();

    if replay.score > review_above {
        notes.push(format!("over {review_above} points"));
    }

    if replay.fastest_flaps() > MOST_FLAPS {
        notes.push(format!("{} flaps in half a second", replay.fastest_flaps()));
    }

    let status = if notes.is_empty() { "live" } else { "pending" };
    let is_new = db.execute(
        "INSERT OR IGNORE INTO scores
             (player, board, score, created, build, replay_id, replay, seconds, status, note)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        params![
            player, board.id(), score, now(), build, replay.id, body,
            replay.real_seconds(), status, notes.join(", ")
        ],
    )? == 1;

    if !is_new {
        return Err(refused());
    }

    Ok(answer(status, db::rank_of(db, &board, 0, player)?.map(|entry| entry.rank)))
}

/// Anyone can watch a round that is on a board.
pub async fn watch(State(app): State<App>, Path(id): Path<i64>) -> Result<Vec<u8>, Failure> {
    blocking(&app, move |db| {
        db.query_row(
            &format!(
                "SELECT replay FROM scores s WHERE id = :id AND status = 'live'
                 AND NOT EXISTS (SELECT 1 FROM bans b WHERE b.player = s.player AND {})",
                db::IN_FORCE
            ),
            rusqlite::named_params! { ":id": id, ":now": now() },
            |row| row.get(0),
        )
        .optional()?
        .ok_or(Failure::new(404, "unknown_score", "There is no such score."))
    })
    .await
}

pub fn parse<'a, T: Deserialize<'a>>(body: &'a [u8]) -> Result<T, Failure> {
    serde_json::from_slice(body)
        .map_err(|_| Failure::new(400, "bad_request", "The request isn't complete."))
}
