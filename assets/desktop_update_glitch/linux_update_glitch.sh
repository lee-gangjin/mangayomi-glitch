#!/bin/sh
set -eu
PATH=/usr/bin:/bin
export PATH
mask=$(umask)
umask 077
mode=$1
shift
private() {
  case $(ls -ld -- "$1") in ??????????+*) return 1;; esac
  user=$(id -un)
  group=$(stat -c %g -- "$1")
  case $(getent group "$group") in "$user:"*":$group:" | "$user:"*":$group:$user") ;; *) return 1;; esac
  getent passwd | awk -F: -v group="$group" -v user="$user" '$4 == group && $1 != user { other = 1 } END { exit other }'
}
writable() {
  test "$((0$2 & 0002))" != 0 && return 0
  test "$((0$2 & 0020))" != 0 || return 1
  ! private "$1"
}
check() {
  test "$(id -u)" != 0 || return 1
  test -f "$1" && test ! -L "$1" && test -w "$1" && test -x "$1" || return 1
  test "$(readlink -f -- "$1")" = "$1" || return 1
  test "$(stat -c %u -- "$1")" = "$(id -u)" || return 1
  test "$(stat -c %h -- "$1")" = 1 || return 1
  permissions=$(stat -c %a -- "$1")
  test "$((0$permissions & 06000))" = 0 || return 1
  ! writable "$1" "$permissions" || return 1
  test "$((0$permissions & 0300))" = 192 || return 1
  directory=${1%/*}
  test -w "$directory" || return 1
  while test "$directory" != /; do
    owner=$(stat -c %u -- "$directory")
    test "$owner" = 0 || test "$owner" = "$(id -u)" || return 1
    permissions=$(stat -c %a -- "$directory")
    if writable "$directory" "$permissions"; then
      test "$owner" = 0 && test "$((0$permissions & 01000))" != 0 || return 1
      test "$directory" != "${1%/*}" || return 1
    fi
    directory=${directory%/*}
    test -n "$directory" || directory=/
  done
  stat -c '%d:%i:%s:%Y:%Z' -- "$1"
}
if test "$mode" = check; then check "$1"; exit; fi
test "$mode" = install
work=$1
target=$2
parent=$3
identity=$4
original=$5
digest=$6
host=${GLITCH_HOST_PATH:-$PATH}
test "${work%/*}" = "${target%/*}"
test "$(readlink -f -- "$work")" = "$work"
test "$(stat -c %u -- "$work")" = "$(id -u)"
test "$(stat -c %a -- "$work")" = 700
case ${work##*/} in .mangayomi-update-*) ;; *) exit 1;; esac
exec >"$work/install.log" 2>&1
exec 9<"$target"
flock -n 9
new=$work/package.AppImage
backup=$work/previous.AppImage
test ! -e "$backup" && test ! -L "$backup" || exit 1
test -f "$new" && test ! -L "$new" || exit 1
test "$(stat -c %h -- "$new")" = 1
test "$(stat -c %u -- "$new")" = "$(id -u)"
test "$(check "$target")" = "$identity"
test "$(sha256sum < "$target" | cut -d ' ' -f 1)" = "$original"
test "$(sha256sum < "$new" | cut -d ' ' -f 1)" = "$digest"
command -v setsid > /dev/null
chmod --reference="$target" -- "$new"
touch "$work/helper-ready"
n=0
while kill -0 "$parent" 2>/dev/null; do
  n=$((n + 1))
  test "$n" -le 120 || exit 1
  sleep 1
done
child=''
launch() {
  umask "$mask"
  exec setsid /usr/bin/env PATH="$host" "$@" 9<&-
}
rollback() {
  trap - EXIT HUP INT TERM
  if test -n "$child"; then
    if /bin/kill -TERM -- "-$child" 2>/dev/null; then
      sleep 1
      /bin/kill -KILL -- "-$child" 2>/dev/null || true
    fi
    wait "$child" 2>/dev/null || true
  fi
  if test -f "$backup" && test "$(sha256sum < "$backup" | cut -d ' ' -f 1)" = "$original" &&
    test "$(sha256sum < "$target" | cut -d ' ' -f 1)" = "$digest"; then
    mv -fT -- "$backup" "$target"
    sync -f "$target"
  fi
  if test "$(sha256sum < "$target" | cut -d ' ' -f 1)" = "$original"; then
    rm -f -- "$new" "$backup" || true
    launch "$target" >"$work/rollback.log" 2>&1 &
  fi
  exit 1
}
trap rollback EXIT HUP INT TERM
test "$(check "$target")" = "$identity"
test "$(sha256sum < "$target" | cut -d ' ' -f 1)" = "$original"
test "$(sha256sum < "$new" | cut -d ' ' -f 1)" = "$digest"
ln -- "$target" "$backup"
sync -f "$work"
mv -fT -- "$new" "$target"
sync -f "$target"
launch MANGAYOMI_UPDATE_WORK="$work" "$target" >"$work/startup.log" 2>&1 &
child=$!
n=0
while test ! -f "$work/app-ready"; do
  kill -0 "$child" 2>/dev/null || exit 1
  n=$((n + 1))
  test "$n" -le 120 || exit 1
  sleep 1
done
kill -0 "$child" 2>/dev/null
trap - EXIT HUP INT TERM
rm -- "$backup" "$work/helper-ready" "$work/app-ready" "$work/config.json" "$work/linux_update_glitch.sh"
rm -- "$work/install.log" "$work/startup.log"
rmdir -- "$work"
