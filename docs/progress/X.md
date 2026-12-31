# Progress of X, modes, booth and paper

What each task of this group left behind, and what the next person must know. X1, X4 and X5 are not here.

## X2 several pictures in one

**The strip.** `lib/core/modes.dart` has `ShootMode` and the mode that is on, `lib/camera/modes.dart` the list, `lib/camera/mode_strip.dart` the strip. A new mode is one entry. A mode with `page` opens a page of its own, only by a tap. `runProvider` says what a mode is doing, and the shutter draws a ring from it.

**What the modes do.** `modes/growing.dart` has those that take one original after the other: double, half, four, clone. `modes/sweeping.dart` has those that watch the feed: wiggle, wide, slit. `modes/over.dart` draws on the picture, `modes/panels.dart` has the controls. `lib/core/many.dart` keeps the originals and writes `layers`.

**The engine** is in `rust/engine/src/join`, the words of `layers` in `docs/engine.md`. `rust/bridge/src/watch.rs` follows the feed while something is pulled, so that no frame goes through Dart.

**Seen in the app,** with the camera made of scenes: every mode, live and as a photo in the roll, double also on an old photo, four and nine in one, wide to the side. Wide upwards was seen as a page and proven by a test of the engine, because the made camera moves only to the side.

**Left open.** Wiggle as film and live photo: give `writeFilmProvider` a function that takes files and their times, and the entry in share comes by itself. Depth movement (multi-6) needs depth and is not begun. With two lenses at once a wiggle would need no move: `Capture` has no way yet to take from two lenses with one press, so it is always the small move.

## X3 booth, pages and paper

**The document.** `lib/booth/page_doc.dart` wraps `page.json`. `made` in it is for the app alone: the kind, the layout, gaps, the template. `arrange.dart` lays photos into layouts, strips and sheets, `layouts.dart` has the 120 in a short notation, `templates.dart` the 12 for stories, `marks.dart` the pencil.

**The screen and the engine** draw the same document twice: `page_canvas.dart` in Flutter for the fingers, `rust/bridge/src/api/page.rs` for the finished page. `window.dart` is the same geometry as `window()` there, and `canvas_test.dart` compares the two.

**A page in the roll** is a shot. `Pages.keep` copies the photos into its folder. The darkroom shows a quick one first and a sharp one later.

**The booth.** `booth_run.dart` is the run without a widget, `booth_page.dart` what is seen, `stand.dart` the lock and the screen that stays on. The app opens in the booth while the lock is on.

**Paper.** `printing.dart` computes sheets in millimetres, `rust` writes the PDF, `PaperDoor.swift` and `PaperDoor.kt` hand it to the system. Computers open the PDF.

**Before and after, and the look going on** are in `show.dart`, offered by share in the roll.

**Look at them.** `tool/pages.sh PHOTOS OUT` draws all layouts, templates, strips and sheets.

**Tests.** `test/booth`, `test/camera/modes_test.dart`, `rust/engine/tests/join.rs` and `pages.rs`, `rust/core/tests/layers.rs`.

**Numbers** on the shared machine with software drawing: a story of 1440 by 2560 with four photos 3 s, the quick one before it 0.5 s. A PDF for paper of 10 by 15 has 289.13 by 430.87 points, that is 102 by 152 mm.

**Left open.** Films on story pages, printing windows on computers, and everything in `docs/device-tests.md` under these names: no Swift and no Kotlin of this group has run.
