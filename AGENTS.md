# Working on yfcm

yfcm is a free, private camera with 88 vintage looks, for Android, iOS, Windows, macOS and Linux. This file is the rules for working on it.

Read next: `docs/architecture.md` for how it is built, `docs/plan.md` for what comes next, `docs/progress/` for what each task left behind, `docs/findings.md` for what outside things turned out to be like. `PROMPT.md` is what the person asked for, whole and unchanged.

## Rules that never bend

1. **Never miss a shot.** Nothing stands between opening the app and the shutter: no welcome pages, no tips over the picture, no wait. A picture is safe on the disk before anything is done to it. Killing the app in the middle of a save loses nothing.
2. **What you see is what you get.** The live picture and the saved one come out of the same engine with the same numbers.
3. **Nothing locked.** No PRO, badge, trial, limit, waiting, watermark, ad, donation screen or rating request. No feature flag that hides something for money. A roll with 24 shots or a photo that develops tomorrow exists only as a game the person turns on. The word "premium" does not exist in the code.
4. **The original is never touched.** A shot is the original file plus a small recipe. Every look, frame and edit can be changed or removed years later.
5. **Private.** No account, server, analytics, crash upload or tracking. yfcm works in flight mode, all of it. It never connects to anything by itself. Checking for an update is a button, and talking to another own device happens only on the local network, after the person starts it. Place data is written only when the person turns it on.
6. **Our own cameras.** Bodies, names, icons and sample pictures are original. No brand names, model names, logos, film brand names or copied designs of real cameras or other apps, not in the app, the code or the store text. "In the manner of a 2005 compact" is fine. A copy of one is not.
7. **No dead buttons.** Every control works. What this device cannot do is hidden, or says why in one short sentence.
8. **Never pretend.** Do not write that something was tried when it was not. Do not tick a box because the code exists. A photo is never changed by invented detail: no generated faces, skies or objects.
9. **Free parts only.** No paid service, no key, no paid developer account. Every library must be free to use in an MIT app. No GPL code copied or linked. Write each licence into `THIRD_PARTY_NOTICES.md`.
10. **Leave the machine alone.** Never edit shell profiles, PATH, system or global settings. Everything the build needs stays inside the project folder.

**How to work**

- Tasks in plan order. Test first: write it, see it fail, make it pass.
- One commit for each task, in Conventional Commits form, pushed at once. Never sit on work that is good.
- After each task tick its box and its features, and add to `docs/progress/<group>.md`: task, commit, test output, measured numbers, what the next person must know.
- Something here does not work? Write what you saw in `docs/findings.md`, take the closest way that works inside these rules, and go on. Do not stop to ask.
- No device at hand: finish the code, test the rest with the fake camera (section 8), and write the exact steps into `docs/device-tests.md`.
- See a way to make a feature nicer inside these rules? Do it and note it.

**Code**

- Dart: `flutter_lints`, `dart format` at width 120, Riverpod 3 without code generation, `go_router`. Widgets read state and send intents. No logic in widgets.
- Rust: `cargo fmt`, `cargo clippy -- -D warnings`, no `unwrap` or `expect` outside tests, a one-line `SAFETY:` comment on each `unsafe` block.
- Swift and Kotlin only for what the system gives only there: camera, photos, buttons, lock screen, widgets.
- Colours, type, sizes, icons and components come from `yf_kit`. The camera page and the bodies have their own colours, kept in one file each.
- Errors reach the screen as a short plain sentence with a way out. Never the text of an exception.
- Words on screen: sentence case, short, plain. App names in lowercase.

**Documents:** no tables, no emojis, no em dashes, calm words, one `#` title, then a line that says what the document is for. README order: icon 96 px, `# yfcm`, one bold sentence, what it does, get it, how it works, privacy, build it, where things are, the yf series, licence. `CHANGELOG.md` newest first.

**Before every commit**

```sh
dart format --set-exit-if-changed lib test tool
flutter analyze --no-fatal-infos
flutter test
dart run packages/yf_kit/tool/kit.dart check
cargo fmt --manifest-path rust/Cargo.toml --all --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
```
