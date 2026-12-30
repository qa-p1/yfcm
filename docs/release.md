# Releasing

How the files are made and how a new version installs over the old one.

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
