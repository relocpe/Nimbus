//! Nimbus «Сигнал» main panel on Rune. Mock state only, no zapret behind it.
//!
//! cargo run                      window with the panel
//! cargo run -- --tray            tray / menu bar icon, click opens the panel next to it
//! cargo run -- --snap on.png --scene on-dark --scale 2

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod icons;
mod mark;
mod theme;
mod tray;

use rune::{AppSpec, Cx, El, Icon, col, el, icon, row, text};

use mark::Mark;
use theme::{Flavor, Pal, pal, ty};

pub const WIDTH: f32 = 300.0;
pub const HEIGHT: f32 = 447.0;
pub const HEIGHT_OFF: f32 = 465.0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Svc {
    Ok(u32),
    Checking,
    NoAnswer,
    Idle,
}

pub struct State {
    pub mark: Mark,
    /// None follows the system.
    dark: Option<bool>,
    flavor: Flavor,
    strategy: usize,
    /// Bumped when the panel opens, replays the mark sweep.
    pub opened: u32,
}

const STRATEGIES: &[&str] = &[
    "general (ALT3)",
    "general (FAKE TLS AUTO ALT3)",
    "мой профиль для дома, без QUIC (FAKE TLS AUTO ALT3)",
];

fn init() -> State {
    let flavor = match std::env::var("NIMBUS_FLAVOR").as_deref() {
        Ok("win") => Flavor::Win,
        Ok("mac") => Flavor::Mac,
        _ if cfg!(target_os = "windows") => Flavor::Win,
        _ => Flavor::Mac,
    };
    State { mark: Mark::On, dark: None, flavor, strategy: 0, opened: 0 }
}

impl State {
    fn services(&self) -> [(&'static str, Svc); 2] {
        match self.mark {
            Mark::On => [("Discord", Svc::Ok(42)), ("YouTube", Svc::Ok(118))],
            Mark::Problem => [("Discord", Svc::Ok(42)), ("YouTube", Svc::NoAnswer)],
            Mark::Checking => [("Discord", Svc::Checking), ("YouTube", Svc::Checking)],
            Mark::Off => [("Discord", Svc::Idle), ("YouTube", Svc::Idle)],
        }
    }
    fn hero(&self) -> (&'static str, &'static str) {
        match self.mark {
            Mark::On => ("Обход работает", "Discord и YouTube открываются"),
            Mark::Problem => ("YouTube не отвечает", "Discord работает"),
            Mark::Checking => ("Обход запускается", "Проверяем Discord и YouTube"),
            Mark::Off => ("Обход выключен", "Discord и YouTube могут не открываться"),
        }
    }
    fn since(&self) -> Option<&'static str> {
        match self.mark {
            Mark::On => Some("проверено 16 с назад"),
            Mark::Problem => Some("проверено 14 с назад"),
            Mark::Checking => Some("ждём первую проверку"),
            Mark::Off => None,
        }
    }
}

fn mac(s: &State) -> bool {
    s.flavor == Flavor::Mac
}

fn icon_button(p: Pal, f: Flavor, key: &str, glyph: &'static Icon, help: &'static str) -> El {
    el().key(key)
        .size(24.0, 24.0)
        .center()
        .radius(f.control_radius())
        .hover(p.card_hover)
        .focusable(true)
        .role("button")
        .label(help)
        .help(help)
        .on_press(|_: &mut State| {})
        .child(icon(glyph, 16.0).color(p.t2))
}

fn header(s: &State, p: Pal) -> El {
    let f = s.flavor;
    let mut h = row().key("header").h(24.0).items_center()
        .child(text("NIMBUS").key("brand").font(ty::OVERLINE).color(p.t2))
        .child(el().key("spacer").grow(1.0));
    if let Some(since) = s.since() {
        h = h.child(text(since).key("since").font(ty::CAPTION).color(p.t3).max_w(150.0).truncate().mr(8.0));
    }
    h.child(icon_button(p, f, "more", &icons::MORE, if mac(s) { "Ещё (⌘E)" } else { "Ещё (Ctrl+E)" }))
        .child(el().w(4.0))
        .child(icon_button(p, f, "settings", &icons::GEAR, if mac(s) { "Настройки (⌘,)" } else { "Настройки (Ctrl+,)" }))
}

fn hero(s: &State, p: Pal) -> El {
    let (title, sub) = s.hero();
    row().key("hero").mt(12.0).gap(12.0).items_center()
        .child(mark::view(s.mark, p.t1, p.accent, s.opened))
        .child(
            col().key("hero-text").w(220.0)
                .child(text(title).key("title").font(ty::DISPLAY).color(p.t1).truncate())
                .child(text(sub).key("subtitle").font(ty::BODY).color(p.t2).wrap().max_lines(2)),
        )
}

