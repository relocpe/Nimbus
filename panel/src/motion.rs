// From nimbus-design/rune-concepts/motion (motion-spec.md). Kept as delivered so it can be swapped whole.
//! Nimbus · моушн-токены панели в терминах Rune.
//!
//! Rune `5d631b188c705979addd092a011b1316ae423cf5` (та же ревизия, что в
//! `experiments/rune-panel/Cargo.toml` ветки `exp/rune-panel`).
//! Все пружины задаются как в Rune: `Spring::new(duration, bounce)`, масса 1,
//! ω = 2π/duration, ζ = 1 − bounce (`rune-motion/src/spring.rs:5-34`).
//! SwiftUI `.spring(response:dampingFraction:)` из прошлой спеки переводится как
//! `Spring::new(response, 1 − dampingFraction)` (`Spring::from_response`, spring.rs:36-39).
//!
//! Файл не зависит ни от чего, кроме публичного API `rune` (всё ниже реэкспортируется
//! из корня `rune`, `crates/rune/src/lib.rs:480-520`). Проверка компиляции: см. motion-spec.md §11.

#![allow(dead_code)]

use rune::{Beat, Curve, Easing, Edge, Effect, Sequence, Spring, SpringPair, Stagger, StaggerFrom, Transition, Vec2};

// ───────────────────────────── 1. Пружины ─────────────────────────────

/// Пружины Nimbus. Имена из прошлой спеки (SwiftUI/WPF), параметры те же.
///
/// Внимание: `rune::tok::motion::SNAPPY` — это `SNAP` = `Spring::new(0.25, 0.0)`
/// (`rune-motion/src/tokens.rs:39`), а `rune::Spring::SNAPPY` — `Spring::new(0.5, 0.15)`
/// (spring.rs:148). Ни то ни другое не наш SNAPPY. В коде панели используем только `nm::spring::*`.
pub mod spring {
    use super::Spring;

    /// Отклик на нажатие: ручка-цвет, hover-сдвиги, смена текста. SwiftUI (0.22, ζ 0.72).
    /// Перелёт ≈ 3,8 %.
    pub const SNAPPY: Spring = Spring::new(0.22, 0.28);
    /// «Живое» прибытие: ход ручки тумблера, pop знака N и значков статуса. SwiftUI (0.30, ζ 0.60).
    /// Перелёт ≈ 9,5 %. Только для маленьких объектов (≤ 24 pt хода), не для панелей.
    pub const BOUNCY: Spring = Spring::new(0.30, 0.40);
    /// Страницы, высота карточек, перестройка вёрстки. SwiftUI (0.34, ζ 0.84). Перелёт ≈ 0,8 %.
    pub const SMOOTH: Spring = Spring::new(0.34, 0.16);
    /// Открытие поповера (новая). ζ 0.75, перелёт ≈ 2,8 %: заметный «выскок» без желе.
    pub const OPEN: Spring = Spring::new(0.30, 0.25);
    /// Цвета (OKLab-интерполяция в Rune): только критическое демпфирование, чтобы
    /// красный не «перелетал» в другой оттенок.
    pub const COLOR: Spring = Spring::new(0.24, 0.0);
    /// Короткий выход внутри пары (на 25–35 % короче входа, как правило Kit в spring.rs:176-177).
    pub const EXIT: Spring = Spring::new(0.20, 0.0);
    /// Выход текста при смене статуса.
    pub const TEXT_EXIT: Spring = Spring::new(0.16, 0.0);
    /// Выход страницы при навигации.
    pub const PAGE_EXIT: Spring = Spring::new(0.26, 0.0);
}

/// Пары вход/выход для `Transition::springs`.
pub mod pair {
    use super::{SpringPair, spring};
    pub const OPEN: SpringPair = SpringPair::new(spring::OPEN, spring::EXIT);
    pub const TEXT: SpringPair = SpringPair::new(spring::SNAPPY, spring::TEXT_EXIT);
    pub const POP: SpringPair = SpringPair::new(spring::BOUNCY, spring::EXIT);
    pub const PAGE: SpringPair = SpringPair::new(spring::SMOOTH, spring::PAGE_EXIT);
    pub const FADE: SpringPair = SpringPair::new(spring::COLOR, spring::TEXT_EXIT);
}

