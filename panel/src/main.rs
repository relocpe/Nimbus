//! nimbus-panel: Nimbus's main panel, drawn with Rune.
//!
//! The Mac and Windows apps start it and drive it over stdin/stdout (see `protocol`).
//! It opens as a non-activating panel at the rect the app gives (under the menu bar icon,
//! over the tray) and closes when it loses focus.
//!
//!   nimbus-panel                          host mode, for the apps
//!   nimbus-panel --window [scene]         the panel in a window with sample data
//!   nimbus-panel --snap out.png --scene on-dark --scale 2      (debug builds, or --features tooling)

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod glyphs;
mod host;
mod icons;
mod mark;
mod motion;
mod protocol;
mod samples;
mod theme;
mod view;

use rune::{AppSpec, KeyPolicy, OverlayHandle, OverlayInput, OverlayOptions, OverlaySpec};

use protocol::{Align, Model, Phase};

pub struct Panel {
    pub model: Box<Model>,
    pub align: Align,
    /// Key of the card's presence: bumped on a show after a full hide, not on a reopen mid-close.
    pub opened: u32,
    /// Bumped when an open should play the mark's sweep (`motion::should_sweep`: not in Off, not
    /// under Reduce Motion, at most every 30 s).
    pub sweep: u32,
    pub last_sweep: Option<std::time::Instant>,
    pub epoch: std::time::Instant,
    /// The card is wanted on screen.
    pub visible: bool,
    /// The window is up (the card may be closing).
    pub alive: bool,
    pub hide_at: Option<std::time::Instant>,
    /// The mark shows this phase until then instead of the model's (the Off→On check beat).
    pub mark_hold: Option<(Phase, std::time::Instant)>,
    pub had_focus: bool,
    pub menu_open: bool,
    pub handle: Option<OverlayHandle<Panel>>,
}

impl Panel {
    fn new(model: Model) -> Panel {
        Panel {
            model: Box::new(model), align: Align::Top, opened: 0, sweep: u32::MAX, last_sweep: None, epoch: std::time::Instant::now(),
            visible: false, alive: false, hide_at: None, mark_hold: None, had_focus: false, menu_open: false, handle: None,
        }
    }

    /// The sweep for the mark: in the overlay only on an open `should_sweep` picked; in a plain
    /// window (snapshots) always, as before.
    pub fn sweep_play(&self) -> Option<u32> {
        if self.handle.is_none() {
            return Some(0);
        }
        (self.sweep == self.opened && !self.model.reduce_motion).then_some(self.opened)
    }

    pub fn mark_phase(&self) -> Phase {
        self.mark_hold.map_or(self.model.phase, |(p, _)| p)
    }

    /// Whether a shortcut's target is on screen and enabled.
    pub fn enabled(&self, id: &str) -> bool {
        let m = &self.model;
        match id {
            "toggle" => m.toggle.enabled,
            "pick" => m.pick.enabled,
            _ => m.header.iter().chain(&m.actions).any(|b| b.id == id && b.enabled),
        }
    }
}

const FAMILIES: (&str, &str) = ("System Font, Segoe UI Variable Text, Segoe UI, Inter", "ui-monospace");

static FIRST: std::sync::OnceLock<Model> = std::sync::OnceLock::new();

const HEADLESS: &[&str] = &["--snap", "--tree", "--script", "--list-scenes", "--strip", "--video", "--html", "--trace"];

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let headless = args.iter().any(|a| HEADLESS.contains(&a.as_str()));
    let demo = args.iter().position(|a| a == "--window");
    let first = demo.and_then(|i| args.get(i + 1)).and_then(|n| samples::scene(n)).unwrap_or_else(samples::on_mac);
    let _ = FIRST.set(first);

    let spec = AppSpec::<Panel> {
        scenes: samples::SCENES,
        families: FAMILIES,
        min_size: Some((view::WIDTH, 300.0)),
        ..AppSpec::new("Nimbus", (view::WIDTH, 447.0), || Panel::new(FIRST.get().cloned().unwrap_or_default()), view::window)
    };
    let mut app = rune::App::new(spec);
    if headless || demo.is_some() {
        app.run();
        return;
    }

    // Host mode: no window, no Dock icon; everything is in the overlay.
    app = app.windowless().accessory().keep_running();
    let size = (view::WIDTH + 2.0 * view::MARGIN, 520.0 + 2.0 * view::MARGIN);
    let overlay = app.overlay(
        OverlaySpec {
            name: "Nimbus",
            size,
            edge: rune::ScreenEdge::Top,
            margin: 0.0,
            align: rune::Align::End,
            inset: 0.0,
            interactive: true,
            view: view::overlay,
        }
        .options(OverlayOptions {
            keys: KeyPolicy::OnDemand,
            input: OverlayInput::Regions,
            prewarm: true,
            ..Default::default()
        })
        .on_focus(host::on_focus)
        .poll(host::poll)
        .on_key(host::on_key),
        Panel::new(Model::default()),
    );
    host::start(overlay);
    app.run();
}