fn switch(s: &State, p: Pal) -> El {
    let on = s.mark != Mark::Off;
    let busy = s.mark == Mark::Checking;
    let (w, h, k) = if mac(s) { (38.0, 22.0, 18.0) } else { (40.0, 20.0, if on { 14.0 } else { 12.0 }) };
    let inset = (h - k) / 2.0;
    let mut knob = el().key("knob").size(k, k).radius(k / 2.0)
        .absolute(if on { w - k - inset } else { inset }, inset);
    let mut track = el().key("switch").size(w, h).radius(h / 2.0).motion(rune::tok::motion::SNAPPY);
    if on {
        track = track.fill(p.accent);
        knob = knob.fill(rune::Color::WHITE);
        if mac(s) {
            knob = knob.shadow(1.0, 2.0, rune::Color::BLACK.alpha(0.25));
        }
    } else if mac(s) {
        track = track.fill(p.card).border(1.0, p.control);
        knob = knob.fill(rune::Color::WHITE).border(1.0, p.control);
    } else {
        track = track.border(1.0, p.control);
        knob = knob.fill(p.control);
    }
    if busy {
        track = track.opacity(0.5);
    }
    track.child(knob)
}

fn card(p: Pal, f: Flavor, key: &str) -> El {
    let c = col().key(key).w_full().fill(p.card).radius(f.card_radius());
    if f == Flavor::Win { c.border(1.0, p.border) } else { c }
}

fn toggle_card(s: &State, p: Pal) -> El {
    let on = s.mark != Mark::Off;
    let caption = match s.mark {
        Mark::On | Mark::Problem => Some("Работает 2 ч 14 мин"),
        Mark::Checking => Some("Запускается…"),
        Mark::Off => None,
    };
    let mut label = col().key("toggle-text").grow(1.0).min_w(0.0)
        .child(text("Обход").key("toggle-title").font(ty::TITLE).color(p.t1));
    if let Some(c) = caption {
        label = label.child(text(c).key("toggle-caption").font(ty::CAPTION).color(p.t2).truncate());
    }
    let mut r = row().key("toggle-row").h(56.0).px(14.0).items_center().child(label);
    if mac(s) {
        r = r.child(text("⌘↩").key("toggle-hint").font(ty::KEY_HINT).color(p.t3).mr(8.0));
    }
    r = r.child(switch(s, p));
    card(p, s.flavor, "toggle")
        .mt(16.0)
        .role("switch")
        .label("Обход")
        .checked(on)
        .focusable(true)
        .on_press(|s: &mut State| s.mark = if s.mark == Mark::Off { Mark::On } else { Mark::Off })
        .child(r)
}

fn service_row(p: Pal, i: usize, name: &'static str, v: Svc) -> El {
    let shape = match v {
        Svc::Ok(_) => el().size(8.0, 8.0).radius(4.0).fill(p.t1),
        Svc::Checking => icon(&icons::SPINNER, 10.0).color(p.t2),
        Svc::NoAnswer => icon(&icons::WARN, 11.0).color(p.warn),
        Svc::Idle => el().size(9.0, 9.0).radius(4.5).border(1.5, p.t3),
    };
    let value = match v {
        Svc::Ok(ms) => text(format!("{ms} мс")).font(ty::BODY_STRONG).color(p.t1),
        Svc::Checking => text("проверка").font(ty::BODY).color(p.t2),
        Svc::NoAnswer => text("нет ответа").font(ty::LABEL).color(p.warn),
        Svc::Idle => text("не измеряется").font(ty::BODY).color(p.t3),
    };
    row().key(format!("svc{i}")).h(40.0).px(14.0).items_center()
        .child(el().key("shape").size(16.0, 16.0).center().child(shape))
        .child(text(name).key("name").font(ty::BODY).color(p.t1).ml(10.0))
        .child(el().grow(1.0))
        .child(value.key("value"))
}

fn services(s: &State, p: Pal) -> El {
    let [a, b] = s.services();
    card(p, s.flavor, "services")
        .mt(8.0)
        .child(service_row(p, 0, a.0, a.1))
        .child(el().key("divider").h(1.0).ml(40.0).fill(p.divider).a11y_hidden())
        .child(service_row(p, 1, b.0, b.1))
}