// ───────────────────────────── 2. Длительности и кривые ─────────────────────────────

/// Длительности прошлой спеки, секунды.
pub mod dur {
    pub const INSTANT: f32 = 0.08;
    pub const FAST: f32 = 0.12;
    pub const BASE: f32 = 0.20;
    pub const SLOW: f32 = 0.32;
}

/// Кривые. `EASE_OUT` — токен «Сигнала» (0.22, 1, 0.36, 1); `EASE_IN` = Rune `Easing::EXIT`
/// (0.4, 0, 1, 1, easing.rs:34).
pub mod ease {
    use super::Easing;
    pub const EASE_OUT: Easing = Easing::cubic(0.22, 1.0, 0.36, 1.0);
    pub const EASE_IN: Easing = Easing::EXIT;
    pub const IN_OUT: Easing = Easing::EASE_IN_OUT;
    /// Синусоидальный in-out: та же форма, что у `acos`-отображения в `mark.rs:99`.
    pub const SINE_IN_OUT: Easing = Easing::cubic(0.37, 0.0, 0.63, 1.0);
}

/// Готовые tween-кривые (`Curve::Tween`, при прерывании складываются аддитивно, curve.rs:11).
pub mod tween {
    use super::{Curve, dur, ease};
    /// Нажатие вниз (`press_motion` down).
    pub const PRESS_DOWN: Curve = Curve::tween(dur::INSTANT, ease::EASE_OUT);
    /// Закрытие поповера.
    pub const CLOSE: Curve = Curve::tween(dur::FAST, ease::EASE_IN);
    /// Кросс-фейд прозрачности (busy-тумблер, иконки).
    pub const FADE: Curve = Curve::tween(dur::BASE, ease::IN_OUT);
}

// ───────────────────────────── 3. Открытие/закрытие поповера ─────────────────────────────

pub mod open {
    /// Масштаб панели в начале (Kit-правила Rune держат scale в [0.9, 1.1], transition.rs:163-171).
    pub const PANEL_SCALE: f32 = 0.96;
    /// Сдвиг панели к значку в начале, pt.
    pub const PANEL_LIFT: f32 = 6.0;
    /// Сдвиг дочерних групп, pt.
    pub const CHILD_LIFT: f32 = 4.0;
    /// Задержка первой группы после показа окна, с.
    pub const CHILD_DELAY0: f32 = 0.04;
    /// Шаг каскада, с. 6 групп → последняя стартует на 0,165 с.
    pub const CHILD_GAP: f32 = 0.025;
    /// Порядок групп сверху вниз (ключи из `experiments/rune-panel/src/main.rs:284-290`).
    pub const GROUPS: [&str; 6] = ["header", "hero", "toggle", "services", "strategy", "actions"];
    /// Закрытие: масштаб в конце.
    pub const CLOSE_SCALE: f32 = 0.98;
    /// Через сколько после начала закрытия звать `AppHandle::hide`, с (CLOSE + 1 кадр 60 Гц).
    pub const HIDE_AFTER: f32 = 0.12 + 1.0 / 60.0;
}

/// Где панель относительно значка: сверху (строка меню macOS, панель задач сверху)
/// или снизу (панель задач Windows внизу).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Anchor {
    Top,
    Bottom,
}

