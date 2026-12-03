//! The main page. Layout and sizes follow the «Сигнал» spec; colours, type and radii come from
//! `theme`, so a new look is mostly a new `theme.rs` plus the bits here that place things.
//! Every word on screen comes from the app's `state`; presses go back as `action`s.

use rune::{Cx, El, Tx, col, el, row, text};

use crate::glyphs::{glyph, spinner};
use crate::host::emit;
use crate::mark;
use crate::motion::{self as nm, Anchor};
use crate::protocol::{Align, Button, Event, Model, Platform, Shape};
use crate::theme::{Flavor, Pal, pal, ty};
use crate::Panel;

pub const WIDTH: f32 = 300.0;
/// Room around the panel for its shadow when it sits in an overlay.
pub const MARGIN: f32 = 18.0;

fn flavor(m: &Model) -> Flavor {
    match m.platform {
        Platform::Mac => Flavor::Mac,
        Platform::Win => Flavor::Win,
    }
}

fn press(id: &str) -> impl Fn(&mut Panel) + 'static {
    let id = id.to_string();
    move |_: &mut Panel| emit(&Event::action(id.clone()))
}

fn icon_button(p: Pal, f: Flavor, b: &Button) -> El {
    let mut e = el().key(format!("h-{}", b.id))
        .size(24.0, 24.0)
        .center()
        .radius(f.control_radius())
        .role("button")
        .label(if b.title.is_empty() { &b.help } else { &b.title })
        .help(&b.help)
        .child(glyph(&b.glyph, 16.0, p.t2));
    if b.enabled {
        e = e.hover(p.card_hover).focusable(true).on_press(press(&b.id));
    } else {
        e = e.opacity(0.4);
    }
    e
}

fn header(m: &Model, p: Pal) -> El {
    let f = flavor(m);
    let mut h = row().key("header").h(24.0).items_center()
        .child(text("NIMBUS").key("brand").font(ty::OVERLINE).color(p.t2))
        .child(el().key("spacer").grow(1.0));
    if !m.since.is_empty() {
        h = h.child(text(&m.since).key("since").font(ty::CAPTION).color(p.t3).max_w(150.0).truncate().mr(8.0));
    }
    for (i, b) in m.header.iter().enumerate() {
        if i > 0 {
            h = h.child(el().w(4.0));
        }
        h = h.child(icon_button(p, f, b));
    }
    h
}

fn notice(m: &Model, p: Pal) -> Option<El> {
    if m.notice.text.is_empty() {
        return None;
    }
    let color = if m.notice.error { p.warn } else { p.t2 };
    Some(text(&m.notice.text).key("notice").font(ty::CAPTION).color(color).wrap().max_lines(2).mt(8.0).role("status"))
}

fn hero(s: &Panel, p: Pal) -> El {
    let m = &s.model;
    row().key("hero").mt(12.0).gap(12.0).items_center()
        .child(mark::view(s.mark_phase(), p.t1, p.accent, s.sweep_play()))
        .child(
            col().key("hero-text").w(220.0)
                .child(text(&m.title).key("title").font(ty::DISPLAY).color(p.t1).truncate().help_when_truncated(&m.title))
                .child(text(&m.subtitle).key("subtitle").font(ty::BODY).color(p.t2).wrap().max_lines(2)),
        )
}

fn switch(m: &Model, p: Pal) -> El {
    let f = flavor(m);
    let on = m.toggle.on;
    let (w, h, k) = if f == Flavor::Mac { (38.0, 22.0, 18.0) } else { (40.0, 20.0, if on { 14.0 } else { 12.0 }) };
    let inset = (h - k) / 2.0;
    let mut knob = el().key("knob").size(k, k).radius(k / 2.0)
        .absolute(if on { w - k - inset } else { inset }, inset)
        // the knob travels on a bouncy spring, colours change critically damped (motion-spec §5)
        .frame_motion(nm::spring::BOUNCY)
        .motion(nm::spring::COLOR);
    let mut track = el().key("switch").size(w, h).radius(h / 2.0).motion(nm::spring::COLOR);
    if on {
        track = track.fill(p.accent);
        knob = knob.fill(rune::Color::WHITE);
        if f == Flavor::Mac {
            knob = knob.shadow(1.0, 2.0, rune::Color::BLACK.alpha(0.25));
        }
    } else if f == Flavor::Mac {
        track = track.fill(p.card).border(1.0, p.control);
        knob = knob.fill(rune::Color::WHITE).border(1.0, p.control);
    } else {
        track = track.border(1.0, p.control);
        knob = knob.fill(p.control);
    }
    if !m.toggle.enabled {
        track = track.opacity(0.5);
    }
    track.child(knob)
}

