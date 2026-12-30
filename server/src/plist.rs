//! Reads the binary property lists that replays are saved as.
//!
//! Anyone can send one, so it is strict and has a budget: objects can refer to
//! each other, and a small file could otherwise unfold into endless data.

use std::collections::HashMap;

#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Bool(bool),
    Int(i64),
    Real(f64),
    Date(f64),
    Data(Vec<u8>),
    Text(String),
    Array(Vec<Value>),
    Dict(HashMap<String, Value>),
}

pub fn parse(bytes: &[u8]) -> Option<Value> {
    let trailer_start = bytes.len().checked_sub(32).filter(|start| *start >= 8)?;

    if &bytes[..8] != b"bplist00" {
        return None;
    }

    let trailer = &bytes[trailer_start..];
    let mut reader = Reader {
        bytes: &bytes[..trailer_start],
        offset_size: trailer[6] as usize,
        reference_size: trailer[7] as usize,
        count: number(&trailer[8..16])?,
        table: number(&trailer[24..32])?,
        budget: 400_000,
        data_budget: bytes.len() * 2,
    };
    let sizes = 1..=8;

    if !sizes.contains(&reader.offset_size) || !sizes.contains(&reader.reference_size) {
        return None;
    }

    reader.object(number(&trailer[16..24])?, 0)
}

/// Big endian.
fn number(bytes: &[u8]) -> Option<usize> {
    let value = bytes.iter().try_fold(0u64, |sum, byte| {
        (sum >> 56 == 0).then_some(sum << 8 | u64::from(*byte))
    })?;
    usize::try_from(value).ok()
}

struct Reader<'a> {
    bytes: &'a [u8],
    offset_size: usize,
    reference_size: usize,
    count: usize,
    table: usize,
    /// How many more objects, and bytes of text and data, it may have.
    budget: usize,
    data_budget: usize,
}

impl<'a> Reader<'a> {
    fn slice(&self, start: usize, length: usize) -> Option<&'a [u8]> {
        self.bytes.get(start..start.checked_add(length)?)
    }

    fn object(&mut self, index: usize, depth: usize) -> Option<Value> {
        self.budget = self.budget.checked_sub(1)?;

        if index >= self.count || depth > 6 {
            return None;
        }

        let entry = self.table.checked_add(index.checked_mul(self.offset_size)?)?;
        let start = number(self.slice(entry, self.offset_size)?)?;
        let marker = *self.bytes.get(start)?;
        let (kind, low) = (marker >> 4, usize::from(marker & 0xF));
        let body = start + 1;

        match kind {
            0x0 => match low {
                0x8 => Some(Value::Bool(false)),
                0x9 => Some(Value::Bool(true)),
                _ => None,
            },
            0x1 => self.int(body, low).map(Value::Int),
            0x2 => self.real(body, low).map(Value::Real),
            0x3 if low == 3 => self.real(body, 3).map(Value::Date),
            0x4..=0x6 => {
                let (start, count) = self.length(body, low)?;
                let size = if kind == 0x6 { count.checked_mul(2)? } else { count };
                let bytes = self.slice(start, size)?;
                self.data_budget = self.data_budget.checked_sub(size)?;

                Some(match kind {
                    0x4 => Value::Data(bytes.to_vec()),
                    0x5 if bytes.is_ascii() => {
                        Value::Text(String::from_utf8(bytes.to_vec()).ok()?)
                    }
                    0x6 => {
                        let units: Vec<u16> = bytes
                            .as_chunks::<2>()
                            .0
                            .iter()
                            .map(|pair| u16::from_be_bytes(*pair))
                            .collect();
                        Value::Text(String::from_utf16(&units).ok()?)
                    }
                    _ => return None,
                })
            }
            0xA => {
                let (start, count) = self.length(body, low)?;
                let references = self.references(start, count)?;
                references
                    .into_iter()
                    .map(|reference| self.object(reference, depth + 1))
                    .collect::<Option<_>>()
                    .map(Value::Array)
            }
            0xD => {
                let (start, count) = self.length(body, low)?;
                let references = self.references(start, count.checked_mul(2)?)?;
                let (keys, values) = references.split_at(count);
                let mut dict = HashMap::new();

                for (key, value) in keys.iter().zip(values) {
                    let Value::Text(key) = self.object(*key, depth + 1)? else {
                        return None;
                    };
                    let value = self.object(*value, depth + 1)?;

                    // Two values for one key could mean something else elsewhere.
                    if dict.insert(key, value).is_some() {
                        return None;
                    }
                }

                Some(Value::Dict(dict))
            }
            _ => None,
        }
    }

    fn int(&self, start: usize, power: usize) -> Option<i64> {
        let bytes = self.slice(start, 1usize.checked_shl(power as u32).filter(|size| *size <= 8)?)?;
        let value = bytes.iter().fold(0u64, |sum, byte| sum << 8 | u64::from(*byte));
        // Only the longest ones have a sign.
        Some(value as i64)
    }

    fn real(&self, start: usize, power: usize) -> Option<f64> {
        match power {
            2 => Some(f32::from_be_bytes(self.slice(start, 4)?.try_into().ok()?).into()),
            3 => Some(f64::from_be_bytes(self.slice(start, 8)?.try_into().ok()?)),
            _ => None,
        }
    }

    /// Where the contents start, and how many there are.
    fn length(&self, start: usize, low: usize) -> Option<(usize, usize)> {
        if low != 0xF {
            return Some((start, low));
        }

        let marker = *self.bytes.get(start)?;

        if marker >> 4 != 0x1 {
            return None;
        }

        let power = usize::from(marker & 0xF);
        let count = usize::try_from(self.int(start + 1, power)?).ok()?;
        Some((start + 1 + (1 << power), count))
    }

    fn references(&self, start: usize, count: usize) -> Option<Vec<usize>> {
        if count > self.budget {
            return None;
        }

        self.slice(start, count.checked_mul(self.reference_size)?)?
            .chunks_exact(self.reference_size)
            .map(number)
            .collect()
    }
}
