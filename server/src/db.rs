//! Everything that is stored, in one SQLite file.

use rusqlite::{Connection, OptionalExtension, Row, params};
use serde::Serialize;
use std::sync::{Arc, Mutex, PoisonError};
use std::time::{SystemTime, UNIX_EPOCH};

pub fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_secs() as i64)
}

/// Letters and digits that nobody can guess.
pub fn random_hex(bytes: usize) -> String {
    let mut buffer = vec![0; bytes];
    getrandom::fill(&mut buffer).expect("the system has no random numbers");
    hex(&buffer)
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[derive(Clone)]
pub struct Db(Arc<Mutex<Connection>>);

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS meta (name TEXT PRIMARY KEY, value TEXT NOT NULL) STRICT;

-- The official builds, and the SCORE_KEY that each was made with.
CREATE TABLE IF NOT EXISTS builds (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, key TEXT NOT NULL,
    enabled INTEGER NOT NULL DEFAULT 1, created INTEGER NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS players (
    id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE,
    public_key TEXT UNIQUE, -- Not used any more. See `devices`.
    created INTEGER NOT NULL, network TEXT NOT NULL, deleted INTEGER
) STRICT;

-- Each device of a player has its own key.
CREATE TABLE IF NOT EXISTS devices (
    public_key TEXT PRIMARY KEY, player TEXT NOT NULL REFERENCES players(id),
    added INTEGER NOT NULL
) STRICT;
CREATE INDEX IF NOT EXISTS devices_player ON devices(player);

-- For adding a device. `used_by` is the key of the device that took it.
CREATE TABLE IF NOT EXISTS codes (
    code TEXT PRIMARY KEY, player TEXT NOT NULL REFERENCES players(id),
    expires INTEGER NOT NULL, used_by TEXT
) STRICT;

CREATE TABLE IF NOT EXISTS rounds (
    id TEXT PRIMARY KEY, player TEXT NOT NULL REFERENCES players(id), seed INTEGER NOT NULL,
    issued INTEGER NOT NULL, expires INTEGER NOT NULL,
    used INTEGER, body_hash TEXT, result TEXT,
    device TEXT NOT NULL DEFAULT ''
) STRICT;
CREATE INDEX IF NOT EXISTS rounds_player ON rounds(player, issued);

-- `board` is the id of the mode.
CREATE TABLE IF NOT EXISTS scores (
    id INTEGER PRIMARY KEY, player TEXT NOT NULL REFERENCES players(id), board TEXT NOT NULL,
    score INTEGER NOT NULL, created INTEGER NOT NULL, build TEXT NOT NULL,
    replay_id TEXT NOT NULL UNIQUE, replay BLOB NOT NULL, seconds REAL NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('live', 'pending', 'removed')), note TEXT NOT NULL
) STRICT;
CREATE INDEX IF NOT EXISTS scores_board ON scores(board, status, score DESC);
CREATE INDEX IF NOT EXISTS scores_player ON scores(player, board);

-- Nothing is deleted from here, so that there is a history. One of player and
-- network is set.
CREATE TABLE IF NOT EXISTS bans (
    id INTEGER PRIMARY KEY, player TEXT REFERENCES players(id), network TEXT,
    reason TEXT NOT NULL, created INTEGER NOT NULL, created_by TEXT NOT NULL,
    expires INTEGER, lifted INTEGER, lifted_by TEXT,
    CHECK ((player IS NULL) <> (network IS NULL))
) STRICT;
CREATE INDEX IF NOT EXISTS bans_player ON bans(player);
CREATE INDEX IF NOT EXISTS bans_network ON bans(network);

CREATE TABLE IF NOT EXISTS staff (
    id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, role TEXT NOT NULL,
    token_hash TEXT NOT NULL UNIQUE, created INTEGER NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS audit (
    id INTEGER PRIMARY KEY, at INTEGER NOT NULL, staff TEXT NOT NULL,
    action TEXT NOT NULL, target TEXT NOT NULL, detail TEXT NOT NULL
) STRICT;

-- Requests that were already made, until they are too old to be accepted.
CREATE TABLE IF NOT EXISTS nonces (nonce TEXT PRIMARY KEY, expires INTEGER NOT NULL) STRICT;
";

/// A ban in force. Needs `:now`.
pub const IN_FORCE: &str = "(b.lifted IS NULL AND (b.expires IS NULL OR b.expires > :now))";

impl Db {
    pub fn open(path: &str) -> rusqlite::Result<Self> {
        make_private(path);
        let mut connection = Connection::open(path)?;
        connection.pragma_update(None, "journal_mode", "WAL")?;
        connection.pragma_update(None, "synchronous", "FULL")?;
        connection.pragma_update(None, "foreign_keys", true)?;
        connection.busy_timeout(std::time::Duration::from_secs(5))?;
        connection.execute_batch(SCHEMA)?;
        update(&mut connection)?;
        connection.execute(
            "INSERT OR IGNORE INTO meta VALUES ('network_salt', ?)",
            [random_hex(32)],
        )?;
        Ok(Self(Arc::new(Mutex::new(connection))))
    }

    /// Runs some queries as one: either all of the changes are kept, or none.
    pub fn with<T, E: From<rusqlite::Error>>(
        &self,
        work: impl FnOnce(&Connection) -> Result<T, E>,
    ) -> Result<T, E> {
        let mut connection = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        let transaction = connection
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let result = work(&transaction)?;
        transaction.commit()?;
        Ok(result)
    }

    pub fn network_salt(&self) -> rusqlite::Result<String> {
        self.with(|db| {
            db.query_row("SELECT value FROM meta WHERE name = 'network_salt'", [], |row| row.get(0))
        })
    }
}

/// Brings a database from before players could have several devices up to date.
fn update(connection: &mut Connection) -> rusqlite::Result<()> {
    let transaction = connection.transaction()?;
    let has_device: bool = transaction.query_row(
        "SELECT EXISTS (SELECT 1 FROM pragma_table_info('rounds') WHERE name = 'device')",
        [],
        |row| row.get(0),
    )?;

    if !has_device {
        transaction.execute("ALTER TABLE rounds ADD COLUMN device TEXT NOT NULL DEFAULT ''", [])?;
    }

    transaction.execute(
        "INSERT OR IGNORE INTO devices
         SELECT public_key, id, created FROM players WHERE public_key IS NOT NULL",
        [],
    )?;
    transaction
        .execute("UPDATE players SET public_key = NULL WHERE public_key IS NOT NULL", [])?;
    transaction.commit()
}

/// The keys of the builds are in there, so only this user may read it. SQLite
/// gives its other files the same permissions.
fn make_private(path: &str) {
    #[cfg(unix)]
    if path != ":memory:" {
        use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};

        let file = std::fs::OpenOptions::new()
            .append(true)
            .create(true)
            .mode(0o600)
            .open(path);

        if let Err(error) =
            file.and_then(|file| file.set_permissions(std::fs::Permissions::from_mode(0o600)))
        {
            eprintln!("Could not make {path} private: {error}");
        }
    }
}

/// Safe while the server runs, unlike copying the file.
pub fn back_up(path: &str, copy: &str) -> rusqlite::Result<()> {
    use rusqlite::OpenFlags;

    let connection = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_WRITE)?;
    connection.busy_timeout(std::time::Duration::from_secs(5))?;
    make_private(copy);
    connection.execute("VACUUM INTO ?", [copy])?;
    Ok(())
}

