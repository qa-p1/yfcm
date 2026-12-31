# Progress of N, the editor and looks from photos

What each task of this group left behind, and what the next person must know. Every word of the recipe is in `docs/engine.md`, every choice in `docs/findings.md`, the steps for a device in `docs/device-tests.md`.

## N1 the editor

**Engine.** `rust/core/src/parts/edit.rs` has the part `edit` of a recipe, `rust/engine/src/edit.rs` turns it into numbers and says which passes it needs, `edit.wgsl` draws them. `find.rs` finds a level, the sky and the cover for a spot. Nothing of it is made ready when a recipe has no edit.

**The easel.** `lib/core/easel.dart` over `api/easel.rs` keeps the light of one photo on the graphics card, so a slider only draws. The newest wish wins, older ones are left out. While a finger moves it draws small, afterwards large, and for the pixels under a zoom larger still.

**The page.** `lib/edit/edit_page.dart` stands at `/edit/:id`. The roll opens it with a button or the key E.

- `work.dart` holds the photo that is worked on: `touch(word, recipe)` for each change, one step for each finger, undo, redo and any step before. The steps stand in `history.json` in the folder of the shot, and the first recipe is always one of them.
- `stage.dart` shows the photo with zoom, compare, and what lies on it: circle, line, brush, cut, words. `finder.dart` asks for sky and people.
- `tools/` has one file for each group of tools. Glass, texture, date and frame are the editors of S4, unchanged.
- `sheets.dart` has the history, copy, export and "keep as a camera". Copy knows the parts of a recipe that can be ticked, `lib/core/edits.dart` has them. Pasting onto many happens in the grid of the roll.
- Keys: Ctrl or Command with Z, Shift Z, C, V, plus and minus; `[` and `]` for the tools, `\` to compare, Escape to leave. A slider in focus moves with the arrows.

## N2 import and export

- `lib/core/files/import.dart`: library, files and clipboard. A photo that comes in is copied whole into a new shot and never written to again. A file that cannot be read is named and the others go on.
- `rust/engine/src/files/raw.rs` reads DNG by itself. Its tests write their own files in every way of packing. No DNG of a real camera was at hand.
- `lib/core/export.dart` over `api/export.rs` makes the files: JPEG, PNG, TIFF with 16 bits, HEIF through the system, the original, shapes, before and after, sRGB and Display P3, with or without place and data.
- `native/`: `Photos` and `Pictures` in Swift, twice the same file for iOS and macOS (`tool/check.sh` compares them), `Photos.kt` for Android, `photos.cc` for Linux. One channel `yfcm/photos` for asking and `yfcm/handed` for what other apps hand over.

## N3 and N4 looks from photos, own cameras

- `lib/core/own_cameras.dart` keeps cameras of the person, one small JSON file each, and `camerasProvider` adds them to the 88.
- `lib/steal/steal_page.dart` at `/steal`: one to six photos in, what was taken out, with a slider for each. `theft.dart` is its state. `builder_page.dart` at `/build` has every number of the engine, `numbers.dart` says what they are called. `scan_page.dart` at `/scan` reads codes from the live picture and from photos.
- `yours_page.dart` is given to the shelf through `yoursPageProvider`. It takes the scroll controller of the sheet.
- `give.dart` sends a camera on as a file, a link, a code or a table. `receive.dart` takes any of them in. It asks before it keeps a camera from a link or a code, and says what came out of files. `door.dart` does the same for what another app or the command line hands over.
- `lib/core/albums.dart` has the open album, and the camera it remembers when it was asked to.

## Seen

In the app on Linux with the fake camera, at 320, 390 and 1280 px: the editor with its tools and the grid of photos. At 390 and 1280 px: stealing, builder, own cameras. At 390 px: compare, the history after closing, keeping, a stolen camera live, the code, scanning without a camera. Export at 320 and 390 px. Large text of 1.6 at 320 px is held by `test/edit/pages_test.dart`, which opens every tool and page at three sizes.

Edits were looked at on the scenes of a street by day, a sea and a town by night, at their strongest: no halos and no banding by day and at sea. By night, full haze removal leaves a faint light rim above trees. The scenes hold no face from near, so skin was only seen on a person far away and on drawn skin in the tests.

## Numbers

Debug build, software drawing, a shared machine of 4 cores: a look from one photo in 129 to 308 ms.

## Tests

`rust/core` (`edit`, `own`, `measure`, `zip`), `rust/engine/tests/{edit,raw,steal}.rs`, `test/edit`, `test/steal`. `test/steal/pass_on_test.dart` holds a real code before the fake lens and opens every kind of exported file.

`YFCM_PAGE=/edit/ID` opens a debug build at one page, which helps `tool/try.sh`.

## Left open

- The Swift and Kotlin has never run, and the Swift has never been compiled.
- Photos of the phone are copied, not shown in place (roll-2).
- Before and after is a picture. The slider film of share-3 belongs to film.
- No person is found on Android, Windows and Linux, and no HEIF is written there. The buttons are hidden.
- The lamp works only on photos that bring a picture of depth along.
