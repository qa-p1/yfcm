# Progress of SYS, around the app

What the part for the system, settings and other devices left behind, and what the next person must know.

## Done, seen, open

Done and seen on Linux: the channel, settings, links, languages (ground), the remote with two instances.
Written, first compiled in the final build: the iPhone side of widgets and menus (`Around.swift`, `Extras.swift`, `Intents.swift`).
Open: targets of the iPhone project, widgets, controls and Lock Screen camera, all of Android, links and menus of Windows and macOS, watch, smile and wave, voice, camera of the day.

## The channel between two devices

`lib/core/near/` with `near.dart` as its door, `rust/core/src/near.rs` for the keys, `rust/bridge/src/api/near.rs` between them.

- The device that waits: `final host = await NearHost.open(purpose: 'photos', name: ...)`. Show `host.code.value.typed` and a picture of `host.code.value.link`, and listen to `host.code`, because it changes after five wrong tries. `host.guests` gives a `NearChannel` for each device that came. Close the host with the page.
- The device that comes: `NearCode.read(text)` for typed digits and for a scanned picture, null when it is neither, then `joinNear(code, purpose: 'photos', name: ...)`. It throws a `YfTrouble` with a sentence to show.
- `channel.send({'kind': ...}, bytes: ...)` and `await for (final m in channel.messages)`. The kind `near` belongs to the channel. A message has room for 4 MB. Waiting for `send` keeps the memory small, and a reader that is busy slows the sender down.
- `sendFile(channel, file, about: {...})` and, when a message of the kind `file` comes, `takeFile(iterator, to)`. A file is there whole or not at all. The name in it is only a word of the other device, so choose the path yourself.
- `channel.ended` and the end of `messages` say that the line is gone, at the latest after 14 seconds of silence. The guest can come back with `channel.again()` while the host is open.
- `Rust.loaded()` is the library without the graphics card.

Tests: `rust/core/tests/near.rs`, `test/near/near_test.dart` with real sockets on this machine.