fn pick_button(s: &State, p: Pal) -> El {
    let fail = s.mark == Mark::Problem;
    let (bg, fg) = if fail { (p.accent_fill, p.on_accent) } else { (p.bg, p.t1) };
    let mut b = row().key("pick").h(28.0).px(12.0).min_w(88.0).items_center().justify_center()
        .radius(s.flavor.control_radius()).fill(bg)
        .role("button").focusable(true)
        .on_press(|s: &mut State| s.mark = Mark::Checking)
        .child(text("Подобрать").font(ty::BODY_STRONG).color(fg));
    if !fail {
        b = b.border(1.0, p.border).hover(p.card_hover);
    }
    if mac(s) {
        b = b.label("Подобрать стратегию").child(text("⌘F").font(ty::KEY_HINT).color(fg.alpha(0.7)).ml(6.0));
    } else {
        b = b.help("Подобрать стратегию (Ctrl+F)");
    }
    b
}

fn strategy(s: &State, p: Pal) -> El {
    let name = STRATEGIES[s.strategy % STRATEGIES.len()];
    let chevron = if mac(s) { &icons::UPDOWN } else { &icons::DOWN };
    card(p, s.flavor, "strategy")
        .mt(8.0)
        .h(74.0)
        .px(14.0)
        .py(12.0)
        .role("button")
        .label("Стратегия")
        .focusable(true)
        .on_press(|s: &mut State| s.strategy += 1)
        .child(
            row().key("strategy-top").h(28.0).items_center()
                .child(text("Стратегия").font(ty::CAPTION).color(p.t2))
                .child(icon(chevron, 12.0).color(p.t2).ml(4.0))
                .child(el().grow(1.0))
                .child(pick_button(s, p)),
        )
        .child(
            text(name).key("strategy-name").font(ty::TITLE).color(p.t1)
                .mt(2.0).h(20.0).max_w(240.0).truncate_middle().help_when_truncated(name),
        )
}

fn action(s: &State, p: Pal, key: &str, glyph: &'static Icon, label: &'static str) -> El {
    let mut b = row().key(key).size(130.0, 36.0).px(10.0).items_center().justify_center()
        .radius(s.flavor.control_radius()).fill(p.card).hover(p.card_hover)
        .role("button").label(label).focusable(true)
        .on_press(|_: &mut State| {})
        .child(icon(glyph, 16.0).color(p.t1))
        .child(text(label).font(ty::LABEL).color(p.t1).ml(8.0));
    if s.flavor == Flavor::Win {
        b = b.border(1.0, p.border);
    }
    b
}

fn actions(s: &State, p: Pal) -> El {
    col().key("actions").mt(12.0).gap(8.0)
        .child(row().key("a1").gap(8.0)
            .child(action(s, p, "test", &icons::FLASK, "Тест"))
            .child(action(s, p, "lists", &icons::LIST, "Списки")))
        .child(row().key("a2").gap(8.0)
            .child(action(s, p, "diag", &icons::PULSE, "Диагностика"))
            .child(action(s, p, "update", &icons::REFRESH, "Обновить")))
}

fn view(s: &State, cx: &mut Cx<State>) -> El {
    let dark = s.dark.unwrap_or_else(|| cx.system_dark());
    let p = pal(dark);
    col().key("panel").w_full().h_full().padding(16.0).fill(p.bg)
        .child(header(s, p))
        .child(hero(s, p))
        .child(toggle_card(s, p))
        .child(services(s, p))
        .child(strategy(s, p))
        .child(actions(s, p))
}

macro_rules! scenes {
    ($($name:literal => $mark:ident, $dark:expr, $flavor:ident, $strat:expr;)*) => {
        &[$(($name, |s: &mut State| {
            s.mark = Mark::$mark;
            s.dark = Some($dark);
            s.flavor = Flavor::$flavor;
            s.strategy = $strat;
        }),)*]
    };
}

const SCENES: &[(&str, fn(&mut State))] = scenes! {
    "off-light" => Off, false, Mac, 0;
    "off-dark" => Off, true, Mac, 0;
    "checking-light" => Checking, false, Mac, 0;
    "checking-dark" => Checking, true, Mac, 0;
    "on-light" => On, false, Mac, 0;
    "on-dark" => On, true, Mac, 0;
    "failure-light" => Problem, false, Mac, 0;
    "failure-dark" => Problem, true, Mac, 0;
    "long-name-dark" => On, true, Mac, 2;
    "win-on-light" => On, false, Win, 1;
    "win-failure-dark" => Problem, true, Win, 1;
};

fn main() {
    let spec = AppSpec::<State> {
        scenes: SCENES,
        // SF on macOS, Segoe UI Variable on Windows, bundled Inter where neither is installed.
        families: ("System Font, Segoe UI Variable Text, Segoe UI, Inter", "ui-monospace"),
        min_size: Some((WIDTH, HEIGHT)),
        ..AppSpec::new("Nimbus", (WIDTH, HEIGHT), init, view)
    };
    let mut app = rune::App::new(spec);
    if std::env::args().any(|a| a == "--tray") {
        app = tray::attach(app);
    }
    app.run();
}