/// Вход/выход корня панели. Вход: scale 0.96 от края со значком + сдвиг 6 pt + прозрачность,
/// на `spring::OPEN`. Выход на кривой `tween::CLOSE` задаётся через `El::transition_motion`.
pub fn panel_transition(anchor: Anchor) -> Transition {
    let (a, lift) = match anchor {
        Anchor::Top => (Vec2::new(0.5, 0.0), -open::PANEL_LIFT),
        Anchor::Bottom => (Vec2::new(0.5, 1.0), open::PANEL_LIFT),
    };
    let enter = Transition::scale_anchor(open::PANEL_SCALE, a).combined(Transition::offset(0.0, lift));
    let exit = Transition::scale_anchor(open::CLOSE_SCALE, a);
    Transition::asymmetric(enter, exit).springs(pair::OPEN)
}

/// Вход дочерней группы (сдвиг 4 pt по направлению от значка + прозрачность).
pub fn child_transition(anchor: Anchor) -> Transition {
    let dy = if anchor == Anchor::Top { -open::CHILD_LIFT } else { open::CHILD_LIFT };
    Transition::offset(0.0, dy).combined(Transition::opacity()).springs(pair::TEXT)
}

/// Каскад: `enter_delay(child_delay(i))` для групп `open::GROUPS`.
pub fn child_stagger(anchor: Anchor) -> Stagger {
    let s = Stagger::new(open::CHILD_GAP).start(open::CHILD_DELAY0);
    if anchor == Anchor::Top { s } else { s.from(StaggerFrom::Last) }
}

pub fn child_delay(anchor: Anchor, index: usize, reduced: bool) -> f32 {
    // Под Reduce Motion `enter_delay` сохраняется (el/enter_delay.rs:25-26), поэтому каскад
    // выключаем сами: все группы проявляются вместе.
    if reduced { 0.0 } else { child_stagger(anchor).delay(index, open::GROUPS.len()) }
}

// ───────────────────────────── 4. Перелив знака N ─────────────────────────────

pub mod sweep {
    /// Задержка после показа окна, с: панель и герой уже почти на месте.
    pub const DELAY: f64 = 0.14;
    /// Один проход сегмента по диагонали, с (в прототипе 0.9, `mark.rs:17`).
    pub const DURATION: f64 = 0.72;
    /// Длина сегмента в долях диагонали (как `mark.rs:15`).
    pub const SEG_LEN: f64 = 0.23;
    /// Фронт/хвост одной точки: появление и угасание, с (как `FADE` в `mark.rs:121`).
    pub const DOT_FADE: f64 = 0.05;
    /// Не чаще одного раза за столько секунд.
    pub const MIN_INTERVAL: f64 = 30.0;
}

/// Ход сегмента: `p(t) = (1 − cos πt) / 2`, то же, что `acos`-обращение в `mark.rs:99`.
pub fn sweep_progress(t: f64) -> f64 {
    let t = t.clamp(0.0, 1.0);
    (1.0 - (core::f64::consts::PI * t).cos()) / 2.0
}

/// Причина открыть панель.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MarkState {
    Off,
    Checking,
    On,
    Problem,
}

/// Играть ли перелив при этом открытии. `last` — время прошлого запуска (с, монотонные часы).
/// Не играем: под Reduce Motion, в Off, чаще `MIN_INTERVAL`, при Low Power/экономии заряда.
pub fn should_sweep(now: f64, last: Option<f64>, state: MarkState, reduced: bool, low_power: bool) -> bool {
    if reduced || low_power || state == MarkState::Off {
        return false;
    }
    last.is_none_or(|t| now - t >= sweep::MIN_INTERVAL)
}

/// Кадры одной точки сегмента: проявление 50 мс, удержание `hold`, угасание 50 мс.
/// Sequence хочет `&'static [Beat]`, поэтому массивы для каждой длины кешируются (как `flash` в mark.rs:125).
pub const fn dot_flash(hold: f64) -> [Beat; 4] {
    [
        Beat::new(0.0).opacity(0.0),
        Beat::new(sweep::DOT_FADE).opacity(1.0).easing(Easing::EASE_OUT),
        Beat::new(sweep::DOT_FADE + hold).opacity(1.0),
        Beat::new(2.0 * sweep::DOT_FADE + hold).opacity(0.0).easing(Easing::EASE_IN),
    ]
}

