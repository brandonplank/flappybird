//! Goes through the whole server, as the app and the staff do.

use crate::auth::{Role, add_staff, hmac, request_key};
use crate::db::{self, Db, now};
use crate::{App, Config, make_app, router};
use axum::Router;
use axum::body::{Body, to_bytes};
use axum::extract::ConnectInfo;
use axum::http::Request;
use base64::{Engine, prelude::BASE64_STANDARD};
use ed25519_dalek::{Signer, SigningKey};
use hmac::Mac;
use rusqlite::params;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::net::SocketAddr;
use tower::ServiceExt;

/// The key of the build that recorded the fixtures.
const KEY: &str = "testkey";

struct Server {
    app: App,
    router: Router,
}

#[derive(Clone)]
struct Player {
    key: SigningKey,
    id: String,
    address: [u8; 4],
}

fn fixture(name: &str) -> Vec<u8> {
    std::fs::read(format!("{}/tests/fixtures/{name}.flappyreplay", env!("CARGO_MANIFEST_DIR")))
        .unwrap()
}

impl Server {
    fn new(review_above: usize) -> Self {
        let db = Db::open(":memory:").unwrap();
        db.with(|db| db::add_build(db, "test", KEY)).unwrap();
        let app = make_app(db, Config { is_behind_proxy: false, review_above, blocked_names: Default::default() }).unwrap();
        Self { router: router(app.clone()), app }
    }

    async fn send(&self, request: Request<Body>) -> (u16, Value) {
        let response = self.router.clone().oneshot(request).await.unwrap();
        let status = response.status().as_u16();
        let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
        (status, serde_json::from_slice(&body).unwrap_or(Value::Null))
    }

    async fn ask(&self, player: &Player, method: &str, path: &str, body: &[u8]) -> (u16, Value) {
        self.send(signed(player, method, path, body, KEY, now(), &db::random_hex(16))).await
    }

    async fn join(&self, name: &str, number: u8) -> Player {
        let mut player = Player {
            key: SigningKey::from_bytes(&[number; 32]),
            id: String::new(),
            address: [10, 0, 0, number],
        };
        let (status, answer) = self.register(&player, name).await;
        assert_eq!(status, 200, "{answer}");
        player.id = answer["player_id"].as_str().unwrap().into();
        player
    }

    async fn register(&self, player: &Player, name: &str) -> (u16, Value) {
        let public_key = BASE64_STANDARD.encode(player.key.verifying_key());
        let body = json!({ "name": name, "public_key": public_key }).to_string();
        self.ask(player, "POST", "/v1/players", body.as_bytes()).await
    }

    /// A round on the level of a fixture, that started a while ago.
    fn round(&self, player: &Player, replay: &[u8], seconds_ago: i64) -> String {
        let seed = crate::replay::Replay::read(replay).unwrap().seed as i64;
        let id = db::random_hex(16);
        self.app
            .db
            .with(|db| {
                db.execute(
                    "INSERT INTO rounds (id, player, seed, issued, expires) VALUES (?, ?, ?, ?, ?)",
                    params![id, player.id, seed, now() - seconds_ago, now() + 1000],
                )
            })
            .unwrap();
        id
    }

    async fn submit(&self, player: &Player, name: &str) -> (u16, Value) {
        let replay = fixture(name);
        let round = self.round(player, &replay, 600);
        self.ask(player, "POST", &format!("/v1/rounds/{round}/score"), &replay).await
    }

    async fn ranking(&self, player: &Player, filter: &str) -> Vec<String> {
        let (status, answer) = self.ask(player, "GET", &format!("/v1/scores?{filter}"), b"").await;
        assert_eq!(status, 200, "{answer}");
        let entries = answer["entries"].as_array().unwrap();
        entries.iter().map(|entry| entry["name"].as_str().unwrap().to_owned()).collect()
    }

    fn hire(&self, name: &str, role: Role) -> String {
        self.app.db.with(|db| add_staff(db, name, role)).unwrap()
    }

    async fn staff(&self, token: &str, method: &str, path: &str, body: Value) -> (u16, Value) {
        let mut request = Request::builder()
            .method(method)
            .uri(format!("/admin/api/{path}"))
            .header("authorization", format!("Bearer {token}"))
            .body(Body::from(body.to_string()))
            .unwrap();
        request.extensions_mut().insert(ConnectInfo(SocketAddr::from(([10, 1, 0, 1], 1))));
        self.send(request).await
    }
}

