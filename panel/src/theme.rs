//! «Сигнал» tokens (nimbus-design/signal-spec/tokens.json).

use rune::{Color, TextStyle};

#[derive(Clone, Copy)]
pub struct Pal {
    pub bg: Color,
    pub card: Color,
    pub card_hover: Color,
    pub border: Color,
    pub divider: Color,
    pub t1: Color,
    pub t2: Color,
    pub t3: Color,
    pub control: Color,
    pub accent: Color,
    pub accent_fill: Color,
    pub on_accent: Color,
    pub warn: Color,
}

fn c(s: &str) -> Color {
    rune::color::hex(s).expect("token colour")
}

pub fn pal(dark: bool) -> Pal {
    if dark {
        Pal {
            bg: c("#121212"), card: c("#1E1E1E"), card_hover: c("#262626"), border: c("#2C2C2C"),
            divider: c("#2A2A2A"), t1: c("#F2F2F2"), t2: c("#ADADAD"), t3: c("#8F8F8F"),
            control: c("#767676"), accent: c("#FF3B2F"), accent_fill: c("#C42B1C"),
            on_accent: c("#FFFFFF"), warn: c("#FFB340"),
        }
    } else {
        Pal {
            bg: c("#F5F5F3"), card: c("#EBEBE9"), card_hover: c("#E3E3E1"), border: c("#DEDEDB"),
            divider: c("#E0E0DD"), t1: c("#0D0D0D"), t2: c("#52524F"), t3: c("#696965"),
            control: c("#7A7A76"), accent: c("#D3101E"), accent_fill: c("#D3101E"),
            on_accent: c("#FFFFFF"), warn: c("#8A5300"),
        }
    }
}

/// Mac look (radii 14/12/8, ⌘ hints) or Windows look (8/8/4, 1 px card border, no hints).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Flavor {
    Mac,
    Win,
}

impl Flavor {
    pub fn panel_radius(self) -> f32 { if self == Flavor::Mac { 14.0 } else { 8.0 } }
    pub fn card_radius(self) -> f32 { if self == Flavor::Mac { 12.0 } else { 8.0 } }
    pub fn control_radius(self) -> f32 { if self == Flavor::Mac { 8.0 } else { 4.0 } }
}

pub mod ty {
    use super::TextStyle;
    const TNUM: &str = "'tnum' 1";
    pub const DISPLAY: TextStyle = TextStyle::new(20.0, 600.0).lh(26.0);
    pub const TITLE: TextStyle = TextStyle::new(15.0, 600.0).lh(20.0);
    pub const BODY: TextStyle = TextStyle::new(13.0, 400.0).lh(18.0).features(TNUM);
    pub const BODY_STRONG: TextStyle = TextStyle::new(13.0, 600.0).lh(18.0).features(TNUM);
    pub const LABEL: TextStyle = TextStyle::new(13.0, 500.0).lh(18.0);
    pub const CAPTION: TextStyle = TextStyle::new(12.0, 400.0).lh(16.0).features(TNUM);
    pub const OVERLINE: TextStyle = TextStyle::new(11.0, 600.0).lh(14.0).tracking(0.66);
    pub const KEY_HINT: TextStyle = TextStyle::new(12.0, 500.0).lh(16.0);
}
