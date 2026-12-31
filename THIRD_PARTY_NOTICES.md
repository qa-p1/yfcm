# Notices

The parts of yfcm that others made, and their licences.

## Fonts and icons

- **Bricolage Grotesque:** SIL Open Font License 1.1. The text is in `packages/yf_kit/fonts/OFL.txt`.
- **Caveat** (handwriting on frames) and **Share Tech Mono** (letters of film edges, slides and recorders): SIL Open Font License 1.1. The texts are in `rust/engine/fonts`.
- **Outfit, DM Serif Display, Fredoka, Bebas Neue, Pacifico, Courier Prime, Shrikhand, Silkscreen** (own words on a picture): SIL Open Font License 1.1. They are kept as `Words*.ttf` in `rust/engine/fonts` with their licences beside them, cut down to Latin letters and under names of our own, as the licence asks for changed versions.
- **Phosphor icons:** MIT. The text is in `packages/yf_kit/fonts/Phosphor-MIT.txt`.

## Libraries

- **flutter_rust_bridge, wgpu, naga, png, half, bytemuck, pollster, serde, serde_json:** MIT or Apache-2.0.
- **crc32fast:** MIT or Apache-2.0.
- **zune-jpeg:** MIT, Apache-2.0 or Zlib. **jpeg-encoder:** MIT or Apache-2.0, and the licence of the Independent JPEG Group. This software is based in part on the work of the Independent JPEG Group.
- **CameraX, AndroidX core, lifecycle and exifinterface** (only in the Android app): Apache-2.0.
- **jni, ndk-sys** (only in the Android app): MIT or Apache-2.0.
- **cargokit** (`native/cargokit`): MIT and Apache-2.0.
- **flutter_riverpod:** MIT. **go_router, file_selector:** BSD-3-Clause.
- **ttf-parser:** MIT or Apache-2.0.
- **qrcode, miniz_oxide:** MIT or Apache-2.0 (miniz_oxide also Zlib). **rqrr:** MIT or Apache-2.0, with parts of quirc under the ISC licence.
- **spake2, hkdf, sha2, chacha20poly1305** and what they stand on (the channel between two devices): MIT or Apache-2.0. **curve25519-dalek, subtle:** BSD-3-Clause.
- **argon2, blake2, zeroize, getrandom** (the private album): MIT or Apache-2.0.

## The map

- **Coastlines, borders, lakes, rivers and towns** (`assets/world.map`): Natural Earth, public domain, from `nvkelso/natural-earth-vector`. `tool/map.py` made them small.

## Pictures

- **Test scenes** (`test/scenes`): cut out of San Giuseppe Bridge, Venice Sunset and Moonless Golf by Greg Zaal, Poly Haven, CC0.
- **Sample pictures** (`assets/samples`), made ready by `reference/samples.py`:
  - canal, lane, house, sunset, beach, meadow, morning, night, hall and bridge: cut out of San Giuseppe Bridge, Venice Sunset, Blouberg Sunrise 2, Spruit Sunrise, Moonless Golf, Royal Esplanade and Pedestrian Overpass, Poly Haven, CC0, as they are in the repository of three.js.
  - coffee: a photograph by Rachel Michetti, courtesy of Pikolo Espresso Bar, CC0, from scikit-image.
  - cat: a photograph by Stefan van der Walt, CC0, from scikit-image.
