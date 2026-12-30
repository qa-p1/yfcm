# yfcm_native

The camera of each system behind one interface, and the Rust library of yfcm built into the app.

- `yfcm.h` is what the camera code calls in Rust: hand over a frame, take the live picture.
- Each folder holds the capture code of one system and nothing else. What the app asks and what it hears back is in `lib/core/capture/` of the app, over the method channel `yfcm/capture`.
- `cargokit/` builds the Rust library. It is a copy of the one in yfdm (MIT and Apache-2.0).
