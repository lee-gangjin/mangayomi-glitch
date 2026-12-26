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
  test "${avif##*/}" = "libavif.so.$version" || ln -s "${avif##*/}" "$app/usr/lib/libavif.so.$version"
done
sed -e 's|^Exec=.*|Exec=mangayomi-glitch|' -e 's|^Name=.*|Name=Mangayomi Glitch|' linux/mangayomi.desktop > "$app/mangayomi.desktop"
gtk=$(pkg-config --variable=libdir gtk+-3.0)/gtk-3.0/$(pkg-config --variable=gtk_binary_version gtk+-3.0)
mkdir -p "$app/usr/lib/gtk-3.0/immodules"
cp -L "$gtk/immodules/im-wayland.so" "$gtk/immodules/im-xim.so" "$app/usr/lib/gtk-3.0/immodules/"
cat > "$app/AppRun" <<'EOF'
#!/bin/sh
SELF=$(readlink -f "$0")
HERE=${SELF%/*}
export PATH="${HERE}/usr/bin/:${PATH}"
LD_LIBRARY_PATH="${HERE}/usr/bin/lib:${HERE}/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
for fallback in "${HERE}"/usr/fallback/*; do
  /sbin/ldconfig -p 2> /dev/null | grep -q "${fallback##*/}" || LD_LIBRARY_PATH="${LD_LIBRARY_PATH}:${fallback}"
done
export LD_LIBRARY_PATH
if [ -z "${GTK_IM_MODULE_FILE:-}" ] && [ ! -e "@gtk@/immodules.cache" ] && [ -d "${XDG_RUNTIME_DIR:-}" ] && [ -O "${XDG_RUNTIME_DIR}" ]; then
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
  --executable "$app/usr/bin/mangayomi-glitch" --output appimage
for name in libjpeg.so libpng16.so; do
  set -- "$@" --library "$(library "$name")"
done
set -- "$@" --library "$avif"
for bundled in "$app"/usr/bin/lib/*.so*; do
  set -- "$@" --exclude-library "${bundled##*/}"
done
if find "$app" -type f -name '*.so*' -exec objdump -T {} + 2> /dev/null | grep -o 'GLIBC_2\.[0-9]*' | awk -F. '$2 > 39' | grep -m 1 .; then exit 1; fi
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 LDAI_OUTPUT="$output" "$tool" "$@"
ls -la "$output"