fn signed(
    player: &Player,
    method: &str,
    path: &str,
    body: &[u8],
    key: &str,
    time: i64,
    nonce: &str,
) -> Request<Body> {
    let text = format!(
        "flappy1\n{method}\n{path}\n{time}\n{nonce}\n{}\n{}",
        player.id,
        db::hex(&Sha256::digest(body))
    );
    let signature = BASE64_STANDARD.encode(player.key.sign(text.as_bytes()).to_bytes());
    let mac = hmac(&request_key(key), format!("{text}\n{signature}").as_bytes());
    let mut request = Request::builder()
        .method(method)
        .uri(path)
        .header("x-flappy-build", db::build_id(key))
        .header("x-flappy-time", time.to_string())
        .header("x-flappy-nonce", nonce)
        .header("x-flappy-player", &player.id)
        .header("x-flappy-signature", signature)
        .header("x-flappy-mac", BASE64_STANDARD.encode(mac.finalize().into_bytes()))
        .body(Body::from(body.to_vec()))
        .unwrap();
    request.extensions_mut().insert(ConnectInfo(SocketAddr::from((player.address, 1))));
    request
}

fn code(answer: &(u16, Value)) -> (u16, &str) {
    (answer.0, answer.1["error"].as_str().unwrap_or(""))
}

const ORIGINAL: &str = "physics=original&pipes=still&speed=1&speed_up=off&gap=normal&spacing=normal";

#[tokio::test]
async fn ranks_real_rounds() {
    let server = Server::new(300);
    let (ann, bob) = (server.join("Ann", 1).await, server.join("bob", 2).await);

    let (status, answer) = server.submit(&ann, "original").await;
    assert_eq!((status, &answer["status"], &answer["rank"]), (200, &json!("live"), &json!(1)));

    for (name, mode, filter) in [
        ("classic", "classic-still-1-normal-normal", "physics=classic"),
        ("legacy-fast", "legacy-still-2up-wide-normal", "speed_up=on&pipes=still"),
        ("original-moving", "original-moving-2up-wide-far", "gap=wide&spacing=far"),
    ] {
        let (status, answer) = server.submit(&bob, name).await;
        assert_eq!((status, &answer["mode"]), (200, &json!(mode)));
        let path = format!("/v1/scores?{filter}");
        let (_, answer) = server.ask(&bob, "GET", &path, b"").await;
        assert_eq!((&answer["you"]["rank"], &answer["you"]["mode"]), (&json!(1), &json!(mode)));
    }

    // Everyone once, with the best of all modes.
    let (_, answer) = server.ask(&ann, "GET", "/v1/scores", b"").await;
    let entries = answer["entries"].as_array().unwrap();
    assert_eq!(entries.len(), 2);
    assert_eq!((&entries[0]["name"], &answer["you"]["rank"]), (&json!("BOB"), &json!(2)));
    assert_eq!(entries[0]["mode"], "original-moving-2up-wide-far");

    assert_eq!(server.ranking(&bob, ORIGINAL).await, ["ANN"]);
    assert!(server.ranking(&bob, "gap=narrow").await.is_empty());
    let path = format!("/v1/scores?{ORIGINAL}&window=day&limit=1");
    assert_eq!(server.ask(&ann, "GET", &path, b"").await.1["you"]["rank"], 1);
    for path in ["/v1/scores?gap=huge", "/v1/scores?window=year"] {
        assert_eq!(code(&server.ask(&ann, "GET", path, b"").await), (400, "unknown_filter"));
    }

    // Someone else can't send the same round as theirs.
    assert_eq!(code(&server.submit(&bob, "original").await), (422, "refused"));

    // Deleting a player takes their scores along.
    assert_eq!(server.ask(&ann, "DELETE", "/v1/me", b"").await.0, 200);
    assert!(server.ranking(&bob, ORIGINAL).await.is_empty());
    assert_eq!(code(&server.ask(&ann, "GET", "/v1/me", b"").await), (401, "unknown_player"));
}

