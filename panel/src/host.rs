//! The app side of the pipe: a thread reads commands from stdin and applies them to the
//! overlay; presses and visibility changes go out on stdout. The panel quits when stdin
//! closes, so it never outlives the app.

use std::io::{BufRead, Write};
use std::sync::atomic::{AtomicBool, Ordering};

use rune::{Key, KeyEvent, OverlayHandle, OverlayPlacement, Tx};

use crate::Panel;
use crate::motion;
use crate::protocol::{self, Command, Event, Phase};

static QUIET: AtomicBool = AtomicBool::new(true);

/// Sends one event to the app. Silent outside host mode (snapshots, the demo window).
pub fn emit(event: &Event) {
    if QUIET.load(Ordering::Relaxed) {
        return;
    }
    if matches!(event, Event::Action { .. }) {
        allow_foreground();
    }
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{}", protocol::encode(event));
    let _ = out.flush();
}

/// A press may open the app's own window (another page); Windows lets the app take the foreground from us only
/// if we say so while we hold it.
#[cfg(windows)]
fn allow_foreground() {
    #[link(name = "user32")]
    unsafe extern "system" {
        fn AllowSetForegroundWindow(process_id: u32) -> i32;
    }
    const ASFW_ANY: u32 = u32::MAX;
    unsafe { AllowSetForegroundWindow(ASFW_ANY) };
}

#[cfg(not(windows))]
fn allow_foreground() {}

pub fn start(overlay: OverlayHandle<Panel>) {
    QUIET.store(false, Ordering::Relaxed);
    let handle = overlay.clone();
    overlay.update(move |s, _| s.handle = Some(handle));
    std::thread::Builder::new()
        .name("nimbus-stdin".into())
        .spawn(move || {
            emit(&Event::Ready { version: protocol::VERSION });
            let stdin = std::io::stdin();
            for line in stdin.lock().lines() {
                let Ok(line) = line else { break };
                if line.trim().is_empty() {
                    continue;
                }
                match protocol::parse(&line) {
                    Ok(Command::Quit) => break,
                    Ok(cmd) => apply(&overlay, cmd),
                    Err(e) => eprintln!("nimbus-panel: bad command ({e}): {}", line.chars().take(120).collect::<String>()),
                }
            }
            std::process::exit(0);
        })
        .expect("stdin thread");
}

fn apply(overlay: &OverlayHandle<Panel>, cmd: Command) {
    match cmd {
        // State from the app isn't input in this window: without `animated()` Rune would land it at once.
        Command::State(m) => overlay.update_if(move |s, tx| {
            if *s.model == *m {
                return false;
            }
            tx.animated();
            // Off→On is reserved for recovery (motion-spec §5.2). A switch-on seen on screen that
            // skips Checking (a fast start between two pushes) still shows the check beat first.
            if s.visible && s.model.phase == Phase::Off && m.phase == Phase::On {
                let hold = std::time::Duration::from_secs_f32(CHECK_BEAT);
                s.mark_hold = Some((Phase::Checking, std::time::Instant::now() + hold));
                tx.wake_after(hold);
            } else if m.phase != Phase::On {
                s.mark_hold = None;
            }
            s.model = m;
            true
        }),
        Command::Glyphs { items, .. } => {
            let decoded = crate::glyphs::decode(&items);
            overlay.update(move |_, _| crate::glyphs::install(decoded));
        }
        Command::Show { x, y, width, height, align } => {
            overlay.update(move |s, tx| {
                tx.animated();
                s.align = align;
                // A reopen while the close is still playing reverses it: same key, no new cascade.
                if !s.alive {
                    s.opened = s.opened.wrapping_add(1);
                    let now = std::time::Instant::now();
                    if motion::should_sweep(
                        now.duration_since(s.epoch).as_secs_f64(),
                        s.last_sweep.map(|t| t.duration_since(s.epoch).as_secs_f64()),
                        mark_state(s.model.phase),
                        s.model.reduce_motion,
                        false,
                    ) {
                        s.sweep = s.opened;
                        s.last_sweep = Some(now);
                    }
                }
                s.alive = true;
                s.visible = true;
                s.had_focus = false;
            });
            overlay.set_placement(Some(OverlayPlacement::Rect { x, y, width, height }));
            overlay.show();
            overlay.request_keys();
            emit(&Event::Shown);
        }
        Command::Hide => overlay.update(|s, tx| hide(s, tx, "command")),
        Command::Quit => {}
    }
}

