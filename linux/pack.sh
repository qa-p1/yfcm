#!/bin/sh
# Makes the deb and the AppImage from build/linux/x64/release/bundle into out/. With APPIMAGE=no it leaves the AppImage out
# and keeps its folder, build/pack/yfcm.AppDir, which runs as it is.
set -e
cd "$(dirname "$0")/.."
v=$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')
id=io.github.qap1.yfcm
bundle=build/linux/x64/release/bundle
mkdir -p out
rm -rf build/pack && mkdir -p build/pack

# What both have in common. $1 is the folder that stands for /usr.
shared() {
  mkdir -p "$1/share/applications" "$1/share/metainfo" "$1/share/doc/yfcm"
  cp linux/$id.desktop "$1/share/applications/"
  cp linux/$id.metainfo.xml "$1/share/metainfo/"
  cp LICENSE "$1/share/doc/yfcm/copyright"
  cp THIRD_PARTY_NOTICES.md "$1/share/doc/yfcm/"
  for n in 64 128 256 512; do
    mkdir -p "$1/share/icons/hicolor/${n}x$n/apps"
    cp linux/icons/$n.png "$1/share/icons/hicolor/${n}x$n/apps/$id.png"
  done
}

deb=build/pack/deb
mkdir -p $deb/DEBIAN $deb/opt/yfcm $deb/usr/bin
cp -R $bundle/. $deb/opt/yfcm/
strip --strip-unneeded $deb/opt/yfcm/lib/*.so || true
chmod -R go=rX $deb/opt
# It must start where nobody has the folder of the build.
if ! readelf -d $deb/opt/yfcm/lib/libyfcm_native_plugin.so | grep -q 'PATH.*\[$ORIGIN\]'; then
  echo 'libyfcm_native_plugin.so looks for its library in another place' >&2
  exit 1
fi
# The same program is the window and the command of the terminal.
ln -s /opt/yfcm/yfcm $deb/usr/bin/yfcm
shared $deb/usr
# As new as the machine that built it, and no newer.
libc=$(objdump -T $deb/opt/yfcm/yfcm $deb/opt/yfcm/lib/*.so | grep -o 'GLIBC_2\.[0-9]*' | sort -uV | tail -1 | sed 's/GLIBC_//')
cat > $deb/DEBIAN/control <<C
Package: yfcm
Version: $v
Section: graphics
Priority: optional
Architecture: amd64
Depends: libc6 (>= $libc), libgtk-3-0 | libgtk-3-0t64, libgdk-pixbuf-2.0-0, libstdc++6, libvulkan1
Recommends: mesa-vulkan-drivers, xdg-desktop-portal
Suggests: heif-gdk-pixbuf, webp-pixbuf-loader
Installed-Size: $(du -sk $deb/opt $deb/usr | awk '{n+=$1} END {print n}')
Maintainer: The yfcm project <noreply@github.com>
Homepage: https://github.com/qa-p1/yfcm
Description: 88 vintage cameras for photos and webcams
 Shows the picture of a camera from another time before you press the shutter,
 and develops photos and RAW files that you have, in a window or a terminal.
 Nothing leaves this computer.
C
dpkg-deb --root-owner-group --build $deb "out/yfcm-$v-linux-x64.deb"

app=build/pack/yfcm.AppDir
mkdir -p $app/usr
cp -R $deb/opt/yfcm $app/usr/yfcm
shared $app/usr
cp linux/$id.desktop $app/
cp linux/icons/256.png $app/$id.png
ln -s $id.png $app/.DirIcon
cat > $app/AppRun <<'R'
#!/bin/sh
exec "$(dirname "$(readlink -f "$0")")/usr/yfcm/yfcm" "$@"
R
chmod +x $app/AppRun
if [ "$APPIMAGE" != no ]; then
  tool=build/pack/appimagetool
  curl -fsSL --retry 3 -o $tool https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
  # It has no fixed version, so the log says which one this was.
  sha256sum $tool
  chmod +x $tool
  ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 $tool --no-appstream $app "out/yfcm-$v-linux-x64.AppImage"
fi
ls -la out