#[tokio::test]
async fn only_takes_a_round_once_and_on_its_level() {
    let server = Server::new(300);
    let (ann, bob) = (server.join("Ann", 1).await, server.join("Bob", 2).await);
    let replay = fixture("original");
    let score = |round: &str| format!("/v1/rounds/{round}/score");

    // Another level.
    let (_, new) = server.ask(&ann, "POST", "/v1/rounds", b"").await;
    let path = score(new["round_id"].as_str().unwrap());
    assert_eq!(code(&server.ask(&ann, "POST", &path, &replay).await), (422, "refused"));
    // There's only one try.
    assert_eq!(code(&server.ask(&ann, "POST", &path, &replay).await), (409, "round_gone"));

    // Played faster than possible.
    let path = score(&server.round(&ann, &replay, 2));
    assert_eq!(code(&server.ask(&ann, "POST", &path, &replay).await), (422, "refused"));

    // The round of someone else.
    let path = score(&server.round(&ann, &replay, 600));
    assert_eq!(code(&server.ask(&bob, "POST", &path, &replay).await), (409, "round_gone"));

    // Sent again because the answer got lost.
    let first = server.ask(&ann, "POST", &path, &replay).await;
    assert_eq!(first.0, 200);
    assert_eq!(server.ask(&ann, "POST", &path, &replay).await, first);

    // Only a few can be open.
    for _ in 0..6 {
        assert_eq!(server.ask(&bob, "POST", "/v1/rounds", b"").await.0, 200);
    }
    let open: i64 = server
        .app
        .db
        .with(|db| {
            db.query_row("SELECT COUNT(*) FROM rounds WHERE player = ?", [&bob.id], |row| row.get(0))
        })
        .unwrap();
    assert_eq!(open, 3);
}

#[tokio::test]
async fn only_lets_official_builds_in() {
    let server = Server::new(300);
    let ann = server.join("Ann", 1).await;
    let nonce = db::random_hex(16);
    let send = |request| server.send(request);

    // Another build.
    let request = signed(&ann, "GET", "/v1/me", b"", "some other key", now(), &nonce);
    assert_eq!(code(&send(request).await), (401, "not_official"));

    // It says that it's official, without the key.
    let mut request = signed(&ann, "GET", "/v1/me", b"", "some other key", now(), &nonce);
    request.headers_mut().insert("x-flappy-build", db::build_id(KEY).parse().unwrap());
    assert_eq!(code(&send(request).await), (401, "not_official"));

    // Recorded and sent again.
    let request = || signed(&ann, "GET", "/v1/me", b"", KEY, now(), &nonce);
    assert_eq!(send(request()).await.0, 200);
    assert_eq!(code(&send(request()).await), (401, "not_official"));

    // Too old.
    let request = signed(&ann, "GET", "/v1/me", b"", KEY, now() - 1000, &db::random_hex(16));
    assert_eq!(code(&send(request).await), (401, "wrong_clock"));

    // Changed on the way.
    let mut request = signed(&ann, "GET", "/v1/me", b"", KEY, now(), &db::random_hex(16));
    *request.uri_mut() = "/v1/scores".parse().unwrap();
    assert_eq!(code(&send(request).await), (401, "not_official"));

    // As someone else.
    let thief = Player { key: SigningKey::from_bytes(&[9; 32]), ..ann.clone() };
    assert_eq!(code(&server.ask(&thief, "GET", "/v1/me", b"").await), (401, "unknown_player"));

    // Shut out.
    let owner = server.hire("Owner", Role::Owner);
    let path = format!("builds/{}/disable", db::build_id(KEY));
    assert_eq!(server.staff(&owner, "POST", &path, json!({})).await.0, 200);
    assert_eq!(code(&server.ask(&ann, "GET", "/v1/me", b"").await), (401, "not_official"));

    // The key is never shown.
    let builds = server.staff(&owner, "GET", "builds", json!({})).await.1.to_string();
    assert!(builds.contains("test") && !builds.contains(KEY));
}

