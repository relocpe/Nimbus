//! Sample states for `--snap` and `--window`, worded as the apps word them.

use crate::Panel;
use crate::protocol::{Command, Model, Phase, Platform, Shape, parse};

fn fixture(json: &str) -> Model {
    match parse(json) {
        Ok(Command::State(m)) => *m,
        _ => unreachable!("fixtures are states"),
    }
}

fn base(platform: Platform) -> Model {
    let mut m = fixture(include_str!("../tests/fixtures/state-mac-on.json"));
    if platform == Platform::Win {
        let w = fixture(include_str!("../tests/fixtures/state-win-problem.json"));
        m.platform = Platform::Win;
        m.header = w.header;
        m.actions = w.actions;
        m.toggle.hint.clear();
        m.toggle.help = w.toggle.help;
        m.pick.hint.clear();
        m.pick.help = w.pick.help;
    }
    m
}

pub fn sample(platform: Platform, phase: Phase) -> Model {
    let mut m = base(platform);
    m.phase = phase;
    let svc = |m: &mut Model, i: usize, shape: Shape, value: &str| {
        m.services[i].shape = shape;
        m.services[i].value = value.into();
    };
    match phase {
        Phase::On => {}
        Phase::Problem => {
            m.title = "YouTube не отвечает".into();
            m.subtitle = "С 10:41 · Discord работает".into();
            m.since = "проверено 14 с назад".into();
            m.pick.accent = true;
            svc(&mut m, 1, Shape::Bad, "нет ответа");
        }
        Phase::Checking => {
            m.title = "Обход запускается".into();
            m.subtitle = "Проверяем Discord и YouTube".into();
            m.since = "ждём первую проверку".into();
            m.toggle.caption = "Запускается…".into();
            m.toggle.enabled = false;
            m.pick.enabled = false;
            svc(&mut m, 0, Shape::Checking, "проверка");
            svc(&mut m, 1, Shape::Checking, "проверка");
        }
        Phase::Off => {
            m.title = "Обход выключен".into();
            m.subtitle = "Discord и YouTube могут не открываться".into();
            m.since.clear();
            m.toggle.on = false;
            m.toggle.caption.clear();
            m.toggle.help = m.toggle.help.replace("Выключить", "Включить");
            svc(&mut m, 0, Shape::Off, "не измеряется");
            svc(&mut m, 1, Shape::Off, "не измеряется");
        }
    }
    m
}

pub fn on_mac() -> Model {
    sample(Platform::Mac, Phase::On)
}

macro_rules! scenes {
    ($($name:literal => $os:ident $phase:ident $dark:literal $(, $tweak:expr)?;)*) => {
        pub const SCENES: &[(&str, fn(&mut Panel))] = &[$(($name, |s: &mut Panel| {
            let mut m = sample(Platform::$os, Phase::$phase);
            m.dark = Some($dark);
            $( ($tweak)(&mut m); )?
            *s.model = m;
        }),)*];

        pub fn scene(name: &str) -> Option<Model> {
            let mut p = Panel::new(Model::default());
            SCENES.iter().find(|(n, _)| *n == name).map(|(_, f)| { f(&mut p); *p.model })
        }
    };
}

fn long_name(m: &mut Model) {
    m.strategy.name = "мой профиль для дома, без QUIC (FAKE TLS AUTO ALT3)".into();
}

fn updating(m: &mut Model) {
    if let Some(b) = m.actions.iter_mut().find(|b| b.id == "update") {
        b.busy = true;
        b.enabled = false;
    }
    m.notice.text = "Обновляем списки…".into();
}

scenes! {
    "mac-off-light" => Mac Off false;
    "mac-off-dark" => Mac Off true;
    "mac-checking-light" => Mac Checking false;
    "mac-checking-dark" => Mac Checking true;
    "mac-on-light" => Mac On false;
    "mac-on-dark" => Mac On true;
    "mac-problem-light" => Mac Problem false;
    "mac-problem-dark" => Mac Problem true;
    "mac-long-dark" => Mac On true, long_name;
    "mac-updating-light" => Mac On false, updating;
    "win-off-light" => Win Off false;
    "win-off-dark" => Win Off true;
    "win-checking-light" => Win Checking false;
    "win-checking-dark" => Win Checking true;
    "win-on-light" => Win On false;
    "win-on-dark" => Win On true;
    "win-problem-light" => Win Problem false;
    "win-problem-dark" => Win Problem true;
    "win-updating-dark" => Win On true, updating;
}

#[cfg(test)]
mod tests {
    #[test]
    fn every_scene_has_the_main_page() {
        for (name, _) in super::SCENES {
            let m = super::scene(name).unwrap();
            assert_eq!(m.services.len(), 2, "{name}");
            assert_eq!(m.actions.len(), 4, "{name}");
            assert!(!m.title.is_empty(), "{name}");
        }
    }
}
