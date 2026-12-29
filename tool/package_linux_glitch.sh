#!/bin/sh
set -eu
output=$1
bundle=build/linux/x64/release/bundle
app=build/linux/AppDir
tool=build/linux/linuxdeploy-x86_64.AppImage
digest=c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d

library() {
  ldconfig -p | awk -v name="$1" 'index($1, name ".") == 1 && $1 ~ /\.so\.[0-9]+$/ { print $NF; found = 1; exit } END { exit !found }'
}

test -x "$bundle/mangayomi-glitch"
if ! echo "$digest  $tool" | sha256sum -c - > /dev/null 2>&1; then
  curl -sSfL -o "$tool" https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-x86_64.AppImage
  echo "$digest  $tool" | sha256sum -c -
fi
chmod +x "$tool"

rm -rf build/linux/AppDir
mkdir -p "$app/usr/bin" "$app/usr/lib" "$app/usr/share/icons"
cp -r "$bundle"/* "$app/usr/bin/"
cp -rL linux/packaging/icons/* "$app/usr/share/icons"
mpv=$(library libmpv.so)
test -e "$app/usr/bin/lib/libmpv.so" || ln -s "${mpv##*/}" "$app/usr/lib/libmpv.so"
avif=$(library libavif.so)
for version in 16 15 14; do
  test "${avif##*/}" = "libavif.so.$version" && continue
  mkdir -p "$app/usr/fallback/libavif.so.$version"
  ln -s "../${avif##*/}/${avif##*/}" "$app/usr/fallback/libavif.so.$version/libavif.so.$version"
done
sed -e 's|^Exec=.*|Exec=mangayomi-glitch|' -e 's|^Name=.*|Name=Mangayomi Glitch|' linux/mangayomi.desktop > "$app/mangayomi.desktop"
gtk=$(pkg-config --variable=libdir gtk+-3.0)/gtk-3.0/$(pkg-config --variable=gtk_binary_version gtk+-3.0)
mkdir -p "$app/usr/lib/gtk-3.0/immodules"
cp -L "$gtk/immodules/im-wayland.so" "$gtk/immodules/im-xim.so" "$app/usr/lib/gtk-3.0/immodules/"
mkdir -p "$app/usr/libexec"
cp "$(pkg-config --variable=libdir gio-2.0)/glib-2.0/gio-launch-desktop" "$app/usr/libexec/"
cp linux/packaging/host-launch-glitch.sh "$app/usr/libexec/"
chmod +x "$app/usr/libexec/host-launch-glitch.sh"
c++ -std=c++17 -O2 linux/packaging/webkit_probe_glitch.cc $(pkg-config --cflags --libs webkit2gtk-4.1) \
  -o "$app/usr/libexec/webkit-probe-glitch"
cat > "$app/AppRun" <<'EOF'
#!/bin/sh
SELF=$(readlink -f "$0")
HERE=${SELF%/*}
if [ "${GLITCH_HOST_ENVIRONMENT:-}" != 1 ]; then
  export GLITCH_HOST_ENVIRONMENT=1
  export GLITCH_HOST_PATH="${PATH:-/usr/local/bin:/usr/bin:/bin}"
  [ -z "${LD_LIBRARY_PATH+x}" ] || export GLITCH_HOST_LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
  [ -z "${GTK_IM_MODULE+x}" ] || export GLITCH_HOST_GTK_IM_MODULE="$GTK_IM_MODULE"
  [ -z "${GTK_IM_MODULE_FILE+x}" ] || export GLITCH_HOST_GTK_IM_MODULE_FILE="$GTK_IM_MODULE_FILE"
  [ -z "${GIO_LAUNCH_DESKTOP+x}" ] || export GLITCH_HOST_GIO_LAUNCH_DESKTOP="$GIO_LAUNCH_DESKTOP"
fi
export GIO_LAUNCH_DESKTOP="${HERE}/usr/libexec/host-launch-glitch.sh"
export PATH="${HERE}/usr/bin/:${PATH}"
LD_LIBRARY_PATH="${HERE}/usr/bin/lib:${HERE}/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
host=" $(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p 2> /dev/null | awk '/x86-64/ { printf "%s ", $1 }')"
for fallback in "${HERE}"/usr/fallback/*; do
  case "$host" in *" ${fallback##*/} "*) ;; *) LD_LIBRARY_PATH="${LD_LIBRARY_PATH}:${fallback}" ;; esac