#[tokio::test]
async fn bans_and_lifts() {
    let server = Server::new(300);
    let (ann, bob) = (server.join("Ann", 1).await, server.join("Bob", 2).await);
    let moderator = server.hire("Mo", Role::Moderator);
    let admin = server.hire("Ada", Role::Admin);
    server.submit(&ann, "original").await;

    let path = format!("players/{}/ban", ann.id);
    let ban = |days: Value, network: bool| json!({ "reason": "a bot", "days": days, "network": network });

    // What a moderator can't do.
    for body in [ban(json!(31), false), ban(Value::Null, false), ban(json!(7), true)] {
        assert_eq!(code(&server.staff(&moderator, "POST", &path, body).await), (403, "not_allowed"));
    }
    let no_reason = json!({ "days": 7 });
    assert_eq!(server.staff(&moderator, "POST", &path, no_reason).await.0, 400);

    assert_eq!(server.staff(&moderator, "POST", &path, ban(json!(7), false)).await.0, 200);
    assert!(server.ranking(&bob, ORIGINAL).await.is_empty());
    let refused = server.ask(&ann, "POST", "/v1/rounds", b"").await;
    assert_eq!(code(&refused), (403, "banned"));
    assert_eq!(refused.1["message"], "a bot");
    assert_eq!(code(&server.submit(&ann, "classic").await), (403, "banned"));

    // The ban list. Lifting brings the scores back.
    let (_, bans) = server.staff(&moderator, "GET", "bans", json!({})).await;
    assert_eq!((&bans[0]["name"], &bans[0]["created_by"]), (&json!("ANN"), &json!("Mo")));
    let lift = format!("bans/{}/lift", bans[0]["id"]);
    assert_eq!(server.staff(&moderator, "POST", &lift, json!({})).await.0, 200);
    assert_eq!(server.ranking(&bob, ORIGINAL).await, ["ANN"]);
    assert_eq!(server.staff(&admin, "GET", "bans", json!({})).await.1, json!([]));
    assert_eq!(server.staff(&admin, "GET", "bans?all=true", json!({})).await.1[0]["lifted_by"], "Mo");

    // With the network, a new player doesn't help.
    assert_eq!(server.staff(&admin, "POST", &path, ban(Value::Null, true)).await.0, 200);
    let again = Player { key: SigningKey::from_bytes(&[7; 32]), id: String::new(), ..ann.clone() };
    assert_eq!(code(&server.register(&again, "Ann2").await), (403, "banned"));

    // Only an admin can lift that one.
    let (_, bans) = server.staff(&admin, "GET", "bans", json!({})).await;
    let lift = format!("bans/{}/lift", bans[0]["id"]);
    assert_eq!(server.staff(&moderator, "POST", &lift, json!({})).await.0, 403);

    // A banned player can't start over by deleting themselves.
    assert_eq!(server.ask(&ann, "DELETE", "/v1/me", b"").await.0, 200);
    let elsewhere = Player { id: String::new(), address: [10, 0, 0, 99], ..ann.clone() };
    assert_eq!(code(&server.register(&elsewhere, "Ann3").await), (403, "banned"));
}

#[tokio::test]
async fn reviews_and_removes_scores() {
    let server = Server::new(5);
    let ann = server.join("Ann", 1).await;
    let moderator = server.hire("Mo", Role::Moderator);
    let admin = server.hire("Ada", Role::Admin);

    // High scores wait.
    assert_eq!(server.submit(&ann, "original").await.1["status"], "pending");
    assert!(server.ranking(&ann, ORIGINAL).await.is_empty());
    let (_, scores) = server.staff(&moderator, "GET", "scores?status=pending", json!({})).await;
    let id = scores[0]["id"].as_i64().unwrap();
    let change = |action: &str| format!("scores/{id}/{action}");

    assert_eq!(server.staff(&moderator, "POST", &change("approve"), json!({})).await.0, 200);
    assert_eq!(server.ranking(&ann, ORIGINAL).await, ["ANN"]);
    assert_eq!(server.staff(&moderator, "POST", &change("remove"), json!({})).await.0, 400);
    let reason = json!({ "reason": "not real" });
    assert_eq!(server.staff(&moderator, "POST", &change("remove"), reason).await.0, 200);
    assert!(server.ranking(&ann, ORIGINAL).await.is_empty());
    assert_eq!(server.ask(&ann, "GET", &format!("/v1/scores/{id}/replay"), b"").await.0, 404);
    assert_eq!(server.staff(&moderator, "POST", &change("restore"), json!({})).await.0, 200);
    assert_eq!(server.ranking(&ann, ORIGINAL).await, ["ANN"]);

    // Everything is in the log, which moderators don't see.
    assert_eq!(server.staff(&moderator, "GET", "audit", json!({})).await.0, 403);
    let (_, log) = server.staff(&admin, "GET", "audit", json!({})).await;
    let actions: Vec<_> = log.as_array().unwrap().iter().map(|r| r["action"].as_str().unwrap()).collect();
    assert_eq!(actions, ["score restore", "score remove", "score approve"]);
}

