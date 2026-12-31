//! Who is asking.
//!
//! Every request from the app proves two things:
//! - It comes from an official build: it has a checksum made with a key derived
//!   from the `SCORE_KEY` that the build was made with.
//! - Who the player is: it is signed with a key that never leaves their device.
//!   A player can have several devices, each with its own key.
//!
//! Both cover the whole request and a time and number that are only good once,
//! so a request that someone recorded is worthless.

use crate::db::{self, now};
use crate::{App, Failure, blocking};
use axum::body::{Body, to_bytes};
use axum::extract::{ConnectInfo, Request, State};
use axum::http::{HeaderMap, header};
use axum::middleware::Next;
use axum::response::Response;
use base64::{Engine, prelude::BASE64_STANDARD};
use ed25519_dalek::{Signature, VerifyingKey};
use hmac::{Hmac, KeyInit, Mac};
use rusqlite::{OptionalExtension, params};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::sync::{Mutex, PoisonError};
use std::time::Instant;

/// How far off the clock of a device can be, in seconds.
const CLOCK_TOLERANCE: i64 = 300;

/// The longest replay. That's more than two hours at 120 frames per second.
pub const LONGEST_BODY: usize = 6 * 1024 * 1024;

#[derive(Clone)]
pub struct Caller {
    pub build: String,
    /// The `SCORE_KEY` of the build.
    pub score_key: String,
    pub player: Option<String>,
    /// The public key of the player's device.
    pub device: Option<String>,
    /// Where the request comes from, in a form that can't be turned back.
    pub network: String,
    /// What was signed, and the signature, for new players.
    pub signed: Vec<u8>,
    pub signature: Vec<u8>,
}

impl Caller {
    pub fn player(&self) -> Result<&str, Failure> {
        self.player.as_deref().ok_or(Failure::new(401, "player_needed", "Sign in first."))
    }
}

pub fn hmac(key: &[u8], message: &[u8]) -> Hmac<Sha256> {
    Hmac::new_from_slice(key).expect("HMAC takes keys of any length").chain_update(message)
}

/// Not the key itself, so that a request can't be passed off as a seal.
pub fn request_key(score_key: &str) -> Vec<u8> {
    hmac(score_key.as_bytes(), b"flappy leaderboard request v1").finalize().into_bytes().to_vec()
}

pub fn verify_signature(public_key: &str, message: &[u8], signature: &[u8]) -> bool {
    let key = BASE64_STANDARD
        .decode(public_key)
        .ok()
        .and_then(|bytes| <[u8; 32]>::try_from(bytes).ok())
        .and_then(|bytes| VerifyingKey::from_bytes(&bytes).ok());

    match (key, Signature::from_slice(signature)) {
        (Some(key), Ok(signature)) => key.verify_strict(message, &signature).is_ok(),
        _ => false,
    }
}

// MARK: Requests From the App

fn denied() -> Failure {
    // The same for every reason. Only an official build knows how to do it right.
    Failure::new(401, "not_official", "Only official builds can use the leaderboard.")
}

