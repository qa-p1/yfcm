#!/bin/sh
# Makes the dmg from build/macos/Build/Products/Release/yfcm.app into out/. Runs on a Mac.
set -e
cd "$(dirname "$0")/.."
v=$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')
rm -rf build/pack && mkdir -p out build/pack
app=build/pack/yfcm.app
cp -R build/macos/Build/Products/Release/yfcm.app $app

# The command for terminals, see native/macos/cli.c.
mkdir -p $app/Contents/Helpers
xcrun clang -O2 -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -Wl,-rpath,@executable_path/../Frameworks \
  native/macos/cli.c -o $app/Contents/Helpers/yfcm

# Signed for this Mac alone: there is no paid account. From the inside to the outside, and only the app gets the sandbox.
find $app/Contents/Frameworks -maxdepth 1 -name '*.framework' -exec codesign --force --sign - {} \;
codesign --force --sign - $app/Contents/Helpers/yfcm
codesign --force --sign - --entitlements macos/Runner/Release.entitlements $app
codesign --verify --deep --strict $app

# It must answer before anybody gets it. This loads the Rust library as the app does.
$app/Contents/Helpers/yfcm version
test "$($app/Contents/Helpers/yfcm cameras | wc -l)" -ge 88

ln -s /Applications build/pack/Applications
# The disk service of the machine is busy at times.
for i in 1 2 3 4 5; do
  hdiutil create -volname yfcm -srcfolder build/pack -ov -format UDZO "out/yfcm-$v-macos.dmg" && break
  sleep 5
done
test -f "out/yfcm-$v-macos.dmg"
ls -la out
