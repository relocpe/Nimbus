//! Button glyphs. The Mac app sends SF Symbols as template PNGs (`glyphs`); on Windows the
//! panel draws Segoe Fluent Icons (Segoe MDL2 Assets on Windows 10) by codepoint, like the
//! native panel. Anything else falls back to the bundled SVGs in `icons`.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap};

use base64::Engine;
use rune::{Color, El, Family, Pixels, SurfaceFit, TextStyle, el, icon, text};

use crate::icons;

thread_local! {
    static SENT: RefCell<HashMap<String, Pixels>> = RefCell::new(HashMap::new());
}

/// Decoded RGBA, ready to hand to the UI thread.
pub struct Decoded(Vec<(String, u32, u32, Vec<u8>)>);

/// Decodes on the reader thread; bad entries are skipped and reported on stderr.
pub fn decode(items: &BTreeMap<String, String>) -> Decoded {
    let mut out = Vec::new();
    for (name, b64) in items {
        match base64::engine::general_purpose::STANDARD.decode(b64.as_bytes()).map_err(|e| e.to_string()).and_then(|b| png_rgba(&b)) {
            Ok((w, h, rgba)) => out.push((name.clone(), w, h, rgba)),
            Err(e) => eprintln!("nimbus-panel: glyph {name}: {e}"),
        }
    }
    Decoded(out)
}

/// Installs decoded glyphs; call on the UI thread.
pub fn install(d: Decoded) {
    SENT.with(|m| {
        let mut m = m.borrow_mut();
        for (name, w, h, rgba) in d.0 {
            m.insert(name, Pixels::from_rgba(w, h, rgba));
        }
    });
}

pub fn png_rgba(bytes: &[u8]) -> Result<(u32, u32, Vec<u8>), String> {
    let mut dec = png::Decoder::new(std::io::Cursor::new(bytes));
    dec.set_transformations(png::Transformations::normalize_to_color8() | png::Transformations::ALPHA);
    let mut reader = dec.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).map_err(|e| e.to_string())?;
    buf.truncate(info.buffer_size());
    let rgba = match info.color_type {
        png::ColorType::Rgba => buf,
        png::ColorType::GrayscaleAlpha => buf.chunks_exact(2).flat_map(|p| [p[0], p[0], p[0], p[1]]).collect(),
        other => return Err(format!("unexpected colour type {other:?}")),
    };
    Ok((info.width, info.height, rgba))
}

/// Segoe Fluent codepoints the native Windows panel uses.
fn segoe(name: &str) -> Option<char> {
    Some(match name {
        "test" => '\u{EC4A}',
        "lists" => '\u{E8FD}',
        "diagnostics" => '\u{E9D9}',
        "update" => '\u{E72C}',
        "more" => '\u{E712}',
        "settings" => '\u{E713}',
        "chevron" => '\u{E70D}',
        _ => return None,
    })
}

fn svg(name: &str) -> &'static rune::Icon {
    match name {
        "test" => &icons::FLASK,
        "lists" => &icons::LIST,
        "diagnostics" => &icons::PULSE,
        "update" => &icons::REFRESH,
        "more" => &icons::MORE,
        "settings" => &icons::GEAR,
        "chevron" if cfg!(windows) => &icons::DOWN,
        "chevron" => &icons::UPDOWN,
        _ => &icons::MORE,
    }
}

const SEGOE: TextStyle = TextStyle::new(16.0, 400.0).lh(16.0).family(Family::Named("Segoe Fluent Icons, Segoe MDL2 Assets"));

/// A `size`-point glyph in `color`.
pub fn glyph(name: &str, size: f32, color: Color) -> El {
    if let Some(px) = SENT.with(|m| m.borrow().get(name).cloned()) {
        return el().size(size, size).pixels_fit(&px, SurfaceFit::Fit).pixels_tint(color).a11y_hidden();
    }
    if cfg!(windows) && let Some(c) = segoe(name) {
        let style = TextStyle { size, line_height: size, ..SEGOE };
        return el().size(size, size).center().a11y_hidden().child(text(c.to_string()).font(style).color(color));
    }
    icon(svg(name), size).color(color)
}

/// The spinner: an open ring turning once every 0.9 s about its centre.
pub fn spinner(size: f32, color: Color, reduce_motion: bool) -> El {
    use rune::{Beat, Easing, Sequence};
    static TURN: [Beat; 2] = [
        Beat::new(0.0).rotate(0.0),
        Beat::new(0.9).rotate(std::f32::consts::TAU).easing(Easing::LINEAR),
    ];
    let ring = el().size(size, size).center().child(icon(&icons::SPINNER, size).color(color));
    if reduce_motion { ring } else { ring.sequence(Sequence::new(&TURN).repeating().fps(30.0)) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_template_png() {
        // 2×1 grey+alpha PNG, the shape AppKit writes for a template image.
        let mut bytes = Vec::new();
        {
            let mut enc = png::Encoder::new(&mut bytes, 2, 1);
            enc.set_color(png::ColorType::GrayscaleAlpha);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(&[0, 255, 0, 0]).unwrap();
        }
        let (w, h, rgba) = png_rgba(&bytes).unwrap();
        assert_eq!((w, h), (2, 1));
        assert_eq!(rgba, vec![0, 0, 0, 255, 0, 0, 0, 0]);
        let b64 = base64::engine::general_purpose::STANDARD.encode(&bytes);
        let d = decode(&BTreeMap::from([("more".to_string(), b64), ("bad".to_string(), "@@".to_string())]));
        assert_eq!(d.0.len(), 1);
    }
}