// MARK: Builds

/// What a build calls itself. It gives nothing away about the key.
pub fn build_id(key: &str) -> String {
    use sha2::{Digest, Sha256};
    hex(&Sha256::digest(format!("flappy build id\n{key}"))[..8])
}

pub fn add_build(db: &Connection, name: &str, key: &str) -> rusqlite::Result<String> {
    let id = build_id(key);
    db.execute(
        "INSERT INTO builds (id, name, key, created) VALUES (?, ?, ?, ?)
         ON CONFLICT (id) DO UPDATE SET name = excluded.name, enabled = 1",
        params![id, name, key, now()],
    )?;
    Ok(id)
}

// MARK: Bans

#[derive(Serialize)]
pub struct ActiveBan {
    pub reason: String,
    pub expires: Option<i64>,
}

pub fn active_ban(
    db: &Connection,
    player: Option<&str>,
    network: &str,
) -> rusqlite::Result<Option<ActiveBan>> {
    db.query_row(
        &format!(
            "SELECT reason, expires FROM bans b
             WHERE (b.player = :player OR b.network = :network) AND {IN_FORCE}
             ORDER BY b.expires IS NOT NULL, b.expires DESC LIMIT 1"
        ),
        rusqlite::named_params! { ":player": player, ":network": network, ":now": now() },
        |row| Ok(ActiveBan { reason: row.get(0)?, expires: row.get(1)? }),
    )
    .optional()
}

// MARK: Ranking

#[derive(Serialize, Debug)]
pub struct Entry {
    pub rank: i64,
    pub score_id: i64,
    pub player_id: String,
    pub name: String,
    pub score: i64,
    pub at: i64,
    /// See `Mode`.
    pub mode: String,
}

fn entry(row: &Row) -> rusqlite::Result<Entry> {
    Ok(Entry {
        rank: row.get(0)?,
        score_id: row.get(1)?,
        player_id: row.get(2)?,
        name: row.get(3)?,
        score: row.get(4)?,
        at: row.get(5)?,
        mode: row.get(6)?,
    })
}

/// The best score of every player who isn't banned, in the modes that count. Whoever got there first is
/// ahead.
fn ranking(filter: &str) -> String {
    format!(
        "WITH best AS (
             SELECT s.id, s.player, s.score, s.created, s.board, ROW_NUMBER() OVER (
                 PARTITION BY s.player ORDER BY s.score DESC, s.created, s.id
             ) AS place
             FROM scores s
             WHERE s.board IN (SELECT value FROM json_each(:modes)) AND s.status = 'live' AND s.created >= :since
               AND NOT EXISTS (SELECT 1 FROM bans b WHERE b.player = s.player AND {IN_FORCE})
         ), ranked AS (
             SELECT ROW_NUMBER() OVER (ORDER BY score DESC, created, id) AS rank,
                    id, player, score, created, board
             FROM best WHERE place = 1
         )
         SELECT r.rank, r.id, r.player, p.name, r.score, r.created, r.board
         FROM ranked r JOIN players p ON p.id = r.player {filter} ORDER BY r.rank"
    )
}

pub fn top(
    db: &Connection,
    modes: &str,
    since: i64,
    offset: i64,
    limit: i64,
) -> rusqlite::Result<Vec<Entry>> {
    db.prepare_cached(&ranking("WHERE r.rank > :offset AND r.rank <= :offset + :limit"))?
        .query_map(
            rusqlite::named_params! {
                ":modes": modes, ":since": since, ":now": now(),
                ":offset": offset, ":limit": limit
            },
            entry,
        )?
        .collect()
}

pub fn rank_of(
    db: &Connection,
    modes: &str,
    since: i64,
    player: &str,
) -> rusqlite::Result<Option<Entry>> {
    db.prepare_cached(&ranking("WHERE r.player = :player"))?
        .query_row(
            rusqlite::named_params! {
                ":modes": modes, ":since": since, ":now": now(), ":player": player
            },
            entry,
        )
        .optional()
}
