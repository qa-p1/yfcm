use serde::{Deserialize, Serialize};

/// The numbers of a camera. `docs/engine.md` says what each one does. A missing one does nothing.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Params {
    #[serde(skip_serializing_if = "none")]
    pub ev: f32,
    #[serde(skip_serializing_if = "none")]
    pub con: f32,
    #[serde(skip_serializing_if = "full")]
    pub sat: f32,
    #[serde(skip_serializing_if = "none")]
    pub lo: f32,
    #[serde(skip_serializing_if = "full")]
    pub hi: f32,
    #[serde(skip_serializing_if = "one")]
    pub gam: f32,
    #[serde(skip_serializing_if = "none")]
    pub temp: f32,
    #[serde(skip_serializing_if = "none")]
    pub tint: f32,
    /// Turn of the hue in degrees, and more or less strength in percent.
    #[serde(skip_serializing_if = "both_none")]
    pub red: [f32; 2],
    #[serde(skip_serializing_if = "both_none")]
    pub green: [f32; 2],
    #[serde(skip_serializing_if = "both_none")]
    pub blue: [f32; 2],
    #[serde(skip_serializing_if = "none")]
    pub mono: f32,
    /// How much red, green and blue light a black and white film sees.
    #[serde(skip_serializing_if = "plain_mix")]
    pub mw: [f32; 3],
    #[serde(skip_serializing_if = "both_none")]
    pub sh: [f32; 2],
    #[serde(skip_serializing_if = "both_none")]
    pub mid: [f32; 2],
    #[serde(skip_serializing_if = "both_none")]
    pub hl: [f32; 2],
    #[serde(skip_serializing_if = "none")]
    pub fish: f32,
    #[serde(skip_serializing_if = "none")]
    pub ca: f32,
    #[serde(skip_serializing_if = "none")]
    pub split: f32,
    #[serde(skip_serializing_if = "none")]
    pub soft: f32,
    #[serde(skip_serializing_if = "none")]
    pub halo: f32,
    #[serde(skip_serializing_if = "none")]
    pub glow: f32,
    #[serde(skip_serializing_if = "none")]
    pub mist: f32,
    #[serde(skip_serializing_if = "none")]
    pub vig: f32,
    /// Longest side of the sensor in pixels. 0 is a camera with film.
    #[serde(skip_serializing_if = "none")]
    pub px: f32,
    #[serde(skip_serializing_if = "none")]
    pub sharp: f32,
    #[serde(skip_serializing_if = "none")]
    pub cn: f32,
    #[serde(skip_serializing_if = "none")]
    pub grain: f32,
    #[serde(skip_serializing_if = "usual_grain")]
    pub gs: f32,
    /// Steps of each colour. 0 is all of them.
    #[serde(skip_serializing_if = "none")]
    pub pal: f32,
    #[serde(skip_serializing_if = "none")]
    pub hard: f32,
    #[serde(skip_serializing_if = "none")]
    pub bleed: f32,
    #[serde(skip_serializing_if = "none")]
    pub jit: f32,
    #[serde(skip_serializing_if = "none")]
    pub scan: f32,
    #[serde(skip_serializing_if = "none")]
    pub dust: f32,
    #[serde(skip_serializing_if = "none")]
    pub scr: f32,
    #[serde(skip_serializing_if = "none")]
    pub leak: f32,
}

fn none(v: &f32) -> bool {
    *v == 0.0
}
fn one(v: &f32) -> bool {
    *v == 1.0
}
fn full(v: &f32) -> bool {
    *v == 100.0
}
fn usual_grain(v: &f32) -> bool {
    *v == 12.0
}
fn both_none(v: &[f32; 2]) -> bool {
    *v == [0.0; 2]
}
fn plain_mix(v: &[f32; 3]) -> bool {
    *v == [30.0, 59.0, 11.0]
}

impl Default for Params {
    fn default() -> Self {
        Self {
            ev: 0.0,
            con: 0.0,
            sat: 100.0,
            lo: 0.0,
            hi: 100.0,
            gam: 1.0,
            temp: 0.0,
            tint: 0.0,
            red: [0.0; 2],
            green: [0.0; 2],
            blue: [0.0; 2],
            mono: 0.0,
            mw: [30.0, 59.0, 11.0],
            sh: [0.0; 2],
            mid: [0.0; 2],
            hl: [0.0; 2],
            fish: 0.0,
            ca: 0.0,
            split: 0.0,
            soft: 0.0,
            halo: 0.0,
            glow: 0.0,
            mist: 0.0,
            vig: 0.0,
            px: 0.0,
            sharp: 0.0,
            cn: 0.0,
            grain: 0.0,
            gs: 12.0,
            pal: 0.0,
            hard: 0.0,
            bleed: 0.0,
            jit: 0.0,
            scan: 0.0,
            dust: 0.0,
            scr: 0.0,
            leak: 0.0,
        }
    }
}

impl Params {
    /// The same look without anything that is thrown like dice.
    pub fn quiet(&self) -> Self {
        Self { cn: 0.0, grain: 0.0, jit: 0.0, dust: 0.0, scr: 0.0, leak: 0.0, ..self.clone() }
    }

    /// Between these numbers (0) and others (1). Sizes go in even steps of times, so that half way between a phone of
    /// 640 pixels and film is a camera that has some more.
    pub fn between(&self, other: &Self, part: f32) -> Self {
        let mix = |a: f32, b: f32| a + (b - a) * part;
        // What 0 stands for: as many pixels as there are, as many colours as there are.
        let steps = |a: f32, b: f32, all: f32| {
            let v = [a, b].map(|v| if v <= 0.0 { all } else { v.min(all) });
            let v = v[0].powf(1.0 - part) * v[1].powf(part);
            if v >= all * 0.98 { 0.0 } else { v }
        };
        macro_rules! all {
            ($($one:ident)* ; $($list:ident)*) => {
                Self {
                    $($one: mix(self.$one, other.$one),)*
                    $($list: std::array::from_fn(|i| mix(self.$list[i], other.$list[i])),)*
                    px: steps(self.px, other.px, 4000.0),
                    pal: steps(self.pal, other.pal, 48.0).round(),
                    hard: if part < 0.5 { self.hard } else { other.hard },
                }
            };
        }
        all!(ev con sat lo hi gam temp tint mono fish ca split soft halo glow mist vig sharp cn grain gs bleed jit scan
            dust scr leak ; red green blue mw sh mid hl)
    }
}
