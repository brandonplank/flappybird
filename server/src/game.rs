//! The rules of the game, copied from the app.
//!
//! These have to give the same results as `BirdFlight`, `Course`, `PipeMotion`
//! and `Difficulty` in Swift, down to the last bit where the seal depends on it.
//! The replays in `tests/fixtures` were recorded by the app to make sure of it.
//! If one of those files changes, change this one too.

use std::f64::consts::PI;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Physics {
    Original,
    Legacy,
    Classic,
}

impl Physics {
    pub const ALL: [Self; 3] = [Self::Original, Self::Legacy, Self::Classic];

    pub fn name(self) -> &'static str {
        match self {
            Self::Original => "original",
            Self::Legacy => "legacy",
            Self::Classic => "classic",
        }
    }

    pub fn named(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|physics| physics.name() == name)
    }
}

// MARK: Difficulty

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Difficulty {
    /// The app's names for the choices.
    pub speed: &'static str,
    pub speeds_up: bool,
    pub gap: &'static str,
    pub spacing: &'static str,
}

static SPEEDS: [(&str, f64); 5] =
    [("1", 1.0), ("1.25", 1.25), ("1.5", 1.5), ("2", 2.0), ("0.75", 0.75)];
static GAPS: [(&str, f64); 3] = [("normal", 130.0), ("narrow", 115.0), ("wide", 160.0)];
static SPACINGS: [(&str, f64); 3] = [("normal", 200.0), ("close", 170.0), ("far", 260.0)];