/// Pop знака при прибытии в «Работает» (scale, один раз). Переход назад использует
/// `Easing::OVERSHOOT` Rune (0.34, 1.45, 0.64, 1), небольшой провал ниже 1.0 и возврат.
pub static ARRIVAL_POP: [Beat; 3] = [
    Beat::new(0.0).scale(1.0),
    Beat::new(0.08).scale(1.05).easing(Easing::EASE_OUT),
    Beat::new(0.40).scale(1.0).easing(Easing::OVERSHOOT),
];

pub fn arrival_pop() -> Sequence {
    Sequence::new(&ARRIVAL_POP)
}

// ───────────────────────────── 5. Смена состояний ─────────────────────────────

pub mod state {
    /// Задержка входа нового текста после начала выхода старого, с.
    pub const TEXT_IN_DELAY: f32 = 0.04;
    /// Сдвиг текста при смене статуса, pt.
    pub const TEXT_SHIFT: f32 = 4.0;
    /// Шаг «заполнения» полосы N по столбцам при Checking → On, с (8 столбцов → 84 мс).
    pub const FILL_GAP: f32 = 0.012;
    /// Шаг «выпадения» точек из середины при → Problem, с.
    pub const BREAK_GAP: f32 = 0.015;
    /// Масштаб точки при появлении/исчезновении (нужен `allow_small_scale`).
    pub const DOT_SCALE: f32 = 0.5;
    /// Значок статуса сервиса (точка/треугольник) при появлении.
    pub const ICON_SCALE: f32 = 0.6;
    /// Спиннеры сервисов: период оборота, частота, предел.
    pub const SPINNER_PERIOD: f64 = 0.9;
    pub const SPINNER_FPS: f32 = 30.0;
    pub const SPINNER_LIMIT: f64 = 20.0;
}

/// Смена текста статуса (герой, подписи, значения): старый уходит вверх, новый приходит снизу.
pub fn status_text() -> Transition {
    let s = state::TEXT_SHIFT;
    Transition::asymmetric(
        Transition::offset(0.0, s).combined(Transition::opacity()),
        Transition::offset(0.0, -s).combined(Transition::opacity()),
    )
    .springs(pair::TEXT)
}

/// Точка знака N, появляющаяся или исчезающая при смене состояния.
pub fn mark_dot() -> Transition {
    Transition::scale(state::DOT_SCALE).allow_small_scale().springs(pair::FADE)
}

/// Значок сервиса (точка ok, треугольник «нет ответа»): pop на BOUNCY.
pub fn service_icon() -> Transition {
    Transition::scale(state::ICON_SCALE).allow_small_scale().springs(pair::POP)
}

/// Задержка точки полосы N по столбцу `col` (2…9 в сетке 12×14) для «заполнения» слева направо.
pub fn fill_delay(col: usize) -> f32 {
    Stagger::new(state::FILL_GAP).delay(col.saturating_sub(2), 8)
}

/// Задержка исчезающей точки при → Problem: от центра разрыва наружу.
pub fn break_delay(col: usize) -> f32 {
    Stagger::new(state::BREAK_GAP).from(StaggerFrom::Center).delay(col.saturating_sub(2), 8)
}

// ───────────────────────────── 6. Стратегия ─────────────────────────────

/// Ручное «следующая/предыдущая»: вертикальный counter-roll (`Transition::roll`, transition.rs:256-263).
pub fn strategy_name(forward: bool) -> Transition {
    Transition::roll(if forward { Edge::Bottom } else { Edge::Top }).springs(pair::TEXT)
}

/// Подсветка карточки после автоподбора: заливка card → card_hover → card, один раз.
pub mod strategy {
    pub const FLASH_IN: f32 = 0.12;
    pub const FLASH_HOLD: f32 = 0.30;
    /// Затем назад на `spring::COLOR`.
    pub const FLASH_TOTAL: f32 = 0.70;
}

// ───────────────────────────── 7. Навигация ─────────────────────────────