pub async fn app_only(
    State(app): State<App>,
    ConnectInfo(address): ConnectInfo<SocketAddr>,
    request: Request,
    next: Next,
) -> Result<Response, Failure> {
    let address = client_address(&app, address, request.headers());
    app.limits.check(&address, "app", 120, 60)?;

    let (mut parts, body) = request.into_parts();
    let get = |name: &str| {
        parts.headers.get(name).and_then(|value| value.to_str().ok()).unwrap_or("").to_owned()
    };
    let (build, time, nonce, player, mac, signature) = (
        get("x-flappy-build"),
        get("x-flappy-time"),
        get("x-flappy-nonce"),
        get("x-flappy-player"),
        get("x-flappy-mac"),
        get("x-flappy-signature"),
    );

    let is_nonce = (16..=64).contains(&nonce.len()) && nonce.bytes().all(|b| b.is_ascii_hexdigit());
    let sent: i64 = time.parse().map_err(|_| denied())?;

    if !is_nonce || build.len() != 16 {
        return Err(denied());
    }

    if (now() - sent).abs() > CLOCK_TOLERANCE {
        return Err(Failure::new(401, "wrong_clock", "The clock of the device is wrong."));
    }

    let score_key: String = blocking(&app, {
        let build = build.clone();
        move |db| {
            Ok(db
                .query_row("SELECT key FROM builds WHERE id = ? AND enabled = 1", [&build], |row| {
                    row.get(0)
                })
                .optional()?)
        }
    })
    .await?
    .ok_or_else(denied)?;

    let bytes = to_bytes(body, LONGEST_BODY)
        .await
        .map_err(|_| Failure::new(413, "too_large", "The request is too large."))?;
    let path = parts.uri.path_and_query().map_or("/", |path| path.as_str());
    let signed = format!(
        "flappy1\n{}\n{path}\n{time}\n{nonce}\n{player}\n{}",
        parts.method,
        db::hex(&Sha256::digest(&bytes))
    )
    .into_bytes();

    let mac = BASE64_STANDARD.decode(mac).map_err(|_| denied())?;
    hmac(&request_key(&score_key), &signed)
        .chain_update(b"\n")
        .chain_update(signature.as_bytes())
        .verify_slice(&mac)
        .map_err(|_| denied())?;

    let signature = BASE64_STANDARD.decode(signature).map_err(|_| denied())?;
    let player = (!player.is_empty()).then_some(player);

    let device = blocking(&app, {
        let (player, signed, signature) = (player.clone(), signed.clone(), signature.clone());
        move |db| {
            let mut device = None;

            if let Some(player) = player {
                let keys: Vec<String> = db
                    .prepare_cached(
                        "SELECT d.public_key FROM devices d JOIN players p ON p.id = d.player
                         WHERE p.id = ? AND p.deleted IS NULL",
                    )?
                    .query_map([&player], |row| row.get(0))?
                    .collect::<Result<_, _>>()?;

                device = keys.into_iter().find(|key| verify_signature(key, &signed, &signature));

                if device.is_none() {
                    return Err(Failure::new(401, "unknown_player", "This player doesn't exist."));
                }
            }

            db.execute("DELETE FROM nonces WHERE expires < ?", [now()])?;
            // Good for as long as its time would be accepted.
            let is_new = db.execute(
                "INSERT OR IGNORE INTO nonces VALUES (?, ?)",
                params![nonce.to_ascii_lowercase(), sent + CLOCK_TOLERANCE + 1],
            )? == 1;

            if is_new { Ok(device) } else { Err(denied()) }
        }
    })
    .await?;

    parts.extensions.insert(Caller {
        build,
        score_key,
        player,
        device,
        network: network(&app, &address),
        signed,
        signature,
    });
    Ok(next.run(Request::from_parts(parts, Body::from(bytes))).await)
}

// MARK: The Website

/// Anyone can look, but not too often.
pub async fn public(
    State(app): State<App>,
    ConnectInfo(address): ConnectInfo<SocketAddr>,
    request: Request,
    next: Next,
) -> Result<Response, Failure> {
    let address = client_address(&app, address, request.headers());
    app.limits.check(&address, "public", 60, 60)?;
    Ok(next.run(request).await)
}

// MARK: Networks

fn client_address(app: &App, address: SocketAddr, headers: &HeaderMap) -> IpAddr {
    // Only the last one was added by our own proxy. The rest can be made up.
    let forwarded = headers
        .get_all("x-forwarded-for")
        .iter()
        .next_back()
        .and_then(|value| value.to_str().ok()?.rsplit(',').next()?.trim().parse().ok());

    let address = forwarded.filter(|_| app.config.is_behind_proxy).unwrap_or(address.ip());

    match address.to_canonical() {
        // A home gets a whole /64.
        IpAddr::V6(address) => {
            IpAddr::V6((u128::from(address) & !u128::from(u64::MAX)).into())
        }
        address => address,
    }
}