fn card(p: Pal, f: Flavor, key: &str) -> El {
    let c = col().key(key).w_full().fill(p.card).radius(f.card_radius());
    if f == Flavor::Win { c.border(1.0, p.border) } else { c }
}

fn toggle_card(m: &Model, p: Pal) -> El {
    let t = &m.toggle;
    let mut label = col().key("toggle-text").grow(1.0).min_w(0.0)
        .child(text("Обход").key("toggle-title").font(ty::TITLE).color(p.t1));
    if !t.caption.is_empty() {
        label = label.child(text(&t.caption).key("toggle-caption").font(ty::CAPTION).color(p.t2).truncate());
    }
    let mut r = row().key("toggle-row").h(56.0).px(14.0).items_center().child(label);
    if !t.hint.is_empty() {
        r = r.child(text(&t.hint).key("toggle-hint").font(ty::KEY_HINT).color(p.t3).mr(8.0));
    }
    r = r.child(switch(m, p));
    let mut c = card(p, flavor(m), "toggle").mt(16.0).role("switch").label("Обход").checked(t.on).help(&t.help).child(r);
    if t.enabled {
        c = c.focusable(true).on_press(press("toggle"));
    }
    c
}

fn service_row(m: &Model, p: Pal, i: usize) -> El {
    let s = &m.services[i];
    let shape = match s.shape {
        Shape::Ok => el().size(8.0, 8.0).radius(4.0).fill(p.t1),
        Shape::Checking => spinner(10.0, p.t2, m.reduce_motion),
        Shape::Bad => rune::icon(&crate::icons::WARN, 11.0).color(p.warn),
        Shape::Off => el().size(9.0, 9.0).radius(4.5).border(1.5, p.t3),
    };
    let value = match s.shape {
        Shape::Ok => text(&s.value).font(ty::BODY_STRONG).color(p.t1),
        Shape::Checking => text(&s.value).font(ty::BODY).color(p.t2),
        Shape::Bad => text(&s.value).font(ty::LABEL).color(p.warn),
        Shape::Off => text(&s.value).font(ty::BODY).color(p.t3),
    };
    row().key(format!("svc{i}")).h(40.0).px(14.0).items_center()
        .label(format!("{}: {}", s.name, s.value))
        // keyed by shape: a new shape pops in (service_icon), the old one leaves
        .child(el().key("shape").size(16.0, 16.0).center().a11y_hidden()
            .child(shape.key(format!("{:?}", s.shape)).transition(nm::service_icon())))
        .child(text(&s.name).key("name").font(ty::BODY).color(p.t1).ml(10.0).truncate())
        .child(el().grow(1.0))
        .child(value.key("value"))
}

fn services(m: &Model, p: Pal) -> El {
    let mut c = card(p, flavor(m), "services").mt(8.0);
    for i in 0..m.services.len() {
        if i > 0 {
            c = c.child(el().key(format!("divider{i}")).h(1.0).ml(40.0).fill(p.divider).a11y_hidden());
        }
        c = c.child(service_row(m, p, i));
    }
    c
}

fn pick_button(m: &Model, p: Pal) -> El {
    let k = &m.pick;
    let f = flavor(m);
    let (bg, fg) = if k.accent { (p.accent_fill, p.on_accent) } else { (p.bg, p.t1) };
    let mut b = row().key("pick").h(28.0).px(12.0).min_w(88.0).items_center().justify_center()
        .radius(f.control_radius()).fill(bg)
        .role("button").label(&k.title).help(&k.help)
        .child(text(&k.title).font(ty::BODY_STRONG).color(fg));
    if !k.accent {
        b = b.border(1.0, p.border).hover(p.card_hover);
    }
    if !k.hint.is_empty() {
        b = b.child(text(&k.hint).font(ty::KEY_HINT).color(fg.alpha(0.7)).ml(6.0));
    }
    if k.enabled { b.focusable(true).on_press(press("pick")) } else { b.opacity(0.5) }
}

fn open_strategies(s: &mut Panel, tx: &mut Tx) {
    let st = &s.model.strategy;
    if !st.enabled || st.items.is_empty() {
        emit(&Event::action("strategy"));
        return;
    }
    let menu = rune::PopupMenu::picker(st.items.iter().map(|i| (i.id.clone(), i.name.clone())), &st.selected);
    s.menu_open = true;
    tx.popup_menu(menu, "strategy", |s: &mut Panel, picked, tx| {
        s.menu_open = false;
        if let Some(id) = picked {
            emit(&Event::Action { id: "strategy".into(), value: Some(id.to_string()) });
        }
        crate::host::refocus(s, tx);
    });
}

