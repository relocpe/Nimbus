//! The app side of the pipe: a thread reads commands from stdin and applies them to the
//! overlay; presses and visibility changes go out on stdout. The panel quits when stdin
//! closes, so it never outlives the app.

use std::io::{BufRead, Write};
use std::sync::atomic::{AtomicBool, Ordering};

use rune::{Key, KeyEvent, OverlayHandle, OverlayPlacement, Tx};

use crate::Panel;
use crate::protocol::{self, Command, Event};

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
        Command::State(m) => overlay.update_if(move |s, _| {
            if *s.model == *m {
                return false;
            }
            s.model = m;
            true
        }),
        Command::Glyphs { items, .. } => {
            let decoded = crate::glyphs::decode(&items);
            overlay.update(move |_, _| crate::glyphs::install(decoded));
        }
        Command::Show { x, y, width, height, align } => {
            overlay.update(move |s, _| {
                s.align = align;
                s.opened = s.opened.wrapping_add(1);
                s.visible = true;
                s.had_focus = false;
            });
            overlay.set_placement(Some(OverlayPlacement::Rect { x, y, width, height }));
            overlay.show();
            overlay.request_keys();
            emit(&Event::Shown);
        }
        Command::Hide => {
            overlay.update(|s, _| s.visible = false);
            overlay.hide();
            emit(&Event::Hidden { reason: "command".into() });
        }
        Command::Quit => {}
    }
}

fn hide(s: &mut Panel, reason: &str) {
    if !s.visible {
        return;
    }
    s.visible = false;
    s.had_focus = false;
    if let Some(h) = &s.handle {
        h.hide();
    }
    emit(&Event::Hidden { reason: reason.into() });
}

/// Focus went elsewhere: close, as a popover does. Not while our own strategy menu is up, and only
/// after the panel actually had focus since it opened (a refused key request reports a blur too).
pub fn on_focus(s: &mut Panel, focused: bool, _tx: &mut Tx) {
    if focused {
        s.had_focus = s.visible;
        return;
    }
    if s.had_focus && !s.menu_open {
        hide(s, "blur");
    }
}

/// Takes the keyboard back after the strategy menu closes.
pub fn refocus(s: &mut Panel, _tx: &mut Tx) {
    if s.visible && let Some(h) = &s.handle {
        h.request_keys();
    }
}

/// Esc closes; the native panel's shortcuts press the matching button.
pub fn on_key(s: &mut Panel, ev: &KeyEvent, _tx: &mut Tx) -> bool {
    if ev.key == Key::Escape {
        hide(s, "escape");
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