fn choice(choices: &[(&'static str, f64)], name: &str) -> Option<&'static str> {
    choices.iter().find(|choice| choice.0 == name).map(|choice| choice.0)
}

fn value(choices: &[(&'static str, f64)], name: &str) -> f64 {
    choices.iter().find(|choice| choice.0 == name).map_or(f64::NAN, |choice| choice.1)
}

impl Difficulty {
    pub const STANDARD: Self =
        Self { speed: "1", speeds_up: false, gap: "normal", spacing: "normal" };

    pub const TOP_SPEED: f64 = 2.5;

    pub fn new(speed: &str, speeds_up: bool, gap: &str, spacing: &str) -> Option<Self> {
        Some(Self {
            speed: choice(&SPEEDS, speed)?,
            speeds_up,
            gap: choice(&GAPS, gap)?,
            spacing: choice(&SPACINGS, spacing)?,
        })
    }

    /// Every combination of the choices.
    pub fn all() -> impl Iterator<Item = Self> {
        SPEEDS.iter().flat_map(|(speed, _)| {
            [false, true].into_iter().flat_map(move |speeds_up| {
                GAPS.iter().flat_map(move |(gap, _)| {
                    SPACINGS.iter().map(move |(spacing, _)| Self { speed, speeds_up, gap, spacing })
                })
            })
        })
    }

    pub fn gap_height(&self) -> f64 {
        value(&GAPS, self.gap)
    }

    pub fn pipe_distance(&self) -> f64 {
        value(&SPACINGS, self.spacing)
    }

    /// How fast the round clock runs, compared to a real one.
    pub fn clock_speed(&self, score: usize) -> f64 {
        let speed = value(&SPEEDS, self.speed);

        if self.speeds_up {
            (speed + (score / 10) as f64 * 0.05).min(Self::TOP_SPEED)
        } else {
            speed
        }
    }

    /// `Difficulty.scoreSuffix`, which is part of the seal.
    pub fn suffix(&self) -> String {
        if *self == Self::STANDARD {
            return String::new();
        }

        let up = if self.speeds_up { "+" } else { "" };
        format!(".{}{up}.{}.{}", self.speed, self.gap, self.spacing)
    }
}

// MARK: Flight

/// How much of a legacy or classic step may be missing.
pub const EARLY_STEP: f64 = 0.25;

const SCALE: f64 = 1_048_576.0;
const GRAVITY_STEP: i64 = -1800 * 1_048_576 / 120;

pub fn tick(physics: Physics) -> f64 {
    if physics == Physics::Original { 1.0 / 60.0 } else { 1.0 / 120.0 }
}

pub struct Flight {
    physics: Physics,
    start_y: f64,
    pub y: f64,
    /// How far up it went, in pixels or millionths. Exact.
    pub rise: i64,
    pixel_velocity: f32,
    exact_velocity: i64,
}

impl Flight {
    pub fn new(physics: Physics, y: f64) -> Self {
        Self { physics, start_y: y, y, rise: 0, pixel_velocity: 0.0, exact_velocity: 0 }
    }

    pub fn flap(&mut self) {
        let speed = if self.physics == Physics::Classic { 486.3067 } else { 477.4648 };
        self.pixel_velocity = -5.0;
        self.exact_velocity = (speed * SCALE).round() as i64;
    }

    /// One step.
    pub fn advance(&mut self) {
        if self.physics == Physics::Original {
            self.pixel_velocity = (self.pixel_velocity + 0.3).min(8.0);
            // Rounds like the first game did.
            let pixels = (256.0 + self.pixel_velocity).floor() - 256.0;
            self.y += -f64::from(pixels) * (130.0 / 96.0);
            self.rise -= pixels as i64;
        } else {
            self.exact_velocity += GRAVITY_STEP;
            self.exact_velocity -= self.exact_velocity / 1200;
            self.rise += self.exact_velocity / 120;
            self.y = self.start_y + self.rise as f64 / SCALE;
        }
    }
}

// MARK: Course

pub const PIPE_SPEED: f64 = 200.0;
pub const PIPE_WIDTH: f64 = 60.0;
pub const SCENE_HEIGHT: f64 = 768.0;
pub const GROUND_TOP: f64 = 224.0;
pub const LONGEST_FRAME: f64 = 0.1;
/// Rounds with moving pipes have this many that stay still.
pub const STILL_PIPES: usize = 200;

const PIPE_Y: (u64, u64) = (192, 384);

/// SplitMix64.
fn mix(state: u64) -> u64 {
    let mut z = state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

const GOLDEN: u64 = 0x9E37_79B9_7F4A_7C15;

pub struct Course {
    seed: u64,
    difficulty: Difficulty,
    first_moving_pipe: Option<usize>,
    /// Where the gaps start while the pipes are still.
    bottoms: Vec<f64>,
}

impl Course {
    pub fn new(
        seed: u64,
        difficulty: Difficulty,
        first_moving_pipe: Option<usize>,
        pipes: usize,
    ) -> Self {
        let mut state = seed;
        let bottoms = (0..pipes)
            .map(|_| {
                state = state.wrapping_add(GOLDEN);
                let y = PIPE_Y.0 + mix(state) % (PIPE_Y.1 - PIPE_Y.0 + 1);
                Self::gap_bottom(y as f64, difficulty)
            })
            .collect();

        Self { seed, difficulty, first_moving_pipe, bottoms }
    }

    fn gap_bottom(pipe_y: f64, difficulty: Difficulty) -> f64 {
        -352.0 + pipe_y + (130.0 - difficulty.gap_height()) / 2.0 + 512.0
    }

    /// From the bird to a pipe when the round starts.
    pub fn distance(&self, pipe: usize) -> f64 {
        500.0 + pipe as f64 * self.difficulty.pipe_distance()
    }

    pub fn pipes(&self) -> usize {
        self.bottoms.len()
    }

    /// The bottom and top of a gap.
    pub fn gap(&self, pipe: usize, time: f64) -> (f64, f64) {
        let height = self.bottoms[pipe];
        let size = self.difficulty.gap_height();
        let still = (height, height + size);

        let Some(first) = self.first_moving_pipe.filter(|first| pipe >= *first) else {
            return still;
        };

        let last_still = 500.0 + (first as f64 - 1.0) * self.difficulty.pipe_distance();
        let elapsed = time - (last_still + PIPE_WIDTH) / PIPE_SPEED;

        if elapsed <= 0.0 {
            return still;
        }

        let moving = pipe - first;
        let act = moving / 20;
        let warm_up = ((moving % 20 + 1) as f64 / 3.0).min(1.0);
        let start = (elapsed / 1.5).min(1.0);
        let strength = warm_up * start * start * (3.0 - 2.0 * start);

        let growth = (act as f64 / 8.0).min(1.0);
        let reach = 22.0 + 14.0 * growth;
        let phase = elapsed * 2.0 * PI / (3.6 - 0.6 * growth);
        let index = pipe as f64;

        let (mut shift, mut opening) = (0.0, 0.0);

        match self.pattern(act) {
            0 => shift = (phase - index * 0.9).sin(),
            1 => shift = (phase.sin() * 1.5).clamp(-1.0, 1.0),
            2 => shift = if pipe.is_multiple_of(2) { phase.sin() } else { -phase.sin() },
            3 => {
                let cycle = (phase / (2.0 * PI) + index * 0.37) % 1.0;
                let part = if cycle < 0.75 { cycle / 0.75 } else { (1.0 - cycle) / 0.25 };
                opening = part * part * (3.0 - 2.0 * part);
            }
            _ => {
                shift = 0.6 * (phase - index).sin() + 0.4 * (phase * 1.7 + index * 2.3).sin();
            }
        }

        let lowest = Self::gap_bottom(PIPE_Y.0 as f64, self.difficulty);
        let highest = Self::gap_bottom(PIPE_Y.1 as f64, self.difficulty);
        let center = height.max(lowest + reach).min(highest - reach);
        let bottom = height + (center - height) * strength + shift * reach * strength;
        let extra = opening * reach * 0.8 * strength;

        (bottom - extra, bottom + size + extra)
    }

    /// Wave, elevator, seesaw, jaws and storm. Then shuffled.
    fn pattern(&self, act: usize) -> usize {
        if act < 5 {
            return act;
        }

        (5..=act).fold(4, |last, act| {
            let random = mix(self.seed ^ (act as u64).wrapping_mul(GOLDEN));
            (last + 1 + (random % 4) as usize) % 5
        })
    }
}