/// Направление навигации.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Nav {
    Push,
    Pop,
}

/// Сдвиг страниц, pt (не на всю ширину 300 pt: короткий ход читается быстрее).
pub const PAGE_SHIFT: f32 = 24.0;

/// Окна прозрачности страниц (`Effect::opacity_window`, transition.rs:78-81): уходящая
/// растворяется, пока её presence идёт 1 → 0.55, входящая скрыта до 0.35. Так две страницы
/// почти не читаются одна поверх другой (тот же приём, что `Transition::roll`, transition.rs:256-263).
pub const PAGE_IN_WINDOW: (f32, f32) = (0.35, 1.0);
pub const PAGE_OUT_WINDOW: (f32, f32) = (0.55, 1.0);

fn page_effect(x: f32, window: (f32, f32)) -> Effect {
    Effect { offset: Vec2::new(x, 0.0), opacity: 0.0, opacity_window: window, ..Effect::IDENTITY }
}

/// Переход страницы. `enter` — как она вошла (Push — справа, Pop — слева), `exit` — как уйдёт
/// (Push — влево, Pop — вправо). Rune берёт эффект удаления из перехода, который был у узла
/// в прошлом дереве (`scene/presence.rs:203-213`), поэтому `exit` нужно знать заранее
/// (см. motion-spec.md §5.2).
pub fn page(enter: Nav, exit: Nav) -> Transition {
    let ex = if enter == Nav::Push { PAGE_SHIFT } else { -PAGE_SHIFT };
    let rx = if exit == Nav::Push { -PAGE_SHIFT } else { PAGE_SHIFT };
    Transition {
        insertion: page_effect(ex, PAGE_IN_WINDOW),
        removal: page_effect(rx, PAGE_OUT_WINDOW),
        pop_layout: true,
        springs: pair::PAGE,
    }
}

/// Палитра ⌘K / Ctrl+K: всплывает сверху внутри панели.
pub fn palette() -> Transition {
    Transition::scale_anchor(0.98, Vec2::new(0.5, 0.0))
        .combined(Transition::offset(0.0, -4.0))
        .springs(pair::OPEN)
}

// ───────────────────────────── 8. Иконка в строке меню и трее ─────────────────────────────

/// «Челнок»: 12 кадров по 100 мс (10 fps), не дольше 20 с; при выходе в On волна
/// доигрывает цикл, если до конца ≤ 0,3 с. Порт `macos/App/StatusMark.swift:30-127`
/// (ветка exp/rune-panel) для `rune::Tray` (у трея нет своей анимации, только `set_icon`,
/// `crates/rune/src/tray.rs:234`).
pub mod tray {
    pub const FRAMES: usize = 12;
    pub const INTERVAL: f64 = 0.1;
    pub const FPS: f64 = 1.0 / INTERVAL;
    pub const LIMIT: f64 = 20.0;
    pub const FINISH_WINDOW: f64 = 0.3;
    pub const CYCLE: f64 = INTERVAL * FRAMES as f64;
}

/// Что показывать в трее.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrayFrame {
    Off,
    On,
    Fail,
    Wave(usize),
    WaveStill,
}

/// Почему волну нельзя играть (то же, что `MarkPauses` в StatusMark.swift:51-63).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct TrayPauses {
    pub screen_asleep: bool,
    pub system_asleep: bool,
    pub session_inactive: bool,
    pub screen_locked: bool,
    pub low_power: bool,
    pub reduce_motion: bool,
}

impl TrayPauses {
    pub fn still(self) -> bool {
        self.screen_asleep || self.system_asleep || self.session_inactive || self.screen_locked
            || self.low_power || self.reduce_motion
    }
}

/// Плеер иконки. Чистая логика: время приходит снаружи, таймер заводится на `next_tick`.
/// Без `next_tick` (None) таймера нет вообще: 0 пробуждений в простое.
#[derive(Clone, Copy, Debug, Default)]
pub struct TrayWave {
    state: Option<MarkState>,
    pauses: TrayPauses,
    started: Option<f64>,
    finish_at: Option<f64>,
}

