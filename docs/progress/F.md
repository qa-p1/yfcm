# Progress of F, the ground

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## F1 the project

- Flutter project for five systems, bundle `io.github.qap1.yfcm`. `packages/yf_kit` is the copy of yfdm with the brand `YfBrand.yfcm` added and stamped, nothing else changed: its 37 tests pass.
- Versions, checked on 30 December 2026: Flutter 3.50.4, Dart 3.14.4, Rust 1.100, flutter_riverpod 3.5.0, go_router 18.2.1, wgpu 31.0.1, flutter_rust_bridge 2.13.0.
- `tool/icons.py` draws every icon from `assets/icon/icon.svg`. `tool/check_imports.dart` proves who may import whom, and that nothing prints, talks to the network, brings a colour of its own or speaks of money.
- `.github/workflows/test.yml` runs every check on Linux.
- The kit imports `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`. So does the app.

## F2 the core

- `rust/core`: cameras, recipes with a version, colour tables, `.cube` in and out, stealing. 17 tests.
- `reference/golden.py` writes the numbers of the Python reference to `rust/core/tests/golden`. All 88 cameras are within 0.002 of them on 54 colours, stolen looks within 0.004.
- A recipe keeps the numbers of its camera, so an old shot does not change when a camera does. What a newer yfcm wrote is kept.
- Not here yet: grain, glow and dark edges of a stolen look. They are measured with the engine at hand, in N4.
