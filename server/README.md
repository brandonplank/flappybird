# Leaderboard Server

Flies every submitted round again before it counts, keeps the leaderboard,
and has a panel for the staff. It's one program and one SQLite file.

The game uses it if `Local.xcconfig` has its address, as `LEADERBOARD_URL`. See the
main README. [For the app](#for-the-app) describes what they say to each other.

## Running it with Docker

You need a computer that's always on, with [Docker](https://docs.docker.com/engine/install/),
and a domain that points to it. Copy this folder there, and in it:

```sh
cp .env.example .env
docker compose up -d --build
```

That builds the server, runs its tests, and starts it on port 8787, which only that
computer can reach. To use another port, change `PORT` in `.env`.

### HTTPS

The app needs HTTPS. There are three ways:

**Cloudflare Tunnel.** Add a public hostname to your tunnel, with the service
`http://localhost:8787`. In a `config.yml`, that is:

```
ingress:
  - hostname: scores.example.com
    service: http://localhost:8787
  - service: http_status:404
```

No ports have to be open, and Cloudflare adds `X-Forwarded-For`. For this hostname,
leave off what shows visitors a challenge, such as Bot Fight Mode and Under Attack
Mode. The app can't solve those. If `cloudflared` is in a container itself, put both in
the same Docker network, and use `http://server:8787`.

**You already have a web server on 80 and 443.** Let it pass a domain on to the port.
It has to add `X-Forwarded-For` and leave the paths as they are. For nginx, next to
the certificate of the domain:

```
location / {
    proxy_pass http://127.0.0.1:8787;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    client_max_body_size 6m;
}
```

For Caddy, `reverse_proxy 127.0.0.1:8787` is enough. If your web server is in a
container itself, `127.0.0.1` is that container. Put both in the same Docker network,
and pass on to `server:8787`.

**You don't.** Set `COMPOSE_PROFILES=caddy` and `DOMAIN` in `.env`. That also starts
[Caddy](https://caddyserver.com), which gets a certificate by itself. `HTTP_PORT` and
`HTTPS_PORT` change its ports, but 80 and 443 still have to lead to them from the
internet, for example with port forwarding in the router.

Don't set `BIND=0.0.0.0` on a computer that the internet can reach. Anyone could go
around the web server, and make up the address that bans and limits go by.

### Setting it up

Let your build in, and yourself:

```sh
# Lets in the builds made with your SCORE_KEY
docker compose exec -T server flappy-server build add 0.4.9 - < Local.xcconfig

# Prints the token to sign in to the panel with
docker compose exec server flappy-server staff add YOUR_NAME owner
```

The first one needs your `Local.xcconfig`. Delete it from there afterwards.

- **Leaderboard:** `https://scores.example.com`. It's for everyone, without signing in,
  and can't change anything.
- **Panel:** `https://scores.example.com/admin`
- **In the app:** `LEADERBOARD_URL = https:/$()/scores.example.com`

| To | Run |
| --- | --- |
| See the log | `docker compose logs -f server` |
| Update | `./update.sh` |
| Stop | `docker compose down` |

Everything is in the volume `data`, which stays when you update or stop.
**`docker compose down -v` deletes it, with all scores.**

### Updating

```sh
./update.sh
```

It needs this folder to be in a clone of the repository. It pulls the new code, builds
it and runs its tests, saves the database in `backups`, and only then switches to the
new server, which takes a few seconds. If something goes wrong before that, the old one
just keeps running. If the new one doesn't start, it shows how to go back.

The newest 10 backups stay. `BACKUPS=~/somewhere KEEP=30 ./update.sh` changes that.
Copy one to another computer now and then.

If you copied the folder instead, copy the new files over it, make a backup, and run
`docker compose up -d --build`.

### Backups

To make one without updating:

```sh
docker compose exec server flappy-server backup /data/backup.db
docker compose cp server:/data/backup.db backup.db
docker compose exec server rm /data/backup.db
```

**Keep the database and its backups private.** They have the `SCORE_KEY` of each build.

## Running it without Docker

```sh
cargo build --release
target/release/flappy-server build add 0.4.9 ../Local.xcconfig
target/release/flappy-server staff add YOUR_NAME owner
target/release/flappy-server serve
```

The leaderboard is at http://127.0.0.1:8787, and the panel at http://127.0.0.1:8787/admin.

| Setting | Default | |
| --- | --- | --- |
| `FLAPPY_DB` | `flappy.db` | The database |
| `FLAPPY_BIND` | `127.0.0.1:8787` | Where to listen |
| `FLAPPY_BEHIND_PROXY` | `0` | `1` if a proxy sets `X-Forwarded-For` |
| `FLAPPY_REVIEW_ABOVE` | `300` | Better scores wait for approval |
| `FLAPPY_BLOCKED_NAMES` | | More words that names can't have, separated by commas. Profanity is always refused. `flappy-server names check` lists players who already have such a name |

On the internet, it needs a proxy for HTTPS, and `FLAPPY_BEHIND_PROXY=1`. Without
that, everyone seems to have the address of the proxy, so they share limits and
network bans. The Docker setup does both. With it, `FLAPPY_REVIEW_ABOVE` goes in `.env`.

## What a score has to pass

1. The request comes from an official build, and is signed by one of the player's devices.
2. The player and their network aren't banned.
3. It's for a round that the server gave to this player, on the level that the
   server picked. Each round can be sent once, within 12 hours, and a device can
   have 3 open.
4. The flaps, flown again with the game's own math, take the bird where the
   recording says, through every pipe, with each point at the right time.
5. The checksum of every pipe, sealed with the build's key, is right.
6. At least as much real time went by as the round takes to play.
7. Scores over 300, or with more than 8 flaps in half a second, wait for approval.

The answer to a refused score never says why. The log of the server does.

### What it can't do

An app on someone's own device can't keep a secret forever. Someone skilled can
dig the key out of an official build and use it in their own. They would still
have to fly a real level in real time, so what's left is a bot that plays well.
That's what the review, the replays and the bans are for.

If a key gets out, release a build with a new `SCORE_KEY`, add it, and shut out the
old one under **Builds**. Players with the old build then have to update.

## Modes and filters

Everyone is on one leaderboard, once, with their best score. Each score shows what it
was played with, and filters leave only some of them. The id of a mode has the physics,
pipes, speed, gap and spacing: `legacy-moving-1.25up-narrow-close`

| Filter | Values |
| --- | --- |
| `physics` | `original`, `legacy`, `classic` |
| `pipes` | `still`, or `moving` for rounds that got to the moving pipes |
| `speed` | `0.75`, `1`, `1.25`, `1.5`, `2` |
| `speed_up` | `on`, `off` |
| `gap` | `narrow`, `normal`, `wide` |
| `spacing` | `close`, `normal`, `far` |
| `window` | `all`, or `month`, `week`, `day` for the last 30, 7 or 1 days |

With a filter, everyone is there with the best score that fits it. The rank after a
round is the one without filters.

## Players with several devices

A device of the player asks for a code of 8 digits. It works once, for 10 minutes, and
adds another device to the player. Each device keeps its own key, and there can be 10.

If the new device already had a player, their scores move along and that player is
deleted, unless they are on other devices too. A banned player can't do any of this.
An address can try 10 codes an hour, and everyone together 500.

## Roles

| | Moderator | Admin | Owner |
| --- | --- | --- | --- |
| Approve, remove and restore scores, download replays | ✓ | ✓ | ✓ |
| Rename players, see the ban list | ✓ | ✓ | ✓ |
| Ban for up to 30 days, and lift those bans | ✓ | ✓ | ✓ |
| Ban forever, ban networks, see the log | | ✓ | ✓ |
| Manage staff and builds | | | ✓ |

- A banned player disappears from the leaderboard, and comes back if the ban is lifted.
- Removed scores are kept, so that mistakes can be undone.
- A network ban also stops new players from that address. Schools and phone
  networks share addresses, so it can hit others too.
- Every change is in the log, with who did it.

## Privacy

It stores a name, the public key of each device, scores with their replays, and a
keyed hash of the network address. `DELETE /v1/me` deletes the scores, the name and the
keys. The keys of a banned player are kept, so that they can't start over with them.

## For the app

Each request has these headers:

| Header | |
| --- | --- |
| `X-Flappy-Build` | First 8 bytes of SHA-256 of `flappy build id\n` + `SCORE_KEY`, in hex |
| `X-Flappy-Time` | Unix time in seconds. It can be off by 5 minutes. |
| `X-Flappy-Nonce` | 16 to 64 random hex digits, new for each request |
| `X-Flappy-Player` | The player's id, or empty |
| `X-Flappy-Signature` | Ed25519 signature of the text below, in Base64 |
| `X-Flappy-Mac` | HMAC-SHA256 of the text + `\n` + the signature header, in Base64 |

The text to sign, joined with `\n`:
`flappy1`, method, path with query, time, nonce, player id, SHA-256 of the body in hex.

The key of the MAC is HMAC-SHA256 of `flappy leaderboard request v1` with the key
`SCORE_KEY`. The Ed25519 key is made on the device, and stays there.

| Request | |
| --- | --- |
| `POST /v1/players` | `{"name", "public_key"}` → `{"player_id", "name"}` |
| `GET /v1/me` | Name, ban, and best score with its rank |
| `POST /v1/me/name` | `{"name"}` |
| `DELETE /v1/me` | |
| `POST /v1/me/code` | → `{"code", "expires"}`, to add a device |
| `POST /v1/devices` | `{"code", "public_key"}` → `{"player_id", "name"}` |
| `DELETE /v1/me/device` | Signs this device out |
| `GET /v1/scores?gap=narrow&window=week&offset=0&limit=50` | `entries`, and `you`. See [the filters](#modes-and-filters) |
| `POST /v1/rounds` | → `{"round_id", "seed", "expires"}` |
| `POST /v1/rounds/{id}/score` | The `.flappyreplay` file → `{"status", "mode", "score", "rank"}` |
| `GET /v1/scores/{id}/replay` | A `.flappyreplay` file |

Before a round, ask for one and use its `seed` for the level. The status of a score
is `live`, `pending` or `not_better`. Problems have an `error` such as `banned`,
with a `message`.

## Changing the game

`src/game.rs` and `src/replay.rs` have the same rules as `BirdFlight.swift`,
`Course.swift`, `PipeMotion.swift`, `Difficulty.swift` and `ScoreCheck.swift`.
**Change both, or real scores will be refused.** `cargo test` checks it with rounds
that the game recorded, in `tests/fixtures`. They're sealed with the key `testkey`.
