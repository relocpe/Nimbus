//! The pipe between the app and the panel: one JSON object per line.
//!
//! App → panel (stdin): `state` (everything the main page shows, already worded by the app),
//! `glyphs` (system symbols as PNG, macOS), `show` (where), `hide`, `quit`.
//! Panel → app (stdout): `ready`, `action` (a press, with an id the app maps to its own code),
//! `shown`, `hidden`.
//!
//! The app owns every string and every decision; the panel only draws and reports presses.
//! macos/App/PanelBridge.swift and windows/src/Nimbus.Core/PanelBridge.cs write the same shapes;
//! tests/fixtures holds samples all three test against.

use serde::{Deserialize, Serialize};

pub const VERSION: u32 = 1;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Phase {
    #[default]
    Off,
    Checking,
    On,
    Problem,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Platform {
    #[default]
    Mac,
    Win,
}

/// The service row's glyph: dot, spinner, warning triangle or empty ring.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Shape {
    Ok,
    #[default]
    Checking,
    Bad,
    Off,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Toggle {
    pub on: bool,
    pub enabled: bool,
    /// Line under «Обход»: uptime, «Запускается…», or empty.
    pub caption: String,
    /// Shortcut shown next to the switch (macOS «⌘↩»); empty hides it.
    pub hint: String,
    pub help: String,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Service {
    pub name: String,
    pub shape: Shape,
    pub value: String,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct StrategyItem {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Strategy {
    pub name: String,
    pub selected: String,
    pub items: Vec<StrategyItem>,
    pub enabled: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Pick {
    pub title: String,
    /// Red: something failed and picking a strategy is the likely fix.
    pub accent: bool,
    pub enabled: bool,
    pub hint: String,
    pub help: String,
}

/// A button the app wants: header icons and the action grid. `glyph` names a symbol
/// (`more`, `settings`, `test`, `lists`, `diagnostics`, `update`).
#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Button {
    pub id: String,
    pub title: String,
    pub glyph: String,
    pub help: String,
    pub enabled: bool,
    /// Spinner instead of the glyph.
    pub busy: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Notice {
    pub text: String,
    pub error: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Deserialize, Serialize)]
#[serde(default)]
pub struct Model {
    pub platform: Platform,
    /// None follows the system.
    pub dark: Option<bool>,
    pub reduce_motion: bool,
    pub phase: Phase,
    pub title: String,
    pub subtitle: String,
    /// Header status («проверено 16 с назад»); empty hides it.
    pub since: String,
    pub header: Vec<Button>,
    pub toggle: Toggle,
    pub services: Vec<Service>,
    pub strategy: Strategy,
    pub pick: Pick,
    pub actions: Vec<Button>,
    pub notice: Notice,
}

/// Which side of the window the panel hugs: the top under a menu bar, the bottom over a taskbar.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Align {
    #[default]
    Top,
    Bottom,
}

#[derive(Clone, Debug, PartialEq, Deserialize)]
#[serde(tag = "type", rename_all = "lowercase")]
pub enum Command {
    State(Box<Model>),
    /// PNGs keyed by glyph name, drawn as template images (alpha only) at `scale` pixels a point.
    Glyphs { scale: f32, items: std::collections::BTreeMap<String, String> },
    /// The window's frame in points from the top-left of the main display. The panel is
    /// `PANEL_WIDTH` wide inside it, `MARGIN` in from every side, against the `align` edge.
    Show { x: f32, y: f32, width: f32, height: f32, #[serde(default)] align: Align },
    Hide,
    Quit,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(tag = "type", rename_all = "lowercase")]
pub enum Event {
    Ready { version: u32 },
    /// `id` is a button id, `toggle`, `pick`, `strategy` (with `value`), `close`.
    Action { id: String, #[serde(skip_serializing_if = "Option::is_none")] value: Option<String> },
    Shown,
    /// `reason`: `blur` when focus moved away, `command` after a `hide`, `escape`.
    Hidden { reason: String },
}

impl Event {
    pub fn action(id: impl Into<String>) -> Event {
        Event::Action { id: id.into(), value: None }
    }
}

pub fn parse(line: &str) -> Result<Command, serde_json::Error> {
    serde_json::from_str(line.trim())
}

pub fn encode(event: &Event) -> String {
    serde_json::to_string(event).expect("events always encode")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(name: &str) -> String {
        std::fs::read_to_string(format!("{}/tests/fixtures/{name}", env!("CARGO_MANIFEST_DIR"))).unwrap()
    }

    #[test]
    fn reads_the_state_the_apps_write() {
        for name in ["state-mac-on.json", "state-win-problem.json", "state-off.json"] {
            let Command::State(m) = parse(&fixture(name)).unwrap() else { panic!("{name}: not a state") };
            assert!(!m.title.is_empty(), "{name}");
            assert_eq!(m.services.len(), 2, "{name}");
        }
        let Command::State(m) = parse(&fixture("state-win-problem.json")).unwrap() else { unreachable!() };
        assert_eq!((m.platform, m.phase, m.pick.accent), (Platform::Win, Phase::Problem, true));
        assert_eq!(m.services[1].shape, Shape::Bad);
        assert_eq!(m.strategy.items.len(), 3);
    }

    #[test]
    fn missing_fields_fall_back_to_defaults() {
        let Command::State(m) = parse(r#"{"type":"state","title":"Обход работает"}"#).unwrap() else { panic!() };
        assert_eq!(m.phase, Phase::Off);
        assert!(m.services.is_empty() && m.dark.is_none());
    }

    #[test]
    fn show_and_hide() {
        assert_eq!(
            parse(r#"{"type":"show","x":10,"y":30,"width":336,"height":556,"align":"bottom"}"#).unwrap(),
            Command::Show { x: 10.0, y: 30.0, width: 336.0, height: 556.0, align: Align::Bottom }
        );
        assert_eq!(parse(r#"{"type":"show","x":1,"y":2,"width":3,"height":4}"#).unwrap(),
            Command::Show { x: 1.0, y: 2.0, width: 3.0, height: 4.0, align: Align::Top });
        assert_eq!(parse(" {\"type\":\"hide\"}\n").unwrap(), Command::Hide);
        assert!(parse(r#"{"type":"nope"}"#).is_err());
    }

    #[test]
    fn events_are_one_line() {
        assert_eq!(encode(&Event::Ready { version: VERSION }), r#"{"type":"ready","version":1}"#);
        assert_eq!(encode(&Event::action("toggle")), r#"{"type":"action","id":"toggle"}"#);
        assert_eq!(
            encode(&Event::Action { id: "strategy".into(), value: Some("general-alt3".into()) }),
            r#"{"type":"action","id":"strategy","value":"general-alt3"}"#
        );
        assert_eq!(encode(&Event::Hidden { reason: "blur".into() }), r#"{"type":"hidden","reason":"blur"}"#);
    }
}