fn wave_index(elapsed: f64) -> usize {
    ((elapsed.max(0.0) / tray::INTERVAL + 1e-4).floor() as usize) % tray::FRAMES
}

impl TrayWave {
    pub fn new(state: MarkState) -> Self {
        TrayWave { state: Some(state), ..Default::default() }
    }

    pub fn set(&mut self, next: MarkState, now: f64) {
        if self.state == Some(next) {
            return;
        }
        let was_running = matches!(self.frame(now), TrayFrame::Wave(_));
        let previous = self.state;
        self.state = Some(next);
        self.finish_at = None;
        match next {
            MarkState::Checking => self.started = Some(now),
            MarkState::On => {
                let finish = match (previous, was_running, self.started) {
                    (Some(MarkState::Checking), true, Some(s)) => Self::finish_delay(now - s),
                    _ => None,
                };
                match finish {
                    Some(d) => self.finish_at = Some(now + d),
                    None => self.started = None,
                }
            }
            MarkState::Off | MarkState::Problem => self.started = None,
        }
    }

    /// Явное действие пользователя (повторить проверку, подобрать) даёт новые 20 с.
    pub fn restart(&mut self, now: f64) {
        if self.state == Some(MarkState::Checking) {
            self.started = Some(now);
        }
    }

    pub fn set_pauses(&mut self, p: TrayPauses) {
        if p != self.pauses {
            self.pauses = p;
            if p.still() {
                self.finish_at = None;
            }
        }
    }

    fn finish_delay(elapsed: f64) -> Option<f64> {
        if !(0.0..tray::LIMIT).contains(&elapsed) {
            return None;
        }
        let cycles = (elapsed / tray::CYCLE + 1e-4).floor() + 1.0;
        let left = cycles * tray::CYCLE - elapsed;
        (left <= tray::FINISH_WINDOW + 1e-4).then_some(left)
    }

    pub fn frame(&self, now: f64) -> TrayFrame {
        if let (Some(f), Some(s)) = (self.finish_at, self.started)
            && now < f - 1e-4
            && !self.pauses.still()
        {
            return TrayFrame::Wave(wave_index(now - s));
        }
        match self.state {
            None | Some(MarkState::Off) => TrayFrame::Off,
            Some(MarkState::On) => TrayFrame::On,
            Some(MarkState::Problem) => TrayFrame::Fail,
            Some(MarkState::Checking) => {
                let elapsed = self.started.map_or(0.0, |s| now - s);
                if self.pauses.still() || elapsed >= tray::LIMIT {
                    TrayFrame::WaveStill
                } else {
                    TrayFrame::Wave(wave_index(elapsed))
                }
            }
        }
    }

    /// Секунды до следующей смены кадра, или None — иконка стоит, таймер не нужен.
    pub fn next_tick(&self, now: f64) -> Option<f64> {
        let TrayFrame::Wave(_) = self.frame(now) else { return None };
        let started = self.started?;
        let elapsed = (now - started).max(0.0);
        let mut wait = tray::INTERVAL - elapsed % tray::INTERVAL;
        if let Some(f) = self.finish_at
            && f - 1e-4 > now
        {
            wait = wait.min(f - now);
        }
        if self.state == Some(MarkState::Checking) {
            wait = wait.min((tray::LIMIT - elapsed).max(0.0));
        }
        Some(wait.max(0.001))
    }
}

// ───────────────────────────── 9. Бюджет ─────────────────────────────