fn network(app: &App, address: &IpAddr) -> String {
    db::hex(&hmac(app.network_salt.as_bytes(), address.to_string().as_bytes()).finalize().into_bytes()[..16])
}

// MARK: Limits

/// How often something was done, by address or player.
#[derive(Default)]
pub struct Limits(Mutex<HashMap<String, (Instant, u32)>>);

impl Limits {
    pub fn check(
        &self,
        who: &dyn std::fmt::Display,
        what: &str,
        most: u32,
        seconds: u64,
    ) -> Result<(), Failure> {
        let mut counts = self.0.lock().unwrap_or_else(PoisonError::into_inner);

        if counts.len() > 50_000 {
            counts.retain(|_, (start, _)| start.elapsed().as_secs() < 3600);
        }

        let (start, count) =
            counts.entry(format!("{what} {who}")).or_insert_with(|| (Instant::now(), 0));

        if start.elapsed().as_secs() >= seconds {
            (*start, *count) = (Instant::now(), 0);
        }

        *count += 1;

        if *count > most {
            Err(Failure::new(429, "too_many", "Too many requests. Try again later."))
        } else {
            Ok(())
        }
    }
}

// MARK: Staff

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Role {
    /// Reviews scores and bans players for up to 30 days.
    Moderator,
    /// Also bans forever, bans networks, and sees the log.
    Admin,
    /// Also manages the staff and the official builds.
    Owner,
}

impl Role {
    pub fn name(self) -> &'static str {
        match self {
            Self::Moderator => "moderator",
            Self::Admin => "admin",
            Self::Owner => "owner",
        }
    }

    pub fn named(name: &str) -> Option<Self> {
        [Self::Moderator, Self::Admin, Self::Owner].into_iter().find(|role| role.name() == name)
    }
}

#[derive(Clone)]
pub struct Staff {
    pub name: String,
    pub role: Role,
}

impl Staff {
    pub fn needs(&self, role: Role) -> Result<(), Failure> {
        if self.role >= role {
            Ok(())
        } else {
            Err(Failure::new(403, "not_allowed", "Your role doesn't allow that."))
        }
    }
}

/// Tokens are long and random, so a plain hash is enough to store them safely.
pub fn token_hash(token: &str) -> String {
    db::hex(&Sha256::digest(token))
}

/// Returns the token, which can't be shown again.
pub fn add_staff(db: &rusqlite::Connection, name: &str, role: Role) -> rusqlite::Result<String> {
    let token = format!("flappy_{}", db::random_hex(32));
    db.execute(
        "INSERT INTO staff (name, role, token_hash, created) VALUES (?, ?, ?, ?)",
        params![name, role.name(), token_hash(&token), now()],
    )?;
    Ok(token)
}

pub async fn staff_only(
    State(app): State<App>,
    ConnectInfo(address): ConnectInfo<SocketAddr>,
    mut request: Request,
    next: Next,
) -> Result<Response, Failure> {
    let address = client_address(&app, address, request.headers());
    app.limits.check(&address, "staff", 300, 60)?;

    let hash = request
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok()?.strip_prefix("Bearer "))
        .map(token_hash);
    let staff = blocking(&app, move |db| {
        Ok(db
            .query_row(
                "SELECT name, role FROM staff WHERE token_hash = ?",
                [hash.unwrap_or_default()],
                |row| Ok((row.get(0)?, row.get::<_, String>(1)?)),
            )
            .optional()?)
    })
    .await?
    .and_then(|(name, role)| Some(Staff { name, role: Role::named(&role)? }));

    let Some(staff) = staff else {
        app.limits.check(&address, "staff failures", 10, 600)?;
        return Err(Failure::new(401, "wrong_token", "Wrong token."));
    };

    request.extensions_mut().insert(staff);
    Ok(next.run(request).await)
}
