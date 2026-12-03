//! `--tray`: the dotted N in the menu bar / tray, the same frames the native apps ship
//! (macos/Resources). A click shows the panel under the icon and replays the mark sweep;
//! the menu switches the mock state. While checking the icon runs its 12-frame wave,
//! at most 20 s, as in the native apps.

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use rune::{App, Tray, TrayEvent, TrayIcon, TrayItem, TraySpec};

use crate::State;
use crate::mark::Mark;

macro_rules! frame {
    ($name:literal) => {
        include_bytes!(concat!("../../../macos/Resources/nimbus-menubar-", $name, "@2x.png"))
    };
}

static WAVE: [&[u8]; 12] = [
    frame!("connecting-00"), frame!("connecting-01"), frame!("connecting-02"), frame!("connecting-03"),
    frame!("connecting-04"), frame!("connecting-05"), frame!("connecting-06"), frame!("connecting-07"),
    frame!("connecting-08"), frame!("connecting-09"), frame!("connecting-10"), frame!("connecting-11"),
];

fn decode(bytes: &[u8]) -> TrayIcon {
    let mut reader = png::Decoder::new(std::io::Cursor::new(bytes)).read_info().expect("tray png");
    let mut buf = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).expect("tray png frame");
    buf.truncate(info.buffer_size());
    // Template frames are black + alpha. macOS tints them; elsewhere draw them white.
    if !cfg!(target_os = "macos") {
        for px in buf.chunks_exact_mut(4) {
            px[0] = 255;
            px[1] = 255;
            px[2] = 255;
        }
    }
    TrayIcon::rgba(info.width, info.height, buf).template(true)
}

fn still(mark: Mark) -> TrayIcon {
    decode(match mark {
        Mark::Off => frame!("off"),
        Mark::On => frame!("on"),
        Mark::Problem => frame!("fail"),
        Mark::Checking => frame!("connecting-static"),
    })
}

fn menu(mark: Mark) -> Vec<TrayItem> {
    vec![
        TrayItem::check("off", "Выключен", mark == Mark::Off),
        TrayItem::check("checking", "Проверка", mark == Mark::Checking),
        TrayItem::check("on", "Работает", mark == Mark::On),
        TrayItem::check("problem", "Сбой", mark == Mark::Problem),
        TrayItem::Separator,
        TrayItem::action("quit", "Выйти"),
    ]
}

pub fn attach(app: App<State>) -> App<State> {
    let app = app.keep_running().windowless().accessory();
    let handle = app.handle();
    let slot: Arc<Mutex<Option<Tray>>> = Arc::new(Mutex::new(None));
    let checking_since: Arc<Mutex<Option<Instant>>> = Arc::new(Mutex::new(None));

    let set_mark = {
        let (slot, since, handle) = (slot.clone(), checking_since.clone(), handle.clone());
        move |mark: Mark| {
            handle.update(move |s, _| s.mark = mark);
            *since.lock().unwrap_or_else(|e| e.into_inner()) = (mark == Mark::Checking).then(Instant::now);
            if let Some(tray) = slot.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
                let _ = tray.set_icon(still(mark));
                tray.set_menu(menu(mark));
            }
        }
    };

    let cb_slot = slot.clone();
    let spec = TraySpec::new("dev.nimbus.rune-panel", "Nimbus", still(Mark::On)).tooltip("Nimbus").menu(menu(Mark::On));
    let result = Tray::new(spec, move |event| match event {
        TrayEvent::Activate { token } => {
            if handle.is_visible() {
                handle.hide();
                return;
            }
            let rect = cb_slot.lock().unwrap_or_else(|e| e.into_inner()).as_ref().and_then(|t| t.rect());
            if let Some([x, y, w, h]) = rect {
                // Under the icon on a top bar, above it on a bottom taskbar.
                let px = x + w / 2 - (crate::WIDTH as i32) / 2;
                let py = if y < 200 { y + h + 6 } else { y - crate::HEIGHT_OFF as i32 - 6 };
                handle.set_position((px.max(0), py.max(0)));
            }
            handle.update(|s, _| s.opened += 1);
            match token {
                Some(t) => handle.activate(t),
                None => handle.open(),
            }
        }
        TrayEvent::Menu(id) => match id.as_str() {
            "off" => set_mark(Mark::Off),
            "checking" => set_mark(Mark::Checking),
            "on" => set_mark(Mark::On),
            "problem" => set_mark(Mark::Problem),
            "quit" => handle.quit(),
            _ => {}
        },
        _ => {}
    });
    match result {
        Ok(tray) => *slot.lock().unwrap_or_else(|e| e.into_inner()) = Some(tray),
        Err(err) => eprintln!("nimbus: no tray here: {err}"),
    }

    // The wave: 100 ms a frame while checking, then the still frame after 20 s.
    let wave_slot = slot.clone();
    std::thread::spawn(move || {
        let frames: Vec<TrayIcon> = WAVE.iter().map(|b| decode(b)).collect();
        let mut last = None;
        loop {
            std::thread::sleep(Duration::from_millis(100));
            let since = *checking_since.lock().unwrap_or_else(|e| e.into_inner());
            let Some(started) = since else { last = None; continue };
            let elapsed = started.elapsed();
            let frame = if elapsed >= Duration::from_secs(20) { None } else { Some((elapsed.as_millis() / 100 % 12) as usize) };
            if frame == last {
                continue;
            }
            last = frame;
            if let Some(tray) = wave_slot.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
                let _ = tray.set_icon(match frame {
                    Some(i) => frames[i].clone(),
                    None => still(Mark::Checking),
                });
            }
        }
    });
    app
}
