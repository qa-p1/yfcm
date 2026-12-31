# Releasing

How the files are made and how a new version installs over the old one.

## Making the files

The workflow `build` is started by hand, under Actions. `only` chooses the systems. `mac` chooses the kind of machine for the iPhone and the Mac: with Apple silicon (`macos-26`, `macos-15`) or Intel (`macos-26-intel`, `macos-15-intel`). The files are the same from each, and the app for the Mac runs on both kinds. When one kind waits for a free machine, stop the run and take another. With `release` it puts all files and their sums into a draft of a release. Nobody sees a draft until a person publishes it, and a version that is out is never changed.

On one's own machine: `flutter build linux --release && linux/pack.sh`, on a Mac `flutter build macos --release && macos/pack.sh`, on Windows `flutter build windows --release` and then `windows/installer.iss` with Inno Setup.

## The command in a terminal

- Linux: the deb brings `yfcm`. An AppImage takes the same words.
- Windows: the installer offers to add `yfcm` to the path.
- Mac: `sudo ln -s /Applications/yfcm.app/Contents/Helpers/yfcm /usr/local/bin/yfcm`

`yfcm help` says the rest.

## The key of the Android builds

A new version installs over the old one only when both are signed with the same key. The build workflow looks for these secrets of the repository:

- `ANDROID_KEYSTORE_BASE64`: the key file, as base64.
- `ANDROID_KEYSTORE_PASSWORD`: its password.

Without them the workflow makes a key for that run and says so in its log. Such an APK cannot update one from another run: the old one has to be uninstalled first, which deletes the shots in it.

To make a key once and add it:

```sh
keytool -genkeypair -keystore yfcm.jks -alias yfcm -keyalg RSA -keysize 4096 -validity 20000 -dname "CN=yfcm"
base64 -w0 yfcm.jks
```

Put the text of the second command and the password into the two secrets, under Settings, Secrets and variables, Actions. Keep `yfcm.jks` in a safe place outside the repository. A lost key cannot be made again.
