//! The drawn set of stickers and rubber stamps. Each is made of a few flat shapes in a box of 100 by 100.
use super::{
    board::{Board, Ink, ink, shade, thin, waves},
    letters::{Font, words},
    path::{Path, Point},
};

/// The names, in the order they are shown.
pub const NAMES: [&str; 36] = [
    "heart",
    "star",
    "smile",
    "flower",
    "daisy",
    "cherry",
    "sun",
    "moon",
    "cloud",
    "rainbow",
    "bolt",
    "sparkle",
    "bow",
    "butterfly",
    "lips",
    "camera",
    "film",
    "cassette",
    "note",
    "plane",
    "mountain",
    "wave",
    "palm",
    "coffee",
    "balloon",
    "crown",
    "mushroom",
    "paw",
    "arrow",
    "circle",
    "bubble",
    "washi",
    "postmark",
    "stamp",
    "ticket",
    "approved",
];

enum Part {
    Fill(Path, [u8; 3]),
    Line(Vec<Point>, f32, [u8; 3]),
}
use Part::{Fill, Line};

fn fill(d: &str, c: [u8; 3]) -> Part {
    Fill(Path::read(d), c)
}
fn line(d: &str, w: f32, c: [u8; 3]) -> Part {
    Line(Path::read(d).0.into_iter().next().unwrap_or_default(), w, c)
}
fn round(x: f32, y: f32, r: f32, c: [u8; 3]) -> Part {
    Fill(Path::circle([x, y], r), c)
}
fn oval(x: f32, y: f32, rx: f32, ry: f32, turn: f32, c: [u8; 3]) -> Part {
    Fill(Path::oval([0.0, 0.0], rx, ry).placed([x, y], 1.0, turn), c)
}

const INK: [u8; 3] = [46, 36, 48];
const CREAM: [u8; 3] = [255, 247, 232];
const WHITE: [u8; 3] = [255, 255, 255];
const RED: [u8; 3] = [232, 65, 58];
const ROSE: [u8; 3] = [255, 150, 172];
const YELLOW: [u8; 3] = [255, 205, 66];
const ORANGE: [u8; 3] = [255, 146, 56];
const GREEN: [u8; 3] = [86, 168, 98];
const DARK_GREEN: [u8; 3] = [48, 118, 78];
const BLUE: [u8; 3] = [92, 158, 232];
const DEEP: [u8; 3] = [52, 92, 170];
const VIOLET: [u8; 3] = [164, 126, 222];
const BROWN: [u8; 3] = [142, 92, 62];

/// How a sticker is made.
#[derive(Clone, Copy, PartialEq)]
enum Made {
    /// Cut out with a white rim, a little shine and a shadow.
    Cut,
    /// A strip of half clear paper tape.
    Washi,
    /// Ink of a rubber stamp.
    Rubber,
}

