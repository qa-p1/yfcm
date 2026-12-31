# Films

What is done, what was seen working, and what is open in the part that films, for whoever goes on.

## Done

- `rust/film`: our own MP4 and MOV writer (Motion JPEG, PCM, H.264 and HEVC from the systems), a reader, repair of a file that was cut off, sound of the time (`voice.rs`), level, gain and wind (`ears.rs`).
- `rust/bridge/src/film`: codecs of the systems. `native/*/FilmWriter.swift`, `FilmEncoder.kt`, `film.cpp`.
- `rust/engine/src/reel.rs`: the stage of a film: shaking gate, flicker, tape faults, starts and ends, words of a recorder.
- `rust/bridge/src/reel`: filming, pause, time lapse, the ring for the last seconds, microphone.
- `lib/core/film/films.dart`: begins, pauses and ends films. `choices.dart` has every setting. `lib/core/capture/hands.dart` is what a camera does for films beside its feed.
- `lib/core/burst.dart`, `lib/camera/shutter.dart`: burst, holding the shutter.

## Open

- The channel `yfcm/film` of the systems, tests of the film modes, the page of a burst, live photos, films in the roll, slow motion, stop motion, focus pull, clapper, prompter, both sides, quiet mode.
