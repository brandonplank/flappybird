//! A round, as recorded by the app, and the check that it is real.
//!
//! This is `ScoreCheck.swift` with less trust: whatever the app would only leave
//! without a check mark is refused here.

use crate::board::Board;
use crate::game::*;
use crate::plist::{self, Value};
use base64::{Engine, prelude::BASE64_STANDARD};
use hmac::{Hmac, KeyInit, Mac};
use sha2::{Digest, Sha256};
use std::collections::HashMap;

/// Why a round was refused. The names are for logs and staff. Players only hear
/// that it was refused, so that nobody can feel their way to a working fake.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Refusal {
    Unreadable,
    NoProof,
    Autopilot,
    NotStandardLevel,
    BadTimes,
    BadStart,
    BadSteps,
    NotFlown,
    HitsPipe,
    BadPoints,
    BadSeal,
}

/// Rounds longer than this are refused, to not keep the server busy.
const LONGEST_ROUND: f64 = 4.0 * 60.0 * 60.0;

const LONGEST_STEP: f64 = LONGEST_FRAME * Difficulty::TOP_SPEED;
const TIME_TOLERANCE: f64 = 0.001;
const HEIGHT_TOLERANCE: f64 = 0.1;
const TOUCH_TOLERANCE: f64 = 2.0;
const BIRD_RADIUS: f64 = 15.0;
const SHORTEST_POINT_GAP: f64 = 0.05;

#[derive(Debug, Clone)]
pub struct Replay {
    pub id: String,
    pub score: usize,
    pub seed: u64,
    pub physics: Physics,
    pub difficulty: Difficulty,
    pub first_moving_pipe: Option<usize>,
    pub flaps: Vec<f64>,
    pub points: Vec<f64>,
    pub crash_time: f64,
    is_autopilot: bool,
    frames: Vec<u8>,
    start_y: f64,
    flap_ticks: Vec<i64>,
    point_ticks: Vec<i64>,
    seal: Vec<u8>,
}

struct Frame {
    time: f64,
    y: f64,
}

// MARK: Reading

struct Fields(HashMap<String, Value>);

impl Fields {
    fn take<T>(&mut self, key: &str, read: impl Fn(Value) -> Option<T>) -> Result<T, Refusal> {
        self.0.remove(key).and_then(read).ok_or(Refusal::Unreadable)
    }

    fn optional<T>(
        &mut self,
        key: &str,
        read: impl Fn(Value) -> Option<T>,
    ) -> Result<Option<T>, Refusal> {
        self.0.remove(key).map(|value| read(value).ok_or(Refusal::Unreadable)).transpose()
    }
}

fn dict(value: Value) -> Option<Fields> {
    if let Value::Dict(dict) = value { Some(Fields(dict)) } else { None }
}

fn text(value: Value) -> Option<String> {
    if let Value::Text(text) = value { Some(text) } else { None }
}

fn data(value: Value) -> Option<Vec<u8>> {
    if let Value::Data(data) = value { Some(data) } else { None }
}

fn flag(value: Value) -> Option<bool> {
    if let Value::Bool(flag) = value { Some(flag) } else { None }
}

fn int(value: Value) -> Option<i64> {
    if let Value::Int(int) = value { Some(int) } else { None }
}

fn real(value: Value) -> Option<f64> {
    match value {
        Value::Real(real) => Some(real),
        Value::Int(int) => Some(int as f64),
        _ => None,
    }
    .filter(|real| real.is_finite())
}

fn list<T>(item: impl Fn(Value) -> Option<T>) -> impl Fn(Value) -> Option<Vec<T>> {
    move |value| match value {
        Value::Array(array) => array.into_iter().map(&item).collect(),
        _ => None,
    }
}