/// `main` is the colour that the person may change.
fn parts(name: &str, main: Option<[u8; 3]>) -> (Vec<Part>, Made) {
    let m = |usual: [u8; 3]| main.unwrap_or(usual);
    let down = |c: [u8; 3], k: f32| c.map(|v| (f32::from(v) * k) as u8);
    let mut made = Made::Cut;
    let p = match name {
        "heart" => {
            let c = m(RED);
            vec![
                fill(
                    "M50 88C20 66 7 49 8 31C9 15 22 8 33 10C42 11 48 18 50 24C52 18 58 11 67 10C78 8 91 15 92 31C93 49 80 66 50 88Z",
                    c,
                ),
                fill("M50 88C80 66 93 49 92 31C92 25 90 20 87 17C88 42 74 62 42 81Z", down(c, 0.86)),
                oval(26.0, 27.0, 5.0, 9.0, 0.6, [255, 214, 210]),
            ]
        }
        "star" => {
            let c = m(YELLOW);
            let s = Path::star([50.0, 53.0], 5, 45.0, 21.0, -std::f32::consts::FRAC_PI_2);
            vec![
                Fill(s, c),
                fill("M50 53L50 74L76.5 89.4L70 59.5Z", down(c, 0.90)),
                fill("M50 53L70 59.5L92.8 39.1L62.3 36Z", down(c, 0.93)),
                round(41.0, 50.0, 3.4, INK),
                round(59.0, 50.0, 3.4, INK),
                line("M44 59C46 64 54 64 56 59", 2.6, INK),
            ]
        }
        "smile" => vec![
            round(50.0, 50.0, 42.0, m(YELLOW)),
            oval(36.0, 40.0, 4.6, 8.0, 0.0, INK),
            oval(64.0, 40.0, 4.6, 8.0, 0.0, INK),
            line("M25 57C32 78 68 78 75 57", 4.6, INK),
            line("M21 57L30 55", 3.6, INK),
            line("M70 55L79 57", 3.6, INK),
        ],
        "flower" | "daisy" => {
            let daisy = name == "daisy";
            let c = m(if daisy { WHITE } else { ROSE });
            let n = if daisy { 11 } else { 6 };
            let mut v: Vec<Part> = (0..n)
                .map(|i| {
                    let a = i as f32 / n as f32 * std::f32::consts::TAU;
                    let (s, co) = a.sin_cos();
                    let (far, rx, ry) = if daisy { (28.0, 16.5, 7.6) } else { (24.0, 20.0, 15.0) };
                    let tone = if i % 2 == 0 { c } else { down(c, 0.95) };
                    oval(50.0 + co * far, 50.0 + s * far, rx, ry, a, tone)
                })
                .collect();
            v.push(round(50.0, 50.0, 13.5, ORANGE));
            v.push(round(48.0, 47.5, 10.0, YELLOW));
            v
        }
        "cherry" => vec![
            line("M34 62C36 40 48 24 66 12", 3.6, BROWN),
            line("M69 66C68 44 66 28 66 12", 3.6, BROWN),
            fill("M66 12C78 4 92 10 95 24C82 28 70 24 66 12Z", GREEN),
            round(32.0, 73.0, 18.5, m(RED)),
            round(70.0, 76.0, 17.5, down(m(RED), 0.90)),
            oval(26.0, 66.0, 3.4, 5.6, 0.6, [255, 206, 200]),
            oval(64.5, 69.0, 3.2, 5.2, 0.6, [255, 206, 200]),
        ],
        "sun" => vec![
            Fill(Path::star([50.0, 50.0], 12, 46.0, 31.0, 0.13), m(ORANGE)),
            round(50.0, 50.0, 27.0, YELLOW),
            round(41.0, 47.0, 2.8, INK),
            round(59.0, 47.0, 2.8, INK),
            line("M43 56C46 61 54 61 57 56", 2.4, INK),
            oval(35.0, 54.0, 4.0, 2.6, 0.0, ROSE),
            oval(65.0, 54.0, 4.0, 2.6, 0.0, ROSE),
        ],
        "moon" => vec![
            fill("M62 8C36 6 14 26 14 51C14 77 36 95 62 91C46 84 36 69 36 50C36 31 46 15 62 8Z", m([250, 222, 128])),
            round(27.0, 47.0, 4.0, [236, 200, 104]),
            round(33.0, 68.0, 3.0, [236, 200, 104]),
            Fill(Path::star([74.0, 34.0], 4, 12.0, 4.0, 0.0), YELLOW),
            Fill(Path::star([80.0, 64.0], 4, 8.0, 2.8, 0.0), YELLOW),
        ],
        "cloud" => vec![
            fill(
                "M24 74C10 74 4 64 7 54C9 46 17 42 24 43C26 28 40 20 54 25C62 28 67 34 69 41C82 38 94 46 94 58C94 68 86 74 76 74Z",
                m([232, 243, 255]),
            ),
            fill("M24 74C16 74 10 71 8 66C24 70 70 68 92 50C96 62 90 74 76 74Z", [196, 218, 244]),
            round(42.0, 53.0, 2.8, INK),
            round(58.0, 53.0, 2.8, INK),
            line("M46 59C48 62 52 62 54 59", 2.4, INK),
        ],
        "rainbow" => {
            let bow = |r: f32, c| {
                let a: Vec<Point> = (0..=40)
                    .map(|i| {
                        let (s, co) = (std::f32::consts::PI * (1.0 + i as f32 / 40.0)).sin_cos();
                        [50.0 + co * r, 68.0 + s * r]
                    })
                    .collect();
                Line(a, 8.6, c)
            };
            vec![
                bow(42.0, RED),
                bow(34.0, ORANGE),
                bow(26.0, YELLOW),
                bow(18.0, GREEN),
                bow(10.0, BLUE),
                fill("M2 74C0 64 10 58 17 62C22 56 34 60 33 69C38 72 36 80 28 80H10C4 80 1 78 2 74Z", WHITE),
                fill("M66 74C64 64 74 58 81 62C86 56 98 60 97 69C102 72 100 80 92 80H74C68 80 65 78 66 74Z", WHITE),
            ]
        }
        "bolt" => vec![
            fill("M58 5L20 56H44L36 95L80 40H54Z", m(YELLOW)),
            fill("M36 95L80 40H69L46 68Z", down(m(YELLOW), 0.88)),
        ],
        "sparkle" => {
            let four = |x: f32, y: f32, r: f32| {
                let d = r * 0.10;
                let c = |a: Point, b: Point| (a, b);
                let mut o = vec![[x, y - r]];
                for (a, b) in [
                    c([x + d, y - d], [x + r, y]),
                    c([x + d, y + d], [x, y + r]),
                    c([x - d, y + d], [x - r, y]),
                    c([x - d, y - d], [x, y - r]),
                ] {
                    let from = *o.last().unwrap_or(&[x, y]);
                    super::path::curve(&mut o, from, a, a, b);
                }
                Path(vec![o])
            };
            vec![
                Fill(four(42.0, 54.0, 38.0), m(YELLOW)),
                Fill(four(78.0, 24.0, 18.0), m(YELLOW)),
                Fill(four(80.0, 78.0, 12.0), m(YELLOW)),
            ]
        }
        "bow" => {
            let c = m(ROSE);
            vec![
                fill("M46 56L30 92L42 88L48 94L54 58Z", down(c, 0.86)),
                fill("M54 56L70 92L58 88L52 94L46 58Z", down(c, 0.86)),
                fill("M50 50C36 30 14 22 8 30C3 38 3 62 8 70C14 78 36 70 50 50Z", c),
                fill("M50 50C64 30 86 22 92 30C97 38 97 62 92 70C86 78 64 70 50 50Z", c),
                fill("M46 50C34 44 22 42 14 46C24 47 36 52 46 53Z", down(c, 0.80)),
                fill("M54 50C66 44 78 42 86 46C76 47 64 52 54 53Z", down(c, 0.80)),
                Fill(Path::round_rect(41.0, 39.0, 18.0, 22.0, 7.0), down(c, 0.92)),
            ]
        }
        "butterfly" => {
            let c = m(BLUE);
            vec![
                fill("M49 48C38 20 12 8 6 20C2 34 20 56 49 54Z", c),
                fill("M51 48C62 20 88 8 94 20C98 34 80 56 51 54Z", c),
                fill("M49 53C28 54 14 68 20 82C30 92 46 76 49 58Z", down(c, 0.84)),
                fill("M51 53C72 54 86 68 80 82C70 92 54 76 51 58Z", down(c, 0.84)),
                oval(21.0, 28.0, 7.0, 5.0, 0.7, YELLOW),
                oval(79.0, 28.0, 7.0, 5.0, -0.7, YELLOW),
                round(30.0, 73.0, 4.4, YELLOW),
                round(70.0, 73.0, 4.4, YELLOW),
                oval(50.0, 53.0, 3.4, 18.0, 0.0, INK),
                line("M49 38C46 28 42 24 37 22", 2.0, INK),
                line("M51 38C54 28 58 24 63 22", 2.0, INK),
            ]
        }
        "lips" => {
            let c = m([222, 44, 72]);
            vec![
                fill(
                    "M5 47C18 34 32 26 41 27C46 28 49 31 50 32C51 31 54 28 59 27C68 26 82 34 95 47C82 68 66 77 50 77C34 77 18 68 5 47Z",
                    c,
                ),
                fill("M14 47C30 44 42 47 50 47C58 47 70 44 86 47C72 56 60 57 50 57C40 57 28 56 14 47Z", [120, 14, 36]),
                fill("M27 48C40 49 60 49 73 48C66 52 58 53 50 53C42 53 34 52 27 48Z", WHITE),
                oval(38.0, 66.0, 10.0, 2.8, 0.15, [255, 150, 160]),
            ]
        }
        "camera" => {
            let c = m([74, 88, 104]);
            vec![
                Fill(Path::round_rect(30.0, 18.0, 28.0, 16.0, 4.0), down(c, 0.80)),
                Fill(Path::round_rect(7.0, 27.0, 86.0, 54.0, 9.0), c),
                Fill(Path::rect(7.0, 44.0, 86.0, 21.0), down(c, 0.72)),
                round(50.0, 54.0, 21.0, CREAM),
                round(50.0, 54.0, 16.0, INK),
                round(50.0, 54.0, 9.0, DEEP),
                round(45.0, 49.0, 3.4, WHITE),
                Fill(Path::round_rect(72.0, 32.0, 14.0, 7.0, 2.0), YELLOW),
                round(17.0, 35.5, 3.6, RED),
            ]
        }
        "film" => {
            let mut v = vec![
                fill("M46 28H95V80H46Z", [62, 52, 50]),
                Fill(Path::rect(50.0, 38.0, 18.0, 32.0), [214, 150, 92]),
                Fill(Path::rect(72.0, 38.0, 18.0, 32.0), [236, 180, 116]),
                Fill(Path::round_rect(8.0, 22.0, 40.0, 64.0, 5.0), m(ORANGE)),
                Fill(Path::rect(8.0, 40.0, 40.0, 26.0), CREAM),
                Fill(Path::round_rect(5.0, 17.0, 46.0, 8.0, 3.0), INK),
                Fill(Path::round_rect(5.0, 82.0, 46.0, 8.0, 3.0), INK),
                Fill(Path::round_rect(21.0, 8.0, 14.0, 10.0, 2.0), INK),
            ];
            for i in 0..5 {
                let x = 51.0 + i as f32 * 9.0;
                v.push(Fill(Path::round_rect(x, 31.0, 5.0, 4.0, 1.0), CREAM));
                v.push(Fill(Path::round_rect(x, 73.0, 5.0, 4.0, 1.0), CREAM));
            }
            v
        }
        "cassette" => vec![
            Fill(Path::round_rect(5.0, 20.0, 90.0, 60.0, 7.0), m(VIOLET)),
            Fill(Path::round_rect(13.0, 27.0, 74.0, 34.0, 4.0), CREAM),
            Fill(Path::rect(13.0, 33.0, 74.0, 3.6), RED),
            Fill(Path::rect(13.0, 38.0, 74.0, 3.6), ORANGE),
            Fill(Path::round_rect(25.0, 43.0, 50.0, 15.0, 7.5), INK),
            round(34.0, 50.5, 5.0, WHITE),
            round(66.0, 50.5, 5.0, WHITE),
            fill("M24 80L29 67H71L76 80Z", down(m(VIOLET), 0.75)),
            round(37.0, 74.0, 2.2, INK),
            round(63.0, 74.0, 2.2, INK),
        ],
        "note" => vec![
            fill("M36 18L84 8V24L36 34Z", m(DEEP)),
            Fill(Path::rect(34.0, 18.0, 6.4, 58.0), m(DEEP)),
            Fill(Path::rect(77.6, 10.0, 6.4, 56.0), m(DEEP)),
            oval(27.0, 77.0, 14.0, 10.5, -0.35, m(DEEP)),
            oval(70.5, 67.0, 14.0, 10.5, -0.35, m(DEEP)),
        ],
        "plane" => vec![
            fill("M4 50L95 10L62 88L45 62Z", m([236, 243, 250])),
            fill("M45 62L95 10L36 57L38 84Z", [176, 196, 220]),
            fill("M38 84L45 62L53 73Z", [140, 164, 194]),
            fill("M4 50L95 10L36 57Z", WHITE),
        ],
        "mountain" => vec![
            round(70.0, 28.0, 13.0, YELLOW),
            fill("M4 84L36 24L68 84Z", m(DEEP)),
            fill("M36 24L46.6 44L40 41L35 48L29 42L25 44.6Z", WHITE),
            fill("M40 84L66 42L96 84Z", down(m(DEEP), 0.78)),
            fill("M66 42L74.6 54L69 53L65 58L60 53L58.6 54Z", WHITE),
            fill("M4 84C24 76 74 76 96 84V89H4Z", GREEN),
        ],
        "wave" => vec![
            fill(
                "M4 82C8 40 32 14 62 18C82 21 94 38 88 54C84 44 72 40 63 46C54 53 58 68 72 72C80 74 90 72 96 70V88H4Z",
                m(BLUE),
            ),
            fill("M4 82C16 66 34 62 50 72C66 82 82 82 96 74V88H4Z", down(m(BLUE), 0.76)),
            line("M20 58C27 40 42 28 60 29", 4.0, WHITE),
            round(82.0, 57.0, 3.2, WHITE),
            round(90.0, 62.0, 2.2, WHITE),
            round(78.0, 64.0, 2.0, WHITE),
        ],
        "palm" => vec![
            fill("M46 92C48 72 46 54 42 40L51 38C56 54 57 74 56 92Z", BROWN),
            fill("M47 38C34 24 16 26 7 42C22 38 34 38 47 42Z", m(GREEN)),
            fill("M47 38C60 22 80 26 92 44C76 38 62 38 47 42Z", m(GREEN)),
            fill("M47 38C40 20 26 10 14 14C26 20 36 28 45 41Z", DARK_GREEN),
            fill("M47 38C56 20 72 8 86 14C72 20 60 28 50 41Z", DARK_GREEN),
            fill("M46 40C34 44 24 56 25 70C32 58 40 50 49 44Z", DARK_GREEN),
            fill("M48 40C60 44 70 56 70 70C62 58 56 50 47 44Z", DARK_GREEN),
            round(44.0, 44.0, 4.6, [110, 66, 44]),
            round(52.0, 45.0, 4.6, [110, 66, 44]),
            fill("M20 92C34 84 68 84 82 92Z", [240, 212, 150]),
        ],
        "coffee" => vec![
            line("M74 46C92 42 94 70 72 68", 6.4, m(CREAM)),
            fill("M18 38H78V62C78 80 66 88 48 88C30 88 18 80 18 62Z", m(CREAM)),
            oval(48.0, 39.0, 30.0, 7.0, 0.0, BROWN),
            line("M36 26C30 20 40 14 34 6", 3.4, [186, 172, 166]),
            line("M50 26C44 20 54 14 48 6", 3.4, [186, 172, 166]),
            line("M64 26C58 20 68 14 62 6", 3.4, [186, 172, 166]),
            fill("M48 77C40 71 37 66 38 62C39 58 45 58 48 63C51 58 57 58 58 62C59 66 56 71 48 77Z", RED),
        ],
        "balloon" => vec![
            line("M50 72C46 80 55 86 50 97", 2.0, INK),
            fill("M50 6C72 6 82 22 80 38C78 54 62 66 50 69C38 66 22 54 20 38C18 22 28 6 50 6Z", m(RED)),
            fill("M45 74L50 67L55 74Z", down(m(RED), 0.82)),
            oval(35.0, 27.0, 5.0, 9.0, 0.45, [255, 208, 200]),
        ],
        "crown" => vec![
            fill("M10 78L6 30L28 50L50 16L72 50L94 30L90 78Z", m(YELLOW)),
            Fill(Path::rect(10.0, 68.0, 80.0, 12.0), down(m(YELLOW), 0.84)),
            round(6.0, 29.0, 5.0, RED),
            round(50.0, 15.0, 5.6, RED),
            round(94.0, 29.0, 5.0, RED),
            round(30.0, 74.0, 3.4, BLUE),
            round(50.0, 74.0, 3.4, RED),
            round(70.0, 74.0, 3.4, BLUE),
        ],
        "mushroom" => vec![
            fill("M38 52H62C60 66 64 78 66 86C60 94 40 94 34 86C36 78 40 66 38 52Z", CREAM),
            fill("M6 52C6 26 26 10 50 10C74 10 94 26 94 52C80 60 20 60 6 52Z", m(RED)),
            round(33.0, 31.0, 7.6, WHITE),
            round(58.0, 23.0, 6.0, WHITE),
            round(72.0, 42.0, 6.6, WHITE),
            round(49.0, 45.0, 5.0, WHITE),
            round(18.0, 46.0, 4.4, WHITE),
        ],
        "paw" => vec![
            fill("M50 46C64 46 78 62 78 74C78 86 66 88 50 82C34 88 22 86 22 74C22 62 36 46 50 46Z", m(BROWN)),
            oval(20.0, 46.0, 8.6, 11.6, -0.4, m(BROWN)),
            oval(38.0, 27.0, 9.0, 12.6, -0.12, m(BROWN)),
            oval(62.0, 27.0, 9.0, 12.6, 0.12, m(BROWN)),
            oval(80.0, 46.0, 8.6, 11.6, 0.4, m(BROWN)),
        ],
        "arrow" => vec![line("M8 74C24 40 52 28 84 34", 7.0, m(INK)), line("M66 14L88 35L62 50", 7.0, m(INK))],
        "circle" => vec![Line(
            (0..=78)
                .map(|i| {
                    let t = i as f32 / 72.0;
                    let (s, c) = (-0.9 + t * std::f32::consts::TAU).sin_cos();
                    let r = 40.0 + 3.0 * (t * 5.0).sin() + 4.0 * t;
                    [50.0 + c * r, 50.0 + s * r * 0.78]
                })
                .collect(),
            5.0,
            m(RED),
        )],
        "bubble" => vec![
            fill(
                "M50 14C76 14 94 28 94 46C94 64 76 77 52 77C46 77 41 76 36 75L15 90L20 67C11 62 6 55 6 46C6 28 24 14 50 14Z",
                m(WHITE),
            ),
            round(32.0, 46.0, 5.0, INK),
            round(50.0, 46.0, 5.0, INK),
            round(68.0, 46.0, 5.0, INK),
        ],
        "washi" => {
            made = Made::Washi;
            let c = m([245, 190, 120]);
            let mut o: Vec<Point> = Vec::new();
            for i in 0..=8 {
                o.push([if i % 2 == 0 { 0.0 } else { 2.6 }, 36.0 + i as f32 * 3.5]);
            }
            for i in 0..=8 {
                o.push([if i % 2 == 0 { 100.0 } else { 97.4 }, 64.0 - i as f32 * 3.5]);
            }
            let mut v = vec![Fill(Path(vec![o]), c)];
            for i in 0..9 {
                let x = 9.0 + i as f32 * 10.6;
                v.push(round(x, if i % 2 == 0 { 43.5 } else { 56.5 }, 3.0, WHITE));
            }
            v
        }
        "postmark" => {
            made = Made::Rubber;
            let c = m([48, 50, 88]);
            let ring = |r: f32, w: f32| {
                let p = (0..=72).map(|i| {
                    let (s, co) = (i as f32 / 72.0 * std::f32::consts::TAU).sin_cos();
                    [33.0 + co * r, 50.0 + s * r]
                });
                Line(p.collect(), w, c)
            };
            let mut v = vec![ring(29.0, 2.2), ring(18.5, 1.6)];
            for i in 0..4 {
                let y = 34.0 + i as f32 * 11.0;
                v.push(line(&format!("M63 {y}C70 {} 76 {} 82 {y}S94 {} 99 {y}", y - 6.0, y + 6.0, y + 6.0), 2.2, c));
            }
            let (t, w) = words(Font::Plain, "YFCM", 12.0);
            v.push(Fill(t.placed([33.0 - w / 2.0, 54.0], 1.0, 0.0), c));
            v.push(Fill(Path::star([33.0, 26.5], 5, 3.6, 1.6, -1.57), c));
            v.push(Fill(Path::star([33.0, 74.0], 5, 3.6, 1.6, -1.57), c));
            v
        }
        "stamp" => {
            let c = m([226, 106, 84]);
            let mut o: Vec<Point> = Vec::new();
            // The teeth of a postage stamp.
            let mut side = |from: Point, to: Point, n: usize| {
                let d = [(to[0] - from[0]) / n as f32, (to[1] - from[1]) / n as f32];
                for i in 0..n {
                    let a = [from[0] + d[0] * i as f32, from[1] + d[1] * i as f32];
                    o.push([a[0] + d[0] * 0.22, a[1] + d[1] * 0.22]);
                    let inwards = [-d[1], d[0]];
                    for k in 0..=6 {
                        let (s, co) = (k as f32 / 6.0 * std::f32::consts::PI).sin_cos();
                        let t = 0.5 - 0.28 * co;
                        o.push([a[0] + d[0] * t + inwards[0] * s * 0.28, a[1] + d[1] * t + inwards[1] * s * 0.28]);
                    }
                }
            };
            side([16.0, 6.0], [84.0, 6.0], 9);
            side([84.0, 6.0], [84.0, 94.0], 12);
            side([84.0, 94.0], [16.0, 94.0], 9);
            side([16.0, 94.0], [16.0, 6.0], 12);
            let (t, w) = words(Font::Plain, "20", 13.0);
            vec![
                Fill(Path(vec![o]), CREAM),
                Fill(Path::rect(24.0, 14.0, 52.0, 72.0), c),
                round(58.0, 36.0, 9.0, YELLOW),
                fill("M24 74L42 46L56 66L63 57L76 74V86H24Z", down(c, 0.60)),
                Fill(t.placed([72.0 - w, 82.0], 1.0, 0.0), CREAM),
            ]
        }
        "ticket" => {
            let (t, w) = words(Font::Plain, "ADMIT ONE", 13.0);
            let c = m([244, 196, 92]);
            let mut v = vec![
                fill("M4 28H96V42C90 42 87 46 87 50C87 54 90 58 96 58V72H4V58C10 58 13 54 13 50C13 46 10 42 4 42Z", c),
                Fill(t.placed([50.0 - w / 2.0, 54.4], 1.0, 0.0), INK),
            ];
            for y in [34.0, 65.0] {
                v.push(line(&format!("M20 {y}H80"), 1.6, down(c, 0.66)));
            }
            v
        }
        "approved" => {
            made = Made::Rubber;
            let c = m([196, 40, 44]);
            let (t, w) = words(Font::Plain, "KEEP", 27.0);
            vec![
                line("M8 30H92V70H8Z", 3.4, c),
                line("M8 70V30", 3.4, c),
                line("M13 35H87V65H13Z", 1.4, c),
                line("M13 65V35", 1.4, c),
                Fill(t.placed([50.0 - w / 2.0, 59.4], 1.0, 0.0), c),
            ]
        }
        _ => return (Vec::new(), made),
    };
    (p, made)
}

