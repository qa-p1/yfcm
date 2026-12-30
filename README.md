<img src="assets/icon/icon-round.png" width="96" alt="yfcm icon">

# yfcm

**Your fav camera.** As easy as the camera you know, with 88 vintage cameras inside, live before you press.

Free, open source, no account, no ads, nothing locked. For Android, iPhone and iPad, Windows, Mac and Linux.

yfcm is being built. There is nothing to install yet. [The plan](docs/plan.md) shows what is done.

## What it does

- **88 cameras:** each with its own body and its own look, from a 2005 compact to a plate of 1860.
- **What you see is what you get:** the live picture and the photo come out of the same engine.
- **The original stays:** every look can be changed or taken off years later.

[Every feature](docs/features.md) has its own line.

## How it works

Flutter draws the interface with `yf_kit`, the design kit all yf apps share. One engine in Rust makes the live picture, the photo, the film and the thumbnails on all five systems.

## Privacy

yfcm has no account, no server, no ads and no analytics. It never connects to anything by itself.

## Build it

[Working on yfcm](AGENTS.md) has the rules and the checks.

## Where things are

- `lib/`: the app. `rust/`: the engine. `native/`: the cameras of each system.
- `assets/cameras.jsonl`: the 88 cameras, one line for each.
- `reference/`: the tested reference of the engine, in Python.
- `docs/`: [architecture](docs/architecture.md), [engine](docs/engine.md), [cameras](docs/cameras.md), [screen](docs/screen.md), [features](docs/features.md), [plan](docs/plan.md).

## The yf series

[yfdm](https://github.com/qa-p1/yfdm) downloads, [yfgo](https://github.com/qa-p1/yfgo) finds the way, yfcm takes the picture.

## Licence

[MIT](LICENSE). Parts by others are named in [the notices](THIRD_PARTY_NOTICES.md).