impl Replay {
    pub fn read(bytes: &[u8]) -> Result<Self, Refusal> {
        let mut fields = plist::parse(bytes).and_then(dict).ok_or(Refusal::Unreadable)?;
        let mut proof = fields.optional("proof", dict)?.ok_or(Refusal::NoProof)?;

        if proof.take("version", int)? != 1 {
            return Err(Refusal::NoProof);
        }

        if fields.optional("hasEndgame", flag)? == Some(true)
            || fields.optional("startPipe", int)?.unwrap_or(0) != 0
            || fields.optional("hasMovingPipes", flag)?.is_some()
        {
            return Err(Refusal::NotStandardLevel);
        }

        let first_moving_pipe = match fields.optional("firstMovingPipe", int)? {
            None => None,
            Some(first) if first == STILL_PIPES as i64 => Some(STILL_PIPES),
            Some(_) => return Err(Refusal::NotStandardLevel),
        };

        let mut difficulty = fields.take("difficulty", dict)?;
        let id = fields.take("id", text)?;
        let is_id = id.len() == 36
            && id.bytes().all(|byte| matches!(byte, b'0'..=b'9' | b'A'..=b'F' | b'-'));

        if !is_id {
            return Err(Refusal::Unreadable);
        }

        Ok(Self {
            id,
            score: fields.take("score", |score| usize::try_from(int(score)?).ok())?,
            seed: fields.take("seedBits", int)? as u64,
            physics: fields.take("flightStyle", |name| Physics::named(&text(name)?))?,
            difficulty: Difficulty::new(
                &difficulty.take("speed", text)?,
                difficulty.take("speedsUp", flag)?,
                &difficulty.take("gap", text)?,
                &difficulty.take("spacing", text)?,
            )
            .ok_or(Refusal::Unreadable)?,
            first_moving_pipe,
            flaps: fields.take("flaps", list(real))?,
            points: fields.take("points", list(real))?,
            crash_time: fields.take("crashTime", real)?,
            is_autopilot: fields.optional("isAutopilot", flag)?.unwrap_or(false),
            frames: fields.take("frames", data)?,
            start_y: proof.take("startY", real)?,
            flap_ticks: proof.take("flapTicks", list(int))?,
            point_ticks: proof.take("pointTicks", list(int))?,
            seal: proof.take("seal", data)?,
        })
    }

    pub fn board(&self) -> Board {
        Board::of(self.physics, self.difficulty, self.first_moving_pipe, self.score)
    }

    /// Two bytes each for the time since the last one, the height and the tilt.
    fn frames(&self) -> impl Iterator<Item = Frame> + '_ {
        let mut ticks = 0u64;

