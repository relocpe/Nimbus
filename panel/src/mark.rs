//! The dotted N, ported from DotMark.cs / StatusMark.swift: N sampled on a 12×14 grid,
//! drawn at pitch 3 with 2 pt dots (36×42). The red segment runs down the diagonal once
//! when the panel opens; it's a renderer-side keyframe per dot, the view doesn't rerun.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

use rune::{Beat, Color, Easing, El, Sequence, el};

pub const COLS: usize = 12;
pub const ROWS: usize = 14;
const PITCH: f32 = 3.0;
const DOT: f32 = 2.0;
pub const SEG_STILL: f64 = 0.44;
pub const SEG_LEN: f64 = 0.23;
/// One pass of the opening sweep.
pub const SWEEP: f64 = 0.9;

/// The mark follows the panel's phase.
pub use crate::protocol::Phase as Mark;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Dot {
    None,
    Ink,
    Faint,
    Accent,
}

type Poly = [(f64, f64); 4];
const LEFT: Poly = [(6.0, 4.0), (10.0, 4.0), (10.0, 32.0), (6.0, 32.0)];
const RIGHT: Poly = [(26.0, 4.0), (30.0, 4.0), (30.0, 32.0), (26.0, 32.0)];
const BAND: Poly = [(6.0, 4.0), (10.0, 4.0), (29.0, 32.0), (25.0, 32.0)];

fn inside(x: f64, y: f64, p: &Poly) -> bool {
    let mut c = false;
    let mut j = p.len() - 1;
    for i in 0..p.len() {
        let ((xi, yi), (xj, yj)) = (p[i], p[j]);
        if (yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi {
            c = !c;
        }
        j = i;
    }
    c
}

fn centre(i: usize, j: usize) -> (f64, f64) {
    ((6 + 2 * i + 1) as f64, (4 + 2 * j + 1) as f64)
}

fn is_stem(i: usize, j: usize) -> bool {
    let (x, y) = centre(i, j);
    inside(x, y, &LEFT) || inside(x, y, &RIGHT)
}

fn is_band(i: usize, j: usize) -> bool {
    let (x, y) = centre(i, j);
    !is_stem(i, j) && inside(x, y, &BAND)
}

fn base(state: Mark, i: usize, j: usize) -> Dot {
    let (x, y) = centre(i, j);
    if is_stem(i, j) {
        return if state == Mark::Off { Dot::Faint } else { Dot::Ink };
    }
    if !is_band(i, j) {
        return Dot::None;
    }
    match state {
        Mark::On => Dot::Ink,
        Mark::Off => if (y > 10.0 && y < 14.0) || (y > 22.0 && y < 26.0) { Dot::None } else { Dot::Faint },
        Mark::Problem => if y > 13.0 && y < 23.0 { Dot::None } else { Dot::Ink },
        Mark::Checking => {
            let (from, to) = (6.0 + 24.0 * SEG_STILL, 6.0 + 24.0 * (SEG_STILL + SEG_LEN));
            if x >= from && x <= to { Dot::Accent } else { Dot::None }
        }
    }
}

/// Where along the diagonal (0…1) the segment covers this dot.
fn along(i: usize) -> f64 {
    (centre(i, 0).0 - 6.0) / 24.0
}

/// When the opening sweep lights a band dot and for how long (seconds), or None if it never does.
/// On/problem: the segment runs off the end, eased in and out. Checking: it eases out and stops
/// at the still frame, so dots there stay lit (`hold`).
fn sweep_window(state: Mark, i: usize) -> Option<(f64, f64, bool)> {
    let u = along(i);
    match state {
        Mark::Off => None,
        Mark::On | Mark::Problem => {
            let p = |e: f64| (1.0 - 2.0 * e.clamp(0.0, 1.0)).acos() / std::f64::consts::PI;
            let t0 = p(u / (1.0 + SEG_LEN)) * SWEEP;
            let t1 = p((u + SEG_LEN) / (1.0 + SEG_LEN)) * SWEEP;
            Some((t0, (t1 - t0).max(0.03), false))
        }
        Mark::Checking => {
            let span = SEG_STILL + SEG_LEN;
            let p = |e: f64| 1.0 - (1.0 - e.clamp(0.0, 1.0)).sqrt();
            if u > span {
                return None;
            }
            let t0 = p(u / span) * SWEEP;
            if u >= SEG_STILL {
                Some((t0, 0.0, true))
            } else {
                let t1 = p((u + SEG_LEN) / span) * SWEEP;
                Some((t0, (t1 - t0).max(0.03), false))
            }
        }
    }
}

const FADE: f64 = 0.05;
static HOLD: [Beat; 2] = [Beat::new(0.0).opacity(0.0), Beat::new(FADE).opacity(1.0).easing(Easing::EASE_OUT)];

/// Beats for a flash `ms` long; Sequence wants static slices, so each length is made once.
fn flash(ms: u32) -> &'static [Beat] {
    static CACHE: OnceLock<Mutex<HashMap<u32, &'static [Beat]>>> = OnceLock::new();
    let mut map = CACHE.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner());
    map.entry(ms).or_insert_with(|| {
        let d = ms as f64 / 1000.0;
        Box::leak(Box::new([
            Beat::new(0.0).opacity(0.0),
            Beat::new(FADE).opacity(1.0).easing(Easing::EASE_OUT),
            Beat::new(FADE + d).opacity(1.0),
            Beat::new(2.0 * FADE + d).opacity(0.0).easing(Easing::EASE_IN),
        ]))
    })
}

/// The mark, 36×42. `play`: Some(n) draws the sweep (a new n remounts it and plays it again);
/// None draws the mark at rest (Checking's still segment stays lit).
pub fn view(state: Mark, ink: Color, accent: Color, play: Option<u32>) -> El {
    let mut m = el().key("mark").size(36.0, 42.0).label(match state {
        Mark::Off => "Обход выключен",
        Mark::Checking => "Проверка",
        Mark::On => "Обход работает",
        Mark::Problem => "Сбой",
    });
    let faint = ink.alpha(0.3);
    for j in 0..ROWS {
        for i in 0..COLS {
            let (x, y) = (i as f32 * PITCH, j as f32 * PITCH);
            let fill = match base(state, i, j) {
                Dot::None => None,
                Dot::Ink => Some(ink),
                Dot::Faint => Some(faint),
                Dot::Accent => Some(accent),
            };
            let held = state == Mark::Checking && matches!(sweep_window(state, i), Some((_, _, true)));
            if let Some(c) = fill && !(held && is_band(i, j)) {
                m = m.child(el().key(format!("d{i}-{j}")).size(DOT, DOT).absolute(x, y).fill(c).a11y_hidden());
            }
            if !is_band(i, j) {
                continue;
            }
            if let Some((at, len, hold)) = sweep_window(state, i) {
                let Some(play) = play else {
                    if hold {
                        m = m.child(el().key(format!("h{i}-{j}")).size(DOT, DOT).absolute(x, y).fill(accent).a11y_hidden());
                    }
                    continue;
                };
                let seq = if hold {
                    Sequence::new(&HOLD)
                } else {
                    Sequence::new(flash((len * 1000.0).round() as u32))
                };
                m = m.child(
                    el().key(format!("s{play}-{i}-{j}"))
                        .size(DOT, DOT)
                        .absolute(x, y)
                        .fill(accent)
                        .sequence(seq.delay(at))
                        .a11y_hidden(),
                );
            }
        }
    }
    m
}
