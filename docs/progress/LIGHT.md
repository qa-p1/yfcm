# Progress of LIGHT, long light and portrait

What is done, what was seen working, and what is open. Kept true with every push.

## Done

- Engine: `rust/engine/src/long` joins frames on the graphics card in 32 bit float, aligned by the picture and by motion sensors. Ways: smooth, lights, empty, stars, trails, night, storm, frames (for a film). `files/light.rs` keeps the joined light as a 16 bit DNG.
- Bridge: `rust/bridge/src/long.rs` (Keeper) and `api/long.rs`. `yfcm_live_motion` in `native/yfcm.h` takes how the device stands.
- App: `lib/core/long.dart`, the mode `long` in `lib/camera/modes/long.dart`, night in the top bar and in the tools.
- The fake camera plays cars, walkers, waves, a sky and a storm (`rust/engine/src/play.rs`).

## Open

- Seeing each way in the running app.
- `hold` and motion in Swift and Kotlin.
- All of portrait.
