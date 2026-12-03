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
mod protocol;
mod samples;
mod theme;
mod view;

use rune::{AppSpec, KeyPolicy, OverlayHandle, OverlayInput, OverlayOptions, OverlaySpec};

use protocol::{Align, Model};

pub struct Panel {
    pub model: Box<Model>,
    pub align: Align,
    /// Bumped on every show; replays the mark's sweep.
    pub opened: u32,
    pub visible: bool,
    pub had_focus: bool,
    pub menu_open: bool,
    pub handle: Option<OverlayHandle<Panel>>,
}

impl Panel {
    fn new(model: Model) -> Panel {
        Panel { model: Box::new(model), align: Align::Top, opened: 0, visible: false, had_focus: false, menu_open: false, handle: None }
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
        .on_key(host::on_key),
        Panel::new(Model::default()),
    );
    host::start(overlay);
    app.run();
}
