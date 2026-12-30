use std::fmt;

use crate::{Table, colour::Rgb};

/// Why a `.cube` file could not be read.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CubeError {
    /// No size, or one that nobody uses.
    Size,
    /// Fewer or more colours than the size says.
    Count { want: usize, have: usize },
    /// A line that is neither a word of the format nor three numbers.
    Line(usize),
}
impl fmt::Display for CubeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Size => write!(f, "the size of the table is missing or not between 2 and 129"),
            Self::Count { want, have } => write!(f, "the table has {have} colours and should have {want}"),
            Self::Line(n) => write!(f, "line {n} is not a colour"),
        }
    }
}
impl std::error::Error for CubeError {}

/// A `.cube` file and the title in it. One-dimensional tables become a cube too.
pub fn read_cube(text: &str) -> Result<(Option<String>, Table), CubeError> {
    let (mut title, mut size, mut flat) = (None, 0, 0);
    let (mut low, mut high) = ([0.0; 3], [1.0; 3]);
    let mut cells: Vec<Rgb> = Vec::new();
    for (i, line) in text.trim_start_matches('\u{feff}').lines().enumerate() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let bad = || CubeError::Line(i + 1);
        let (word, rest) = line.split_once(char::is_whitespace).unwrap_or((line, ""));
        match word {
            "TITLE" => title = Some(rest.trim().trim_matches('"').to_owned()).filter(|t| !t.is_empty()),
            "LUT_3D_SIZE" => size = rest.trim().parse().map_err(|_| CubeError::Size)?,
            "LUT_1D_SIZE" => flat = rest.trim().parse().map_err(|_| CubeError::Size)?,
            "DOMAIN_MIN" => low = numbers(rest).ok_or_else(bad)?,
            "DOMAIN_MAX" => high = numbers(rest).ok_or_else(bad)?,
            "LUT_3D_INPUT_RANGE" | "LUT_1D_INPUT_RANGE" => {
                let mut n = rest.split_whitespace().map(str::parse::<f32>);
                let (Some(Ok(a)), Some(Ok(b)), None) = (n.next(), n.next(), n.next()) else { return Err(bad()) };
                (low, high) = ([a; 3], [b; 3]);
            }
            _ if word.starts_with(|c: char| c.is_ascii_alphabetic()) && !word.eq_ignore_ascii_case("nan") => {}
            _ => cells.push(numbers(line).ok_or_else(bad)?),
        }
    }
    let table = if (2..=129).contains(&size) {
        let have = cells.len();
        Table::from_cells(size, cells).ok_or(CubeError::Count { want: size.pow(3), have })?
    } else if size == 0 && (2..=65_536).contains(&flat) {
        if cells.len() != flat {
            return Err(CubeError::Count { want: flat, have: cells.len() });
        }
        let along = |v: f32, i: usize| {
            let at = v * (flat - 1) as f32;
            let k = (at as usize).min(flat - 2);
            cells[k][i] + (cells[k + 1][i] - cells[k][i]) * (at - k as f32)
        };
        Table::of(65, |c| [along(c[0], 0), along(c[1], 1), along(c[2], 2)])
    } else {
        return Err(CubeError::Size);
    };
    if low == [0.0; 3] && high == [1.0; 3] {
        return Ok((title, table));
    }
    if (0..3).any(|i| high[i] <= low[i]) {
        return Err(CubeError::Size);
    }
    Ok((title, Table::of(table.size(), |c| table.at([0, 1, 2].map(|i| (c[i] - low[i]) / (high[i] - low[i]))))))
}

fn numbers(line: &str) -> Option<Rgb> {
    let mut n = line.split_whitespace().map(|v| v.parse::<f32>().ok().filter(|v| v.is_finite()));
    let out = [n.next()??, n.next()??, n.next()??];
    n.next().is_none().then_some(out)
}

pub fn write_cube(title: &str, table: &Table) -> String {
    let title: String = title.chars().filter(|c| !c.is_control() && *c != '"').collect();
    let mut out = format!("TITLE \"{title}\"\nLUT_3D_SIZE {}\n", table.size());
    for [r, g, b] in table.cells() {
        out.push_str(&format!("{r:.6} {g:.6} {b:.6}\n"));
    }
    out
}