#[tokio::test]
async fn manages_staff() {
    let server = Server::new(300);
    let owner = server.hire("Owner", Role::Owner);
    let admin = server.hire("Ada", Role::Admin);
    let new = json!({ "name": "Mo", "role": "moderator" });

    assert_eq!(server.staff("wrong", "GET", "me", json!({})).await.0, 401);
    assert_eq!(server.staff(&admin, "POST", "staff", new.clone()).await.0, 403);
    assert_eq!(server.staff(&admin, "GET", "builds", json!({})).await.0, 403);

    let (_, answer) = server.staff(&owner, "POST", "staff", new).await;
    let moderator = answer["token"].as_str().unwrap().to_owned();
    assert_eq!(server.staff(&moderator, "GET", "me", json!({})).await.1["role"], "moderator");

    assert_eq!(server.staff(&owner, "POST", "staff/3/remove", json!({})).await.0, 200);
    assert_eq!(server.staff(&moderator, "GET", "me", json!({})).await.0, 401);

    // There is always an owner.
    for (action, body) in [("remove", json!({})), ("role", json!({ "role": "admin" }))] {
        let answer = server.staff(&owner, "POST", &format!("staff/1/{action}"), body).await;
        assert_eq!(code(&answer), (409, "last_owner"));
    }
    assert_eq!(server.staff(&owner, "GET", "me", json!({})).await.1["role"], "owner");
}

#[tokio::test]
async fn checks_names() {
    let server = Server::new(300);
    let fan = server.join("Flappy  fan", 1).await;
    let rename = |name: &str| json!({ "name": name }).to_string().into_bytes();
    let answer = server.ask(&fan, "POST", "/v1/me/name", &rename("SH1T BIRD")).await;
    assert_eq!(code(&answer), (400, "bad_name"));
    assert_eq!(server.ask(&fan, "GET", "/v1/me", b"").await.1["name"], "FLAPPY FAN");
    let other = |number| Player {
        key: SigningKey::from_bytes(&[number; 32]),
        id: String::new(),
        address: [10, 0, 0, number],
    };
    assert_eq!(code(&server.register(&other(2), "FLAPPY FAN").await), (409, "taken"));

    // Joining again because the answer got lost.
    let first = server.register(&other(20), "Twice").await;
    assert_eq!(first.0, 200);
    assert_eq!(server.register(&other(20), "Twice").await, first);

    for (number, name) in (3..).zip(["ab", "<b>hi</b>", "ＡＮＮ", "...", "MUCH TOO LONG NAME", "SH1T BIRD"]) {
        assert_eq!(code(&server.register(&other(number), name).await), (400, "bad_name"), "{name}");
    }
}

#[tokio::test]
async fn shows_the_leaderboard_to_anyone() {
    let server = Server::new(300);
    let ann = server.join("Ann", 1).await;
    server.submit(&ann, "original").await;

    let look = |path: String| {
        let mut request = Request::builder().uri(path).body(Body::empty()).unwrap();
        request.extensions_mut().insert(ConnectInfo(SocketAddr::from(([10, 2, 0, 1], 1))));
        server.send(request)
    };

    assert_eq!(look("/".into()).await.0, 200);
    let (status, answer) = look(format!("/public/scores?{ORIGINAL}&window=week")).await;
    assert_eq!((status, &answer["entries"][0]["name"]), (200, &json!("ANN")));

    // Nothing that isn't on the page.
    assert!(!answer.to_string().contains(&ann.id));
    assert_eq!(look("/public/scores?speed=9".into()).await.0, 400);

    // Banned players aren't there either.
    let moderator = server.hire("Mo", Role::Moderator);
    let ban = json!({ "reason": "a bot", "days": 7 });
    server.staff(&moderator, "POST", &format!("players/{}/ban", ann.id), ban).await;
    let (_, answer) = look(format!("/public/scores?{ORIGINAL}")).await;
    assert_eq!(answer["entries"], json!([]));

    // Only looking, and not without end.
    assert_eq!(look("/v1/rounds".into()).await.0, 401);
    assert_eq!(look(format!("/v1/scores?{ORIGINAL}")).await.0, 401);
    let mut status = 200;
    for _ in 0..60 {
        status = look("/public/scores".into()).await.0;
    }
    assert_eq!(status, 429);
}

