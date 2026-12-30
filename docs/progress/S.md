# Progress of S, the shelf

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## S1 and S2 the bodies

**Where things are,** all in `lib/body/`:

- `pen.dart` is light and matter: 13 materials (`Stuff`), bevels, shadows, holes, seams, words. The lamp is always at the upper left. What would be smaller than a pixel is left out, so one drawing serves 32 px and 1000 px.
- `kit.dart` has the parts: shells with a visible top, lenses made of rings (`Ring`), glass, a front glass like half a ball, flashes, finders, knobs, levers, cords, tape, lamps, worn paint.
- `back/controls.dart` has the parts that work: shutter, bar, key, dial, thumb wheel, slide, toggle, lever, rocker, round pad, the window with the number of pictures, and the frames around the picture.
- `front/` and `back/` hold one function for each camera, named like its id. `fronts.dart` and `backs.dart` are the maps. A camera without an entry is drawn by the shape in its line: `shapes.dart`.
- `layout.dart` says what the painter reports. `painter.dart` paints. `picture.dart` keeps finished pictures. `colours.dart` has the colours.

**Units.** A front has a room of 120 by 90, a back 100 by 178, the same for all cameras (`BodySide.size`). A back is drawn for a phone held upright.

**For the body view (S5).** `BodyBack(camera, state: ..., child: livePicture)` puts the live picture exactly into the window and draws only what moves again. `BodyPainter.layoutOf(BodySketch.of(camera, BodySide.back))` gives a `BodyLayout`: `picture`, `round` (the radius of its corners), `controls`, and `at(place)` for the part under a finger. `BodyPainter.place(side, size)` turns page into body units.

- Each `BodyControl` has a `use` (shutter, flash, light, lens, roll, turn, cameras, controls), a `kind` (button, dial, toggle, lever, rocker), a `rect` and `round`. No use comes twice on a back. Every back has shutter, light, roll, turn and controls, and a flash switch when the camera has a flash. The others are there on many, not on all, so ask `layout.of(use)`.
- `BodyState({BodyUse.shutter: 1, BodyUse.light: -0.4}, '12')` moves them. Buttons and levers go from 0 to 1, dials and rockers from -1 to 1, a flash toggle has three places at 0, 0.5 and 1. The last word is what the small window for the number shows; without it a number of the drawing stands there, which is fine on a page about the camera and wrong while shooting.
- The words on a dial (times, stops, metres) belong to the camera, but every dial with the use `light` means brighter and darker.
- No hit area is smaller than 14 units, 44 px on a phone 320 px wide. A test proves it, and that none overlaps another or the picture.
- The picture window has the shape of the camera's pictures. When the person has chosen another shape, fit the live picture inside.

**For own cameras (N4).** Any of the names in `bodyShapes` with any `Stuff` and two colours works. Give them an id that is not in the file. They take the drawing of one camera of that shape without what is written on it.

**The cache.** `BodyPicture(camera, size: ...)` draws a body once for a size and a pixel ratio and then copies it. `BodyCache.shared` keeps 48 MB, last used stay longest. Six at a time are on their way, what has scrolled away is skipped. Above 320 px a body is painted at once and becomes a picture when that is ready.

**Tests.** `test/body`: all 88 backs (shape and size of the window, uses, hit areas), all 41 shapes with all 13 materials, the cache (a second show draws nothing, room, skipping), and the back with its live picture.

**Look at them.** `tool/bodies.sh OUT` writes `fronts`, `backs`, `button` and the same on white. `tool/bodies.sh OUT ruby,neon 640 2` writes some of them large. All 88 were looked at from both sides, three times.

**Numbers,** debug build and software drawing on a shared machine of 4 cores, so only an upper bound: preparing a front for a card 1.2 ms at 96 px and 4.3 ms at 288 px, drawing it 2 ms and 16 ms. The shelf with 14 cards in a window of 1280 by 800 filled in under 3 s there, with the live picture running. Frames while scrolling were not measured, see `docs/device-tests.md`.

**Seen in the app:** the camera button with its body at 320, 390 and 1280 px width, and the shelf with bodies at 390 and 1280.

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
