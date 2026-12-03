//! Panel icons, 16 pt, stroked in the text colour.

use rune::Icon;


macro_rules! stroke_icon {
    ($name:ident, $id:literal, $body:literal) => {
        pub static $name: Icon = Icon {
            name: $id,
            view: 16.0,
            body: concat!(r#"<g stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" fill="none">"#, $body, "</g>"),
        };
    };
}


pub static MORE: Icon = Icon {
    name: "nimbus-more",
    view: 16.0,
    body: r#"<circle cx="3" cy="8" r="1.3" fill="currentColor"/><circle cx="8" cy="8" r="1.3" fill="currentColor"/><circle cx="13" cy="8" r="1.3" fill="currentColor"/>"#,
};

stroke_icon!(GEAR, "nimbus-gear", r#"<path d="M12.70 6.31 L14.46 6.64 L14.46 9.36 L12.70 9.69 L12.52 10.13 L13.53 11.61 L11.61 13.53 L10.13 12.52 L9.69 12.70 L9.36 14.46 L6.64 14.46 L6.31 12.70 L5.87 12.52 L4.39 13.53 L2.47 11.61 L3.48 10.13 L3.30 9.69 L1.54 9.36 L1.54 6.64 L3.30 6.31 L3.48 5.87 L2.47 4.39 L4.39 2.47 L5.87 3.48 L6.31 3.30 L6.64 1.54 L9.36 1.54 L9.69 3.30 L10.13 3.48 L11.61 2.47 L13.53 4.39 L12.52 5.87Z"/><circle cx="8" cy="8" r="2.2"/>"#);
stroke_icon!(FLASK, "nimbus-flask", r#"<path d="M5.8 1.8h4.4M6.6 1.8v4.6L2.9 13a1 1 0 0 0 .9 1.4h8.4a1 1 0 0 0 .9-1.4L9.4 6.4V1.8M4.6 10h6.8"/>"#);
stroke_icon!(LIST, "nimbus-list", r#"<path d="M6 4h8M6 8h8M6 12h8"/><circle cx="2.6" cy="4" r=".5"/><circle cx="2.6" cy="8" r=".5"/><circle cx="2.6" cy="12" r=".5"/>"#);
stroke_icon!(PULSE, "nimbus-pulse", r#"<path d="M1.2 8h3l1.6-4.5 3.2 9 1.7-4.5h4.1"/>"#);
stroke_icon!(REFRESH, "nimbus-refresh", r#"<path d="M13.4 6.4A5.6 5.6 0 0 0 3.1 5M2.6 9.6A5.6 5.6 0 0 0 12.9 11M3 1.9V5h3.1M13 14.1V11H9.9"/>"#);
stroke_icon!(UPDOWN, "nimbus-updown", r#"<path d="M5 6l3-3 3 3M5 10l3 3 3-3"/>"#);
stroke_icon!(DOWN, "nimbus-down", r#"<path d="M4 6l4 4 4-4"/>"#);
stroke_icon!(SPINNER, "nimbus-spinner", r#"<path d="M8 2.5A5.5 5.5 0 1 1 2.5 8"/>"#);

pub static WARN: Icon = Icon::svg(
    "nimbus-warn",
    r#"<svg viewBox="0 0 12 12"><path d="M6 1L11.5 10.5H0.5Z" fill="currentColor"/></svg>"#,
);
