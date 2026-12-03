# Rune panel (experiment)

The «Сигнал» main panel rebuilt on [Rune](https://github.com/anomalyco/rune) to see how it
compares with the native SwiftUI and WPF panels. Mock state only: nothing talks to zapret.
Nothing here is part of the app builds.

```sh
cargo run                    # window with the panel
cargo run -- --tray          # icon in the menu bar / tray, click opens the panel
cargo run -- --list-scenes
cargo run -- --snap on.png --scene on-dark --scale 2 --settle
cargo run -- --snap sweep.png --scene on-dark --scale 2 --at 0.4   # mid-sweep
NIMBUS_FLAVOR=win cargo run  # Windows radii, borders and no ⌘ hints
```

Rune is pinned to one `dev` rev in `Cargo.toml`; the `[patch.crates-io]` block has to stay at
the same rev (Cargo doesn't take patches from a dependency). It needs Rust 1.99.1
(`rust-toolchain.toml`). On Linux it also needs `libxkbcommon-dev` and `libwayland-dev`.

What's here:

- `src/main.rs` the panel: header, hero, toggle card, services, strategy, 2×2 actions
- `src/mark.rs` dotted N (12×14, pitch 3, dot 2) with the red sweep on open, done as
  renderer-side keyframes per dot, so the view doesn't rerun while it plays
- `src/tray.rs` `--tray`, uses the menu bar frames from `macos/Resources`
- `src/theme.rs` colours and type scale from the spec tokens
