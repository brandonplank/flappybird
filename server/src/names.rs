//! What players may call themselves.

use crate::Failure;
use rustrict::{Censor, Type};

/// Names, or parts of them, that staff don't want. From `FLAPPY_BLOCKED_NAMES`.
#[derive(Default)]
pub struct Blocked(Vec<String>);

/// Only letters and digits, with the digits that stand in for letters as letters.
fn plain(name: &str) -> String {
    name.chars()
        .filter(char::is_ascii_alphanumeric)
        .map(|letter| match letter.to_ascii_uppercase() {
            '0' => 'O',
            '1' => 'I',
            '3' => 'E',
            '4' => 'A',
            '5' => 'S',
            '7' => 'T',
            '8' => 'B',
            letter => letter,
        })
        .collect()
}

impl Blocked {
    /// - `list`: Separated by commas.
    pub fn new(list: &str) -> Self {
        Self(list.split(',').map(plain).filter(|word| !word.is_empty()).collect())
    }

    pub fn has(&self, name: &str) -> bool {
        let is_bad = |text: &str| Censor::from_str(text).analyze().is(Type::INAPPROPRIATE);
        let plain = plain(name);
        // Letters with something between each of them, such as "B-A-D".
        let is_spread = name.split([' ', '.', '-']).filter(|part| part.len() == 1).count() > 2;

        is_bad(name)
            || (is_spread && is_bad(&plain))
            || self.0.iter().any(|word| plain.contains(word))
    }
}

/// Only what the pixel font has, in one case, so that names can't be mixed up.
pub fn clean_name(name: &str, blocked: &Blocked) -> Result<String, Failure> {
    let name = name.split_whitespace().collect::<Vec<_>>().join(" ").to_ascii_uppercase();
    let is_fine = (3..=14).contains(&name.len())
        && name.bytes().all(|b| b.is_ascii_uppercase() || b.is_ascii_digit() || b" -.".contains(&b))
        && name.bytes().any(|b| b.is_ascii_alphanumeric())
        && !name.starts_with("DELETED");

    if !is_fine {
        return Err(Failure::new(
            400,
            "bad_name",
            "Names have 3 to 14 letters, digits, spaces, dots and dashes.",
        ));
    }

    // The same code, because apps up to 0.5.1 don't know another one. Later ones check the rules
    // above before they ask, so to them it always means this.
    if blocked.has(&name) {
        return Err(Failure::new(400, "bad_name", "That name isn't allowed. Pick another one."));
    }

    Ok(name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_inappropriate_names() {
        let blocked = Blocked::new("");

        for name in ["shit", "SH1T", "s.h.i.t", "S H I T", "big shit 99", "asshole", "a55hole", "xXshitXx"] {
            assert!(clean_name(name, &blocked).is_err(), "{name}");
        }
    }

    #[test]
    fn allows_ordinary_names() {
        let blocked = Blocked::new("");

        for name in [
            "BIRD 10000", "BIRD 80085", "BIRD 69420", "FLAPPY FAN", "ANN", "BOB", "Brandon", "Thatcher",
            "Dino", "Amelia", "Jannes", "SCUNTHORPE", "CLASSIC", "BASS PLAYER", "COCKATOO", "PEACOCK",
            "ASSASSIN", "GRAPE", "ESSEX", "DICKENS", "J.R.R. T", "A B C D", "MR. T", "HANCOCK", "PIPE KING",
        ] {
            assert!(clean_name(name, &blocked).is_ok(), "{name}");
        }
    }

    #[test]
    fn refuses_what_staff_blocked() {
        let blocked = Blocked::new("birdman, Pipe Lord,,");

        for name in ["BIRDMAN", "THE BIRDM4N", "B.I.R.D.M.A.N", "PIPELORD"] {
            assert!(clean_name(name, &blocked).is_err(), "{name}");
        }

        assert!(clean_name("BIRD 12345", &blocked).is_ok());
    }
}
