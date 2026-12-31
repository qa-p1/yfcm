# Progress of ROLL, the roll, the private album and sharing

What the part for photos after the shutter left behind, and what the next person must know.

## Done and seen in the running app on Linux

- The roll in five orders, albums, trips, rolls of film with covers, bin of 30 days, one year ago (`lib/roll/grid_page.dart`, `sorting.dart`, `collections_page.dart`, `moments.dart`, `lib/core/albums.dart`).
- Search (`search.dart`, `lib/core/seen.dart`, `rust/engine/src/sight.rs`), room, originals that go, doubles and blurred ones.
- The private album: `rust/bridge/src/vault.rs`, `lib/core/private.dart`, `private_page.dart`.
- The map: `assets/world.map`, made by `tool/map.py`, `lib/core/place.dart`, `map_page.dart`, `world_view.dart`.
- Photos of a folder on a computer (`lib/core/library.dart`, `library_view.dart`).
- Share with choices and shapes: `lib/core/give.dart` makes the files, `make_sheet.dart` asks. What else can become of photos stands below, from `shotToolsProvider`.
- Photos to another own device: `between.dart` and `between_page.dart`, tried with two running apps on this machine and with real sockets in `test/roll/between_test.dart`.
- The other yf apps: `lib/core/friends.dart`, `lib/roll/tools.dart`. A place reached a stand-in for yfgo on Linux.
- A year in pictures (`year_page.dart`), your numbers (`mine_page.dart`), both counted in `mine.dart`. The word of the day (`word.dart`, `word_page.dart`, 365 words in `assets/words.txt`).
- The three hidden cameras were done with the shelf, see S.md.

## What goes on by itself

`lib/roll/quiet_work.dart` stands around the whole app. It writes places into new photos while that is on, lets yfcm look at photos while the device is on a cable, lets originals go when the person said so, and asks anew which yf apps are there when somebody comes back.

## The native side

One channel each: `yfcm/library`, `yfcm/private`, `yfcm/sight`, `yfcm/place`, `yfcm/friends`. `RollDoors` joins them in Swift, Kotlin and C++. The Swift files but `Library.swift` are the same on iPhone and Mac, and `tool/check.sh` compares them. The Kotlin was compiled here against the API of Android 16, the C++ for Windows with MinGW, the Swift was only read. Steps for devices are in `docs/device-tests.md`.

## What the next person must know

- A photo knows more than its fields: `Shot.rest` holds `place`, `word`, `library` (the id in the library of the phone), `from`, `flat` (its original was let go) and `page`.
- `PhotoGiver.files` is the only way out for a photo to other apps. It takes care of place and data, so use it for whatever is added.
- Another device never chooses a path. `PhotoLine` checks every name, and a photo is moved into the roll only when all its files are there.
- Whoever opens a page that needs to know what is in photos mixes in `Looks`.
- `Mine` and `YearOf` are plain functions over shots, without a widget and without a file.
