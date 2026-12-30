//! The categories of the leaderboard.
//!
//! Rounds are only compared with others that were just as hard, so there is one
//! board for every combination of physics, pipes and difficulty. Any of them can
//! be asked for by its id, such as `original-still-1.25up-narrow-close`. The app
//! shows the featured ones.

use crate::game::{Difficulty, Physics, STILL_PIPES};
use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Board {
    pub physics: Physics,
    /// Whether the round got as far as the moving pipes.
    pub moving: bool,
    pub difficulty: Difficulty,
}

impl Board {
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

    pub fn parse(id: &str) -> Option<Self> {
        let parts: Vec<&str> = id.split('-').collect();
        let [physics, pipes, speed, gap, spacing] = parts[..] else {
            return None;
        };
        let base = speed.strip_suffix("up");

        Some(Self {
            physics: Physics::named(physics)?,
            moving: match pipes {
                "moving" => true,
                "still" => false,
                _ => return None,
            },
            difficulty: Difficulty::new(base.unwrap_or(speed), base.is_some(), gap, spacing)?,
        })
    }
}

#[derive(Serialize)]
pub struct Featured {
    pub id: &'static str,
    pub name: &'static str,
    pub group: &'static str,
}

const fn featured(group: &'static str, name: &'static str, id: &'static str) -> Featured {
    Featured { id, name, group }
}

/// To feature another board, add its id here.
pub const FEATURED: &[Featured] = &[
    featured("standard", "Original", "original-still-1-normal-normal"),
    featured("standard", "Legacy", "legacy-still-1-normal-normal"),
    featured("standard", "Classic", "classic-still-1-normal-normal"),
    featured("moving", "Original: Moving Pipes", "original-moving-1-normal-normal"),
    featured("moving", "Legacy: Moving Pipes", "legacy-moving-1-normal-normal"),
    featured("moving", "Classic: Moving Pipes", "classic-moving-1-normal-normal"),
    featured("challenge", "Double Speed", "original-still-2-normal-normal"),
    featured("challenge", "Speed Up", "original-still-1up-normal-normal"),
    featured("challenge", "Narrow Gaps", "original-still-1-narrow-normal"),
    featured("challenge", "Like Version 1.3", "original-still-1-normal-far"),
    featured("challenge", "Hardcore", "original-still-2up-narrow-close"),
];

/// How far back a board goes.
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