fn strategy(m: &Model, p: Pal) -> El {
    let f = flavor(m);
    let name = &m.strategy.name;
    let mut c = card(p, f, "strategy")
        .mt(8.0)
        .h(74.0)
        .px(14.0)
        .py(12.0)
        .role("button")
        .label(format!("Стратегия: {name}"))
        .child(
            row().key("strategy-top").h(28.0).items_center()
                .child(text("Стратегия").font(ty::CAPTION).color(p.t2))
                .child(glyph("chevron", 12.0, p.t2).ml(4.0))
                .child(el().grow(1.0))
                .child(pick_button(m, p)),
        )
        .child(
            text(name).key("strategy-name").font(ty::TITLE).color(p.t1)
                .mt(2.0).h(20.0).max_w(240.0).truncate_middle().help_when_truncated(name),
        );
    if m.strategy.enabled {
        c = c.focusable(true).hover(p.card_hover).on_press_tx(open_strategies);
    }
    c
}

fn action(m: &Model, p: Pal, b: &Button) -> El {
    let f = flavor(m);
    let lead = if b.busy { spinner(16.0, p.t1, m.reduce_motion) } else { glyph(&b.glyph, 16.0, p.t1) };
    let mut e = row().key(format!("a-{}", b.id)).size(130.0, 36.0).px(10.0).items_center().justify_center()
        .radius(f.control_radius()).fill(p.card)
        .role("button").label(&b.title).help(&b.help)
        .child(lead)
        .child(text(&b.title).font(ty::LABEL).color(p.t1).ml(8.0).truncate());
    if f == Flavor::Win {
        e = e.border(1.0, p.border);
    }
    if b.enabled {
        e.hover(p.card_hover).focusable(true).on_press(press(&b.id))
    } else if b.busy {
        e
    } else {
        e.opacity(0.45)
    }
}

fn actions(m: &Model, p: Pal) -> El {
    let mut grid = col().key("actions").mt(12.0).gap(8.0);
    for (i, pair) in m.actions.chunks(2).enumerate() {
        let mut r = row().key(format!("a{i}")).gap(8.0);
        for b in pair {
            r = r.child(action(m, p, b));
        }
        grid = grid.child(r);
    }
    grid
}

/// The panel itself, 300 wide, as tall as its content.
pub fn panel(s: &Panel, dark: bool) -> El {
    let m = &s.model;
    let p = pal(dark);
    let anchor = if s.align == Align::Bottom { Anchor::Bottom } else { Anchor::Top };
    // the groups come in one after another when the panel opens (motion-spec §3.2)
    let group = |i: usize, e: El| e.transition(nm::child_transition(anchor)).enter_delay(nm::child_delay(anchor, i, m.reduce_motion));
    let mut c = col().key("panel").w(WIDTH).padding(16.0).fill(p.bg).child(group(0, header(m, p)));
    if let Some(n) = notice(m, p) {
        c = c.child(n);
    }
    c.child(group(1, hero(s, p)))
        .child(group(2, toggle_card(m, p)))
        .child(group(3, services(m, p)))
        .child(group(4, strategy(m, p)))
        .child(group(5, actions(m, p)))
}

/// In the overlay: the panel against the top or bottom of a transparent window, with a shadow
/// and corners. Only the panel takes clicks; the margin passes them through.
pub fn overlay(s: &Panel, cx: &mut Cx<Panel>) -> El {
    let dark = s.model.dark.unwrap_or_else(|| cx.system_dark());
    let f = flavor(&s.model);
    let p = pal(dark);
    let radius = f.panel_radius();
    let root = col().key("root").w_full().h_full().padding(MARGIN).items_center();
    let root = if s.align == Align::Bottom { root.justify_end() } else { root.justify_start() };
    if !s.visible {
        // closing: the card leaves on its exit transition, then host::poll hides the window
        return root;
    }
    let anchor = if s.align == Align::Bottom { Anchor::Bottom } else { Anchor::Top };
    // keyed per open: a reopen during the close keeps the key and reverses the exit
    let mut card = panel(s, dark).key(format!("panel-{}", s.opened)).radius(radius).hit()
        .shadow(8.0, 24.0, rune::Color::BLACK.alpha(if dark { 0.45 } else { 0.18 }))
        .transition(nm::panel_transition(anchor))
        .transition_motion(nm::spring::OPEN, nm::tween::CLOSE);
    if f == Flavor::Win {
        card = card.border(1.0, p.border);
    }
    root.child(card)
}

/// In a plain window (`--snap`, `--window`): the panel edge to edge, as the spec draws it.
pub fn window(s: &Panel, cx: &mut Cx<Panel>) -> El {
    let dark = s.model.dark.unwrap_or_else(|| cx.system_dark());
    let p = pal(dark);
    col().key("window").w_full().h_full().fill(p.bg).child(panel(s, dark))
}