pub mod budget {
    /// Кадров в секунду в простое (панель видна или скрыта, ничего не меняется).
    pub const IDLE_FPS: f32 = 0.0;
    /// Пик времени кадра на CPU (view+layout+paint+encode), мс: цель для p99.
    pub const FRAME_CPU_P99_MS_60: f32 = 8.0;
    pub const FRAME_CPU_P99_MS_120: f32 = 4.0;
    /// Пик на GPU, мс.
    pub const FRAME_GPU_P99_MS_60: f32 = 4.0;
    pub const FRAME_GPU_P99_MS_120: f32 = 2.0;
    /// Не больше стольких одновременно движущихся треков (props) в пике (открытие).
    pub const MAX_ACTIVE_TRACKS: usize = 64;
    /// Пробуждения UI-процесса в простое (без бэкенда), в секунду.
    pub const IDLE_WAKEUPS_PER_SEC: f32 = 0.0;
    /// Подпись «проверено N с назад» обновляется не чаще, с.
    pub const SINCE_TICK: f64 = 10.0;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tray_wave_matches_native_player() {
        let mut p = TrayWave::new(MarkState::Off);
        p.set(MarkState::Checking, 10.0);
        assert_eq!(p.frame(10.0), TrayFrame::Wave(0));
        assert_eq!(p.frame(10.11), TrayFrame::Wave(1));
        assert_eq!(p.frame(11.15), TrayFrame::Wave(11));
        assert_eq!(p.frame(29.99), TrayFrame::Wave(wave_index(19.99)));
        assert_eq!(p.frame(30.0), TrayFrame::WaveStill);
        assert_eq!(p.next_tick(30.0), None);
        p.restart(31.0);
        assert_eq!(p.frame(31.2), TrayFrame::Wave(2));
    }

    #[test]
    fn tray_wave_finishes_cycle_then_stops() {
        let mut p = TrayWave::new(MarkState::Off);
        p.set(MarkState::Checking, 0.0);
        p.set(MarkState::On, 1.0); // 0,2 с до конца цикла 1,2 с
        assert!(matches!(p.frame(1.05), TrayFrame::Wave(_)));
        assert_eq!(p.frame(1.2), TrayFrame::On);
        assert_eq!(p.next_tick(1.2), None);
        let mut q = TrayWave::new(MarkState::Off);
        q.set(MarkState::Checking, 0.0);
        q.set(MarkState::On, 0.5); // 0,7 с до конца — сразу On
        assert_eq!(q.frame(0.5), TrayFrame::On);
    }

    #[test]
    fn tray_wave_pauses() {
        let mut p = TrayWave::new(MarkState::Off);
        p.set_pauses(TrayPauses { reduce_motion: true, ..Default::default() });
        p.set(MarkState::Checking, 2.0);
        assert_eq!(p.frame(2.3), TrayFrame::WaveStill);
        assert_eq!(p.next_tick(2.3), None);
    }

    #[test]
    fn sweep_rule() {
        assert!(should_sweep(0.0, None, MarkState::On, false, false));
        assert!(!should_sweep(10.0, Some(0.0), MarkState::On, false, false));
        assert!(should_sweep(30.0, Some(0.0), MarkState::On, false, false));
        assert!(!should_sweep(100.0, None, MarkState::On, true, false));
        assert!(!should_sweep(100.0, None, MarkState::Off, false, false));
    }

    #[test]
    fn stagger_ends_in_time() {
        let last = child_delay(Anchor::Top, 5, false);
        assert!((last - 0.165).abs() < 1e-5);
        assert_eq!(child_delay(Anchor::Bottom, 5, false), open::CHILD_DELAY0);
        assert_eq!(child_delay(Anchor::Top, 5, true), 0.0);
        assert!((fill_delay(9) - 0.084).abs() < 1e-5);
    }

    #[test]
    fn transitions_build() {
        let _ = (panel_transition(Anchor::Top), panel_transition(Anchor::Bottom), child_transition(Anchor::Top));
        let _ = (status_text(), mark_dot(), service_icon(), strategy_name(true), palette());
        let _ = (page(Nav::Push, Nav::Pop), page(Nav::Pop, Nav::Push), arrival_pop(), dot_flash(0.1));
        assert!((sweep_progress(0.5) - 0.5).abs() < 1e-9);
    }
}