fn mark_state(p: Phase) -> motion::MarkState {
    match p {
        Phase::Off => motion::MarkState::Off,
        Phase::Checking => motion::MarkState::Checking,
        Phase::On => motion::MarkState::On,
        Phase::Problem => motion::MarkState::Problem,
    }
}

/// How long the mark holds Checking when the app jumps Off→On (the segment's hold, §5.2).
const CHECK_BEAT: f32 = 0.48;

/// Starts the close: the card leaves on `tween::CLOSE`, then `poll` hides the window.
fn hide(s: &mut Panel, tx: &mut Tx, reason: &str) {
    if !s.visible {
        return;
    }
    tx.animated();
    s.visible = false;
    s.had_focus = false;
    let after = std::time::Duration::from_secs_f32(motion::open::HIDE_AFTER);
    s.hide_at = Some(std::time::Instant::now() + after);
    tx.wake_after(after);
    if let Some(h) = &s.handle {
        h.release_keys();
    }
    emit(&Event::Hidden { reason: reason.into() });
}

/// Runs only on wakes this file asks for (the close, the check beat); nothing polls on a timer.
pub fn poll(s: &mut Panel, _now: f64, tx: &mut Tx) -> bool {
    let now = std::time::Instant::now();
    let mut changed = false;
    if let Some((_, until)) = s.mark_hold {
        if now >= until {
            tx.animated();
            s.mark_hold = None;
            changed = true;
        } else {
            tx.wake_after(until - now);
        }
    }
    match s.hide_at {
        Some(at) if !s.visible => {
            if now < at {
                tx.wake_after(at - now);
                return changed;
            }
            s.hide_at = None;
            s.alive = false;
            s.mark_hold = None;
            if let Some(h) = &s.handle {
                h.hide();
            }
            true
        }
        Some(_) => {
            s.hide_at = None;
            changed
        }
        None => changed,
    }
}

/// Focus went elsewhere: close, as a popover does. Not while our own strategy menu is up, and only
/// after the panel actually had focus since it opened (a refused key request reports a blur too).
pub fn on_focus(s: &mut Panel, focused: bool, tx: &mut Tx) {
    if focused {
        s.had_focus = s.visible;
        return;
    }
    if s.had_focus && !s.menu_open {
        hide(s, tx, "blur");
    }
}

/// Takes the keyboard back after the strategy menu closes.
pub fn refocus(s: &mut Panel, _tx: &mut Tx) {
    if s.visible && let Some(h) = &s.handle {
        h.request_keys();
    }
}

/// Esc closes; the native panel's shortcuts press the matching button.
pub fn on_key(s: &mut Panel, ev: &KeyEvent, tx: &mut Tx) -> bool {
    if ev.key == Key::Escape {
        hide(s, tx, "escape");
        return true;
    }
    let id = if ev.key == Key::Enter && ev.mods.cmd {
        "toggle"
    } else {
        match ['f', 'e', ',', 't', 'l', 'd', 'u'].into_iter().find(|c| ev.is_command(*c)) {
            Some('f') => "pick",
            Some('e') => "more",
            Some(',') => "settings",
            Some('t') => "test",
            Some('l') => "lists",
            Some('d') => "diagnostics",
            Some('u') => "update",
            _ => return false,
        }
    };
    if s.enabled(id) {
        emit(&Event::action(id));
    }
    true
}