        self.frames.as_chunks::<6>().0.iter().map(move |bytes| {
            ticks += u64::from(u16::from_le_bytes([bytes[0], bytes[1]]));
            Frame {
                time: ticks as f64 / 100_000.0,
                y: f64::from(u16::from_le_bytes([bytes[2], bytes[3]])) / 64.0,
            }
        })
    }

    /// The least time that it took to play, in real seconds.
    pub fn real_seconds(&self) -> f64 {
        let mut last = 0.0;
        let mut seconds = 0.0;

        for (score, time) in self.points.iter().copied().chain([self.crash_time]).enumerate() {
            seconds += (time - last) / self.difficulty.clock_speed(score);
            last = time;
        }

        seconds
    }

    /// The most flaps within any half second of real time.
    pub fn fastest_flaps(&self) -> usize {
        // The clock is never faster than this, so it can't be too strict.
        let window = 0.5 * self.difficulty.clock_speed(self.score);
        let mut first = 0;
        let mut most = 0;

        for (index, time) in self.flaps.iter().enumerate() {
            while time - self.flaps[first] > window {
                first += 1;
            }

            most = most.max(index - first + 1);
        }

        most
    }

    // MARK: Checking

    /// Flies the round again.
    /// - `key`: The `SCORE_KEY` of the build that it came from.
    pub fn check(&self, key: &[u8]) -> Result<(), Refusal> {
        if self.is_autopilot {
            return Err(Refusal::Autopilot);
        }

        self.check_times()?;

        // The bird floats a little before the round.
        let range = if self.physics == Physics::Original { 8.0 } else { 37.0 };

        if (self.start_y - SCENE_HEIGHT / 2.0).abs() > range {
            return Err(Refusal::BadStart);
        }

        if !self.steps_match(&self.flap_ticks, &self.flaps)
            || !self.steps_match(&self.point_ticks, &self.points)
        {
            return Err(Refusal::BadSteps);
        }

        let (heights, seal) = self.fly(key)?;
        self.check_recording(&heights)?;
        self.check_pipes()?;

        seal.finish(self)
            .verify_slice(&self.seal)
            .map_err(|_| Refusal::BadSeal)
    }

    fn check_times(&self) -> Result<(), Refusal> {
        if self.frames.is_empty() || !self.frames.len().is_multiple_of(6) {
            return Err(Refusal::Unreadable);
        }

        let duration = self.frames().last().map_or(0.0, |frame| frame.time);
        let in_order = |times: &[f64], gap: f64| {
            times.iter().all(|time| (0.0..=self.crash_time).contains(time))
                && times.windows(2).all(|pair| pair[1] - pair[0] >= gap)
        };

        let is_fine = self.score == self.points.len()
            && (0.0..=LONGEST_ROUND).contains(&self.crash_time)
            && self.crash_time <= duration + 1.0
            && in_order(&self.points, SHORTEST_POINT_GAP)
            && in_order(&self.flaps, 0.0);

        if is_fine { Ok(()) } else { Err(Refusal::BadTimes) }
    }

    /// Whether steps are in order and at the times that they should be.
    fn steps_match(&self, ticks: &[i64], times: &[f64]) -> bool {
        let duration = tick(self.physics);
        let early = if self.physics == Physics::Original { 0.0 } else { EARLY_STEP };

        ticks.len() == times.len()
            && ticks.iter().all(|tick| *tick >= 0)
            && ticks.is_sorted()
            && ticks.iter().zip(times).all(|(tick, time)| {
                let (tick, expected) = (*tick as f64, time / duration);
                tick <= expected + early + 0.01 && tick >= expected - LONGEST_STEP / duration - 1.01
            })
    }

    /// The height after every step.
    fn fly<'a>(&self, key: &'a [u8]) -> Result<(Vec<f64>, Seal<'a>), Refusal> {
        let mut flight = Flight::new(self.physics, self.start_y);
        let mut heights = vec![flight.y];
        let mut seal = Seal::new(key, self);
        let (mut flap, mut point) = (0, 0);

        for tick in 0..=((self.crash_time / tick(self.physics)) as i64 + 2) {
            // Points come after the step, and flaps before the next one.
            while self.point_ticks.get(point) == Some(&tick) {
                point += 1;
                seal.add(&format!("point {point} {tick} {}", flight.rise));
            }

            while self.flap_ticks.get(flap) == Some(&tick) {
                flap += 1;
                flight.flap();
            }

            flight.advance();
            heights.push(flight.y);
        }

        if point == self.points.len() { Ok((heights, seal)) } else { Err(Refusal::BadSteps) }
    }

    /// Whether the recorded bird is where the flaps take it.
    fn check_recording(&self, heights: &[f64]) -> Result<(), Refusal> {
        let is_near = |expected: Option<&f64>, y: f64| {
            expected.is_some_and(|expected| (expected - y).abs() <= HEIGHT_TOLERANCE)
        };
        let mut last = 0.0;

        for frame in self.frames() {
            if frame.time - last > LONGEST_STEP + TIME_TOLERANCE {
                return Err(Refusal::NotFlown);
            }

            last = frame.time;

            if frame.time >= self.crash_time - TIME_TOLERANCE {
                return Ok(());
            }

            let ticks = frame.time / tick(self.physics);
            let is_right = if self.physics == Physics::Original {
                // Drawn between the last two steps.
                let tick = ticks as usize;
                let from = heights[tick.saturating_sub(1)];
                let y = from + (heights[tick] - from) * ticks.fract();
                is_near(Some(&y), frame.y)
            } else {
                // Rounding can put a step on either side.
                [-0.01, 0.01].iter().any(|offset| {
                    let tick = (ticks + EARLY_STEP + offset).max(0.0) as usize;
                    is_near(heights.get(tick), frame.y)
                })
            };

            if !is_right {
                return Err(Refusal::NotFlown);
            }
        }

        // It has to last until the crash.
        if self.crash_time - last <= LONGEST_STEP + TIME_TOLERANCE {
            Ok(())
        } else {
            Err(Refusal::NotFlown)
        }
    }

    /// Whether the bird fits through the pipes, and gets its points there.
    fn check_pipes(&self) -> Result<(), Refusal> {
        let course =
            Course::new(self.seed, self.difficulty, self.first_moving_pipe, self.points.len() + 2);
        let half_width = PIPE_WIDTH / 2.0;

        for (pipe, time) in self.points.iter().enumerate() {
            let behind = time * PIPE_SPEED - course.distance(pipe);

            if behind < half_width - 3.0 || behind > 45.0 + LONGEST_STEP * PIPE_SPEED {
                return Err(Refusal::BadPoints);
            }
        }

        let mut next = 0;

        for frame in self.frames() {
            if frame.time >= self.crash_time - TIME_TOLERANCE {
                break;
            }

            let travelled = frame.time * PIPE_SPEED;

            while next < course.pipes() - 1
                && travelled - course.distance(next) > half_width + BIRD_RADIUS
            {
                next += 1;
            }

            let (bottom, top) = course.gap(next, frame.time);
            // From the middle of the bird to the nearest part of the pipe.
            let x = ((course.distance(next) - travelled).abs() - half_width).max(0.0);
            let y = (frame.y - bottom).max(0.0).min((top - frame.y).max(0.0));
            let distance = x.hypot(y).min(frame.y - GROUND_TOP);

            if distance < BIRD_RADIUS - TOUCH_TOLERANCE {
                return Err(Refusal::HitsPipe);
            }
        }

        Ok(())
    }
}