done
export LD_LIBRARY_PATH
if [ "${LD_LIBRARY_PATH%/usr/fallback/libgtk-3.so.0*}" != "$LD_LIBRARY_PATH" ] && [ -z "${GTK_IM_MODULE_FILE:-}" ] && [ ! -e "@gtk@/immodules.cache" ] && [ -d "${XDG_RUNTIME_DIR:-}" ] && [ -O "${XDG_RUNTIME_DIR}" ]; then
  export GTK_IM_MODULE_FILE="${XDG_RUNTIME_DIR}/mangayomi-glitch-immodules.cache"
  printf '"%s/im-wayland.so"\n"wayland" "Wayland" "gtk30" "/usr/share/locale" ""\n\n"%s/im-xim.so"\n"xim" "X Input Method" "gtk30" "/usr/share/locale" "ko:ja:th:zh"\n' "${HERE}/usr/lib/gtk-3.0/immodules" "${HERE}/usr/lib/gtk-3.0/immodules" > "$GTK_IM_MODULE_FILE"
  if [ -n "${WAYLAND_DISPLAY:-}" ] && [ "${GDK_BACKEND:-wayland}" != x11 ]; then
    export GTK_IM_MODULE="${GTK_IM_MODULE:+${GTK_IM_MODULE}:}wayland"
  elif [ -n "${GTK_IM_MODULE:-}" ]; then
    export GTK_IM_MODULE="${GTK_IM_MODULE}:xim"
  fi
fi
exec "${HERE}/usr/bin/mangayomi-glitch" "$@"
EOF
sed -i "s|@gtk@|$gtk|" "$app/AppRun"
chmod +x "$app/AppRun"
for name in libasound.so libjack.so libpipewire-0.3.so libusb-1.0.so; do
  fallback=$(library "$name") || continue
  mkdir -p "$app/usr/fallback/${fallback##*/}"
  cp -L "$fallback" $(ldd "$fallback" | awk '/libdb-/ { print $3 }') "$app/usr/fallback/${fallback##*/}/"
done

set -- --appdir "$app" --desktop-file "$app/mangayomi.desktop" \
  --icon-file "$app/usr/share/icons/hicolor/512x512/apps/mangayomi.png" \
  --executable "$app/usr/bin/mangayomi-glitch" \
  --exclude-library libwebkit2gtk-4.1.so.0 --exclude-library libjavascriptcoregtk-4.1.so.0
for bundled in "$app"/usr/bin/lib/*.so*; do
  set -- "$@" --exclude-library "${bundled##*/}"
done
gnutls=$(library libgnutls.so)
ssl=$(library libssl.so)
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tool" "$@" \
  --library "$(library libjpeg.so)" --library "$(library libpng16.so)" --library "$avif"
for name in "${avif##*/}" "${gnutls##*/}" "${ssl##*/}" $(ldd "$(library libwebkit2gtk-4.1.so)" "$avif" "$gnutls" "$ssl" | awk '{ print $1 }'); do
  test -f "$app/usr/lib/$name" || continue
  mkdir -p "$app/usr/fallback/$name"
  mv "$app/usr/lib/$name" "$app/usr/fallback/$name/"
  set -- "$@" --exclude-library "$name"
done
if readelf -dW "$app/usr/bin/lib/libdesktop_webview_window_plugin.so" | grep -w NOW; then exit 1; fi
for name in libwebkit2gtk-4.1.so.0 libjavascriptcoregtk-4.1.so.0; do
  mkdir -p "$app/usr/fallback/$name"
  cc -shared -x c /dev/null -Wl,-soname,"$name" -o "$app/usr/fallback/$name/$name"
done
if find "$app" -type f \( -name '*.so*' -o -perm -111 \) -exec objdump -T {} + 2> /dev/null | grep -o 'GLIBC_2\.[0-9]*' | awk -F. '$2 > 39' | grep -m 1 .; then exit 1; fi
LD_LIBRARY_PATH="$PWD/$app/usr/bin/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 LDAI_OUTPUT="$output" "$tool" "$@" --output appimage
ls -la "$output"