async fn new_code(server: &Server, player: &Player) -> String {
    let (status, answer) = server.ask(player, "POST", "/v1/me/code", b"").await;
    assert_eq!(status, 200, "{answer}");
    answer["code"].as_str().unwrap().into()
}

/// Like the app, it doesn't say who the player is, only what their key is.
async fn add_device(server: &Server, device: &Player, code: &str) -> (u16, Value) {
    let device = Player { id: String::new(), ..device.clone() };
    let public_key = BASE64_STANDARD.encode(device.key.verifying_key());
    let body = json!({ "code": code, "public_key": public_key }).to_string();
    server.ask(&device, "POST", "/v1/devices", body.as_bytes()).await
}

fn device(number: u8) -> Player {
    Player {
        key: SigningKey::from_bytes(&[number; 32]),
        id: String::new(),
        address: [10, 0, 0, number],
    }
}

#[tokio::test]
async fn shares_a_player_between_devices() {
    let server = Server::new(300);
    let ann = server.join("Ann", 1).await;
    server.submit(&ann, "original").await;

    let old = new_code(&server, &ann).await;
    let secret = new_code(&server, &ann).await;
    assert!(secret.len() == 8 && secret.bytes().all(|b| b.is_ascii_digit()));

    let mut phone = device(2);
    if old != secret {
        assert_eq!(code(&add_device(&server, &phone, &old).await), (404, "bad_code"));
    }
    let answer = add_device(&server, &phone, &secret).await;
    assert_eq!((answer.0, &answer.1["name"]), (200, &json!("ANN")));
    // The answer got lost.
    assert_eq!(add_device(&server, &phone, &secret).await, answer);
    // Someone else with the same code.
    assert_eq!(code(&add_device(&server, &device(3), &secret).await), (404, "bad_code"));

    phone.id = ann.id.clone();
    for device in [&ann, &phone] {
        let (status, me) = server.ask(device, "GET", "/v1/me", b"").await;
        assert_eq!((status, &me["devices"]), (200, &json!(2)));
        assert!(me["best"]["score"].as_i64().unwrap() > 0);
    }

    // The rounds of one device don't push out those of the other.
    let round = server.ask(&ann, "POST", "/v1/rounds", b"").await.1["round_id"].clone();
    for _ in 0..5 {
        assert_eq!(server.ask(&phone, "POST", "/v1/rounds", b"").await.0, 200);
    }
    let is_open: bool = server
        .app
        .db
        .with(|db| {
            db.query_row(
                "SELECT EXISTS (SELECT 1 FROM rounds WHERE id = ?)",
                [round.as_str().unwrap()],
                |row| row.get(0),
            )
        })
        .unwrap();
    assert!(is_open);

    // Sign out. The last one can't.
    assert_eq!(server.ask(&phone, "DELETE", "/v1/me/device", b"").await.0, 200);
    assert_eq!(code(&server.ask(&phone, "GET", "/v1/me", b"").await), (401, "unknown_player"));
    assert_eq!(code(&server.ask(&ann, "DELETE", "/v1/me/device", b"").await), (409, "last_device"));

    // Too old.
    let secret = new_code(&server, &ann).await;
    server.app.db.with(|db| db.execute("UPDATE codes SET expires = 1", [])).unwrap();
    assert_eq!(code(&add_device(&server, &device(4), &secret).await), (404, "bad_code"));
}

#[tokio::test]
async fn moves_the_scores_of_a_device() {
    let server = Server::new(300);
    let (ann, mut bob) = (server.join("Ann", 1).await, server.join("Bob", 2).await);
    server.submit(&bob, "original").await;
    let replay = fixture("original");
    let round = server.round(&bob, &replay, 600);

    let secret = new_code(&server, &ann).await;
    assert_eq!(add_device(&server, &bob, &secret).await.0, 200);
    assert_eq!(server.ranking(&ann, "").await, ["ANN"]);

    // Bob is gone, and a round that he started counts for Ann.
    assert_eq!(code(&server.ask(&bob, "GET", "/v1/me", b"").await), (401, "unknown_player"));
    bob.id = ann.id.clone();
    let path = format!("/v1/rounds/{round}/score");
    assert_eq!(server.ask(&bob, "POST", &path, &replay).await.1["status"], "not_better");
    server.join("Bob", 3).await;

    // Cat has two devices. When one leaves, the scores stay with the other.
    let cat = server.join("Cat", 4).await;
    let tablet = device(5);
    let secret = new_code(&server, &cat).await;
    assert_eq!(add_device(&server, &tablet, &secret).await.0, 200);
    let secret = new_code(&server, &ann).await;
    assert_eq!(add_device(&server, &tablet, &secret).await.0, 200);
    assert_eq!(server.ask(&cat, "GET", "/v1/me", b"").await.1["devices"], 1);
}

