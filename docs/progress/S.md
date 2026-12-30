# Progress of S, the look

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## S4 dates, frames, lenses, flashes and light leaks

- **Recipe.** `rust/core/src/parts` has the five parts, and `docs/engine.md` every word of them. The recipe is version 2. Old ones open and look the same.
- **Engine.** `extras.rs` turns the parts into numbers and says which passes are needed. `extras.wgsl` has eleven more passes. `Look::of` makes only those ready that a recipe asks for. `draw/` is a small rasteriser of our own with paths, letters, digits of seven segments, 36 stickers and all frames.
- **Photo and live.** `Engine::develop_framed` makes a photo with its paper in bands. The live picture gets the date and what lies inside the gate as textures, drawn again only when they change.
- **Bridge.** `frame_shape` and `frame_paper` give the paper for a widget, `sticker` a picture of one, `set_home` the folder that files in a recipe are named from.
- **App.** `lib/core/look/` has the editors as widgets that know a value and `onChanged` and nothing of the camera: `GlassEditor`, `TextureEditor`, `FlashEditor`, `StampEditor`, `FrameEditor`. `PaperView` shows a frame around any widget, `PlaceLayer` lets a finger move what `targetProvider` names. The editing page can use them as they are.
- **What the next shot gets** is in `extrasSetting`. A part that is not in there comes from the camera (`Usual.of`), `Extra.without` turns it off. `recipeFor` puts it all together.
- **Frames page.** `FramesPage` stands behind `framesPageProvider` in `lib/core/slots.dart`. The shelf does not show it yet: give it the scroll controller of the sheet and a `Material` with the theme.
- **Tests.** `rust/core/tests/extras.rs`, `rust/engine/tests/extras.rs` (each effect changes what it should and nothing else, no seams, small and large alike, same seed same picture), `test/look` (state, editors, a finger, and every part down to the pixels).
- **To look at it:** `cargo run --release --example extras -p yfcm-engine -- glass|texture|stamp|frame|sticker out.ppm`.
- **Numbers.** On the software card of the build machine, a debug build: 3000 by 2250 with one texture 0.35 to 0.5 s, a framed photo of 2800 px 0.5 to 0.75 s. No phone has drawn it yet, so the 16 ms of a live frame are not proven.
- **Left open:** depth for the flash and for ovals, cutting a person out of a photo, more pictures in pairs and sheets, and letters beyond Latin.
