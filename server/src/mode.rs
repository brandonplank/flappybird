//! What a round was played with.
//!
//! Everyone is on one leaderboard, and each score shows its mode there: the physics,
//! pipes and difficulty. Filters leave only some of them. The id of a mode looks like
//! `original-still-1.25up-narrow-close`.

use crate::game::{Difficulty, Physics, STILL_PIPES};
use serde::Deserialize;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Mode {
    pub physics: Physics,
    /// Whether the round got as far as the moving pipes.
    pub moving: bool,
    pub difficulty: Difficulty,
}

impl Mode {
    pub fn of(
        physics: Physics,
        difficulty: Difficulty,
        first_moving_pipe: Option<usize>,
        score: usize,
    ) -> Self {
        let moving = first_moving_pipe.is_some() && score >= STILL_PIPES;
        Self { physics, moving, difficulty }
    }

    pub fn id(&self) -> String {
        format!(
            "{}-{}-{}{}-{}-{}",
            self.physics.name(),
            if self.moving { "moving" } else { "still" },
            self.difficulty.speed,
            if self.difficulty.speeds_up { "up" } else { "" },
            self.difficulty.gap,
            self.difficulty.spacing
        )
    }

    /// Every one there is.
    fn all() -> impl Iterator<Item = Self> {
        Physics::ALL.into_iter().flat_map(|physics| {
            [false, true].into_iter().flat_map(move |moving| {
                Difficulty::all().map(move |difficulty| Self { physics, moving, difficulty })
            })
        })
    }
}

/// Which scores to rank. Without anything set, that's all of them.
#[derive(Deserialize, Default, Clone)]
pub struct Filter {
    /// `original`, `legacy` or `classic`.
    pub physics: Option<String>,
    /// `still` or `moving`.
    pub pipes: Option<String>,
    pub speed: Option<String>,
    /// `on` or `off`.
    pub speed_up: Option<String>,
    pub gap: Option<String>,
    pub spacing: Option<String>,
    /// `all`, `month`, `week` or `day`.
    pub window: Option<String>,
}

impl Filter {
    fn fits(&self, mode: &Mode) -> bool {
        let is = |wanted: &Option<String>, value: &str| {
            wanted.as_deref().is_none_or(|wanted| wanted == value)
        };

        is(&self.physics, mode.physics.name())
            && is(&self.pipes, if mode.moving { "moving" } else { "still" })
            && is(&self.speed, mode.difficulty.speed)
            && is(&self.speed_up, if mode.difficulty.speeds_up { "on" } else { "off" })
            && is(&self.gap, mode.difficulty.gap)
            && is(&self.spacing, mode.difficulty.spacing)
    }

    /// The ids of the modes that fit, as a JSON list. None if there are none, which
    /// means that a value is unknown.
    pub fn modes(&self) -> Option<String> {
        let ids: Vec<String> =
            Mode::all().filter(|mode| self.fits(mode)).map(|mode| mode.id()).collect();
        (!ids.is_empty()).then(|| serde_json::json!(ids).to_string())
    }
}

/// How far back a ranking goes.
pub fn window_seconds(window: &str) -> Option<Option<i64>> {
    const DAY: i64 = 24 * 60 * 60;

    match window {
        "all" => Some(None),
        "month" => Some(Some(30 * DAY)),
        "week" => Some(Some(7 * DAY)),
        "day" => Some(Some(DAY)),
        _ => None,
    }
}