/// Draws a sticker with its middle at `at`. `wide` is its box, all in units of the board. Not every name is known.
pub fn sticker(b: &mut Board, name: &str, at: Point, wide: f32, angle: f32, colour: Option<[u8; 3]>) -> bool {
    let (parts, made) = parts(name, colour);
    if parts.is_empty() {
        return false;
    }
    let k = wide / 100.0;
    let place = |p: &Path| p.map(|q| [q[0] - 50.0, q[1] - 50.0]).placed(at, k, angle);
    let points = |v: &[Point]| place(&Path::poly(v)).0.into_iter().next().unwrap_or_default();
    // Rough places that belong to the sticker and not to the page.
    let salt = name.bytes().fold(7u32, |a, b| a.wrapping_mul(31).wrapping_add(u32::from(b)));
    let own = |x: f32, y: f32| [(x - at[0]) / k, (y - at[1]) / k];
    if made == Made::Cut {
        // A rim of white paper around all of it, and the shadow of that.
        let mut rim = Board::new(b.scale, b.window);
        for p in &parts {
            match p {
                Fill(p, _) => rim.grown(&place(p), 3.4 * k, |_, _| [1.0; 4]),
                Line(v, w, _) => rim.line(&points(v), (w + 6.8) * k, [1.0; 4]),
            }
        }
        let mut under = Path::default();
        for p in &parts {
            if let Fill(p, _) = p {
                under = under.with(place(p));
            }
        }
        for (dy, sigma, a) in [(1.0, 1.0, 0.20), (3.0, 3.6, 0.20)] {
            for o in &under.0 {
                let moved = Path(vec![o.iter().map(|p| [p[0] + dy * 0.5 * k, p[1] + (dy + 1.0) * k]).collect()]);
                let share = a / (under.0.len() as f32).sqrt();
                b.soft(&moved, sigma * k, |_, _| [0.10, 0.06, 0.06, share]);
            }
        }
        for (o, r) in b.px.iter_mut().zip(&rim.px) {
            let a = r[3];
            let paper = [0.995, 0.990, 0.980];
            (0..3).for_each(|n| o[n] = o[n] * (1.0 - a) + paper[n] * a);
            o[3] = o[3] * (1.0 - a) + a;
        }
    }
    if made == Made::Washi
        && let Some(Fill(p, _)) = parts.first()
    {
        b.soft(&place(p).map(|q| [q[0], q[1] + 0.8 * k]), 1.1 * k, |_, _| [0.0, 0.0, 0.0, 0.20]);
    }
    for (i, p) in parts.iter().enumerate() {
        let (Fill(_, c) | Line(_, _, c)) = p;
        let c = ink(*c);
        let paint = |x: f32, y: f32| -> Ink {
            let o = own(x, y);
            match made {
                // Print has a little life, and light falls from the upper left.
                Made::Cut => shade(c, 0.030 * waves(o[0] / 1.4, o[1] / 1.4, salt) - 0.0010 * (o[0] + o[1])),
                Made::Washi => {
                    let fibre = waves(o[0] / 9.0, o[1] / 1.1, salt);
                    thin(shade(c, 0.05 * fibre), if i == 0 { 0.72 + 0.06 * fibre } else { 0.55 })
                }
                // Rubber never gives all its ink.
                Made::Rubber => {
                    let v = waves(o[0] / 2.2, o[1] / 2.2, salt) * 0.6 + waves(o[0] / 13.0, o[1] / 13.0, salt + 5) * 0.6;
                    thin(c, (0.72 + 0.42 * v).clamp(0.12, 0.92))
                }
            }
        };
        match p {
            Fill(p, _) => b.fill_by(&place(p), paint),
            Line(v, w, _) => {
                let v: Vec<_> = points(v).into_iter().map(|p| (p, 1.0)).collect();
                b.pen(&v, w * k, paint);
            }
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_sticker_is_drawn_and_stays_near_its_box() {
        for name in NAMES {
            let mut b = Board::new(100.0, [0, 0, 100, 100]);
            assert!(sticker(&mut b, name, [0.5, 0.5], 0.8, 0.0, None), "{name}");
            let seen = b.px.iter().filter(|p| p[3] > 0.5).count();
            assert!(seen > 250, "{name} is nearly nothing: {seen}");
            let rim = (0..100).filter(|i| b.px[*i][3] > 0.3 || b.px[9900 + i][3] > 0.3).count();
            assert_eq!(rim, 0, "{name} goes past its place");
        }
        assert!(!sticker(&mut Board::new(10.0, [0, 0, 10, 10]), "nothing", [0.5; 2], 1.0, 0.0, None));
    }

    #[test]
    fn its_colour_can_be_changed() {
        let draw = |c| {
            let mut b = Board::new(100.0, [0, 0, 100, 100]);
            sticker(&mut b, "heart", [0.5, 0.5], 0.9, 0.0, c);
            b.px[45 * 100 + 45]
        };
        let (red, blue) = (draw(None), draw(Some([20, 40, 220])));
        assert!(red[0] > red[2] + 0.3 && blue[2] > blue[0] + 0.3);
    }
}