// MARK: Seal

/// `ScoreSeal`: a chain of checksums, each made from the one before.
struct Seal<'a> {
    key: &'a [u8],
    last: Vec<u8>,
}

fn mac(key: &[u8]) -> Hmac<Sha256> {
    Hmac::new_from_slice(key).expect("HMAC takes keys of any length")
}

impl<'a> Seal<'a> {
    fn new(key: &'a [u8], replay: &Replay) -> Self {
        let mut seal = Self { key, last: Vec::new() };
        let first = replay.first_moving_pipe.map_or(-1, |first| first as i64);
        let physics = match replay.physics {
            Physics::Original => String::new(),
            physics => format!(" {}", physics.name()),
        };

        seal.add(&format!(
            "start {} {first} {} {}{physics}",
            replay.seed,
            replay.difficulty.suffix(),
            replay.start_y.to_bits()
        ));
        seal
    }

    fn next(&self, text: &str) -> Hmac<Sha256> {
        mac(self.key).chain_update(&self.last).chain_update(text)
    }

    fn add(&mut self, text: &str) {
        self.last = self.next(text).finalize().into_bytes().to_vec();
    }

    fn finish(&self, replay: &Replay) -> Hmac<Sha256> {
        let flaps: Vec<String> = replay.flap_ticks.iter().map(i64::to_string).collect();

        self.next(&format!(
            "end {} {} {} {} {} {}",
            replay.id,
            replay.score,
            replay.is_autopilot,
            replay.crash_time.to_bits(),
            flaps.join(","),
            BASE64_STANDARD.encode(Sha256::digest(&replay.frames))
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: &[u8] = b"testkey";

    fn fixture(name: &str) -> Replay {
        let path = format!("{}/tests/fixtures/{name}.flappyreplay", env!("CARGO_MANIFEST_DIR"));
        Replay::read(&std::fs::read(path).unwrap()).unwrap()
    }

    #[test]
    fn accepts_rounds_from_the_app() {
        for (name, score, board) in [
            ("original", 9, "original-still-1-normal-normal"),
            ("original-2x-narrow", 16, "original-still-2-narrow-normal"),
            ("original-moving", 219, "original-moving-2up-wide-far"),
            ("legacy-fast", 47, "legacy-still-2up-wide-normal"),
            ("classic", 9, "classic-still-1-normal-normal"),
            ("classic-narrow", 10, "classic-still-1.25up-narrow-normal"),
        ] {
            let replay = fixture(name);
            assert_eq!(replay.check(KEY), Ok(()), "{name}");
            assert_eq!((replay.score, replay.board().id().as_str()), (score, board));
            assert!(replay.fastest_flaps() < 8, "{name}: {}", replay.fastest_flaps());
        }
    }

    #[test]
    fn refuses_changed_rounds() {
        type Change = fn(&mut Replay);
        let changes: [(&str, Change, Refusal); 14] = [
            ("score", |r| r.score += 1, Refusal::BadTimes),
            ("extra point", |r| {
                r.score += 1;
                r.points.push(r.crash_time);
                r.point_ticks.push((r.crash_time / tick(r.physics)) as i64);
            }, Refusal::BadPoints),
            ("one point less", |r| {
                r.score -= 1;
                r.points.pop();
                r.point_ticks.pop();
            }, Refusal::BadSeal),
            ("moved flap", |r| r.flap_ticks[3] += 1, Refusal::NotFlown),
            ("missing flap", |r| {
                r.flap_ticks.remove(3);
                r.flaps.remove(3);
            }, Refusal::NotFlown),
            ("moved frame", |r| r.frames[302] ^= 64, Refusal::NotFlown),
            ("other level", |r| r.seed = 12345, Refusal::HitsPipe),
            ("other gap", |r| r.difficulty.gap = if r.difficulty.gap == "wide" { "normal" } else { "wide" }, Refusal::BadSeal),
            ("other speed", |r| r.difficulty.speed = "0.75", Refusal::BadSeal),
            ("autopilot", |r| r.is_autopilot = true, Refusal::Autopilot),
            ("other id", |r| r.id = "00000000-0000-0000-0000-000000000000".into(), Refusal::BadSeal),
            ("other seal", |r| r.seal[0] ^= 1, Refusal::BadSeal),
            ("moved start", |r| r.start_y += 1.0, Refusal::NotFlown),
            ("no crash", |r| r.crash_time = f64::MAX, Refusal::BadTimes),
        ];

        for name in ["original", "legacy-fast", "classic"] {
            for (what, change, refusal) in changes {
                let mut replay = fixture(name);
                change(&mut replay);
                let result = replay.check(KEY);
                assert!(result.is_err(), "{name}: {what} was accepted");

                // Some also fail earlier, depending on the round.
                if name == "original" && !["other level", "other gap"].contains(&what) {
                    assert_eq!(result, Err(refusal), "{name}: {what}");
                }
            }

            assert_eq!(fixture(name).check(b"another key"), Err(Refusal::BadSeal));
        }
    }

    #[test]
    fn survives_damaged_files() {
        let path = format!("{}/tests/fixtures/original.flappyreplay", env!("CARGO_MANIFEST_DIR"));
        let bytes = std::fs::read(path).unwrap();
        let original = Replay::read(&bytes).unwrap();

        for index in 0..bytes.len() {
            assert!(Replay::read(&bytes[..index]).is_err());

            for bit in [0x01, 0x10, 0x80, 0xFF] {
                let mut damaged = bytes.clone();
                damaged[index] ^= bit;

                // Some parts, such as the color of the bird, aren't sealed.
                if let Ok(replay) = Replay::read(&damaged)
                    && replay.check(KEY).is_ok()
                {
                    assert_eq!(replay.score, original.score);
                    assert_eq!(replay.seed, original.seed);
                    assert_eq!(replay.board(), original.board());
                }
            }
        }
    }

    #[test]
    fn refuses_files_that_unfold() {
        // Every array has the next one 200 times.
        let mut bytes = b"bplist00".to_vec();
        let mut offsets = Vec::new();

        for index in 0..6u8 {
            offsets.push(bytes.len() as u16);
            bytes.extend([0xAF, 0x10, 200]);
            bytes.extend([index + 1; 200]);
        }

        offsets.push(bytes.len() as u16);
        bytes.push(0x09);
        let table = bytes.len() as u64;
        offsets.iter().for_each(|offset| bytes.extend(offset.to_be_bytes()));
        bytes.extend([0, 0, 0, 0, 0, 0, 2, 1]);
        [7, 0, table].iter().for_each(|number: &u64| bytes.extend(number.to_be_bytes()));

        assert_eq!(plist::parse(&bytes), None);
    }

    #[test]
    fn knows_how_long_a_round_took() {
        let replay = fixture("original-2x-narrow");
        assert!((replay.real_seconds() - replay.crash_time / 2.0).abs() < 1e-9);
    }
}