#[tokio::test]
async fn codes_dont_get_around_bans_and_limits() {
    let server = Server::new(300);
    let (ann, bob) = (server.join("Ann", 1).await, server.join("Bob", 2).await);
    let moderator = server.hire("Mo", Role::Moderator);
    let secret = new_code(&server, &ann).await;

    let ban = json!({ "reason": "a bot", "days": 7, "network": false });
    assert_eq!(server.staff(&moderator, "POST", &format!("players/{}/ban", bob.id), ban).await.0, 200);
    assert_eq!(code(&add_device(&server, &bob, &secret).await), (403, "banned"));
    assert_eq!(code(&server.ask(&bob, "POST", "/v1/me/code", b"").await), (403, "banned"));
    assert_eq!(server.ask(&bob, "DELETE", "/v1/me", b"").await.0, 200);
    assert_eq!(code(&add_device(&server, &bob, &secret).await), (403, "banned"));
    assert_eq!(code(&server.register(&device(2), "Rob").await), (403, "banned"));

    // Guessing.
    let guesser = device(9);
    for _ in 0..10 {
        assert_eq!(add_device(&server, &guesser, "nothing").await.0, 404);
    }
    assert_eq!(code(&add_device(&server, &guesser, &secret).await), (429, "too_many"));

    // Someone else's key.
    let body = json!({
        "code": secret, "public_key": BASE64_STANDARD.encode(ann.key.verifying_key())
    });
    let answer = server.ask(&device(8), "POST", "/v1/devices", body.to_string().as_bytes()).await;
    assert_eq!(code(&answer), (401, "bad_signature"));

    for number in 20..29 {
        let secret = new_code(&server, &ann).await;
        assert_eq!(add_device(&server, &device(number), &secret).await.0, 200);
    }
    let answer = server.ask(&ann, "POST", "/v1/me/code", b"").await;
    assert_eq!(code(&answer), (409, "too_many_devices"));
}

#[test]
fn updates_an_old_database() {
    let path = std::env::temp_dir().join(format!("flappy-{}.db", db::random_hex(8)));
    let path = path.to_str().unwrap();
    let old = rusqlite::Connection::open(path).unwrap();
    old.execute_batch(
        "CREATE TABLE players (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE,
             public_key TEXT UNIQUE, created INTEGER NOT NULL, network TEXT NOT NULL,
             deleted INTEGER) STRICT;
         CREATE TABLE rounds (id TEXT PRIMARY KEY, player TEXT NOT NULL REFERENCES players(id),
             seed INTEGER NOT NULL, issued INTEGER NOT NULL, expires INTEGER NOT NULL,
             used INTEGER, body_hash TEXT, result TEXT) STRICT;
         INSERT INTO players VALUES ('a', 'ANN', 'key', 5, '', NULL);
         INSERT INTO rounds (id, player, seed, issued, expires) VALUES ('r', 'a', 1, 1, 1);",
    )
    .unwrap();
    drop(old);

    // The second time, a device that signed out must not come back.
    for expected in [1, 0] {
        let db = Db::open(path).unwrap();
        let count: i64 = db
            .with(|db| {
                let count = db.query_row(
                    "SELECT COUNT(*) FROM devices d, rounds r
                     WHERE d.public_key = 'key' AND d.player = 'a' AND r.device = ''",
                    [],
                    |row| row.get(0),
                );
                db.execute("DELETE FROM devices", [])?;
                count
            })
            .unwrap();
        assert_eq!(count, expected);
    }

    for end in ["", "-wal", "-shm"] {
        let _ = std::fs::remove_file(format!("{path}{end}"));
    }
}
