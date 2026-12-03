#!/usr/bin/env bash
# ==================================================
#  KoolDots (2026)
#  Project URL: https://github.com/LinuxBeginnings
#  License: GNU GPLv3
#  SPDX-License-Identifier: GPL-3.0-or-later
# ==================================================
# Exercise the configured Waybar commands without running real package updates.
set -uo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib_test.sh
source "$HERE/lib_test.sh"

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin"
HOME_DIR="$WORK/home"
CALLS="$WORK/calls"
mkdir -p "$BIN" "$HOME_DIR/.config/hypr/scripts"
ln -s "$HERE/../Distro_update.sh" "$HOME_DIR/.config/hypr/scripts/Distro_update.sh"
for cmd in bash awk wc; do
  ln -s "$(type -P "$cmd")" "$BIN/$cmd"
done

cat >"$BIN/checkupdates" <<'EOS'
#!/usr/bin/env bash
if (( REPO_RC != 0 )); then exit "$REPO_RC"; fi
if (( REPO_COUNT == 0 )); then exit 2; fi
for ((i=0; i<REPO_COUNT; i++)); do printf 'repo%s 1 -> 2\n' "$i"; done
EOS
cat >"$BIN/yay" <<'EOS'
#!/usr/bin/env bash
case "$1" in
  -Qua)
    if (( AUR_COUNT == 0 )); then exit 1; fi
    for ((i=0; i<AUR_COUNT; i++)); do printf 'aur%s 1 -> 2\n' "$i"; done ;;
  -Syu) echo "${0##*/}" >> "$CALLS"; exit "$NATIVE_RC" ;;
  *) exit 88 ;;
esac
EOS
cat >"$BIN/flatpak" <<'EOS'
#!/usr/bin/env bash
case "$1" in
  remote-ls)
    if (( QUERY_RC != 0 )); then exit "$QUERY_RC"; fi
    case "$2" in
      --system) n=$SYSTEM_COUNT ;;
      --user) n=$USER_COUNT ;;
      *) exit 88 ;;
    esac
    for ((i=0; i<n; i++)); do printf 'app/ref%s/x86_64/stable\n' "$i"; done ;;
  update) echo flatpak >> "$CALLS"; exit "$FLATPAK_RC" ;;
  *) exit 88 ;;
esac
EOS
cat >"$BIN/kitty" <<'EOS'
#!/usr/bin/env bash
while (($#)); do
  if [[ $1 == -e ]]; then shift; exec "$@"; fi
  shift
done
exit 88
EOS
cat >"$BIN/notify-send" <<'EOS'
#!/usr/bin/env bash
echo notification >> "$CALLS"
EOS
cat >"$BIN/pkill" <<'EOS'
#!/usr/bin/env bash
for arg in "$@"; do
  if [[ $arg == -RTMIN+* ]]; then echo "refresh:${arg#-RTMIN+}" >> "$CALLS"; exit 0; fi
done
exit 88
EOS
chmod +x "$BIN"/{checkupdates,yay,flatpak,kitty,notify-send,pkill}

# Pull the actual commands from the module rather than duplicating the updater.
module_value() {
  awk -v key="\"$1\":" '
    /^"custom\/updater":[[:space:]]*\{/ { inside=1; next }
    inside && /^}/ { exit }
    inside && $1==key {
      sub(/^[[:space:]]*"[^"]+":[[:space:]]*/, "")
      sub(/,[[:space:]]*$/, "")
      sub(/^"/, ""); sub(/"$/, ""); print; exit
    }
  ' "$HERE/../../waybar/ModulesCustom"
}
COUNT_CMD=$(module_value exec)
UPDATE_CMD=$(module_value on-click)
REFRESH="refresh:$(module_value signal)"

run_command() {
  local command=$1; shift
  : > "$CALLS"
  OUTPUT=$(env -i PATH="$BIN" HOME="$HOME_DIR" XDG_CONFIG_HOME="$HOME_DIR/.config" CALLS="$CALLS" \
    REPO_COUNT=3 AUR_COUNT=2 SYSTEM_COUNT=2 USER_COUNT=1 REPO_RC=0 NATIVE_RC=0 FLATPAK_RC=0 QUERY_RC=0 \
    "$@" bash -c "$command" <<< '' 2>"$WORK/stderr")
  STATUS=$?
  OPERATIONS=$(<"$CALLS")
}

expect_count() {
  local label=$1 expected=$2; shift 2
  it "$label"
  run_command "$COUNT_CMD" "$@"
  if [[ $STATUS == 0 && $OUTPUT == "$expected" && -z $OPERATIONS ]]; then
    pass_msg
  else
    fail "expected count '$expected' and no package changes; status=$STATUS output='$OUTPUT' calls='$OPERATIONS' stderr='$(<"$WORK/stderr")'"
  fi
}

expect_update() {
  local label=$1 expected_status=$2 expected_calls=$3; shift 3
  it "$label"
  run_command "$UPDATE_CMD" "$@"
  if [[ $STATUS == "$expected_status" && $OPERATIONS == "$expected_calls" ]]; then
    pass_msg
  else
    fail "expected status $expected_status and calls '$expected_calls'; status=$STATUS calls='$OPERATIONS'"
  fi
}

expect_count 'count includes repositories, AUR and both Flatpak installations' 8
expect_count 'zero pending updates' 0 REPO_COUNT=0 AUR_COUNT=0 SYSTEM_COUNT=0 USER_COUNT=0
expect_count 'failed native query does not show a known-incomplete count' '?' REPO_RC=1
expect_count 'failed Flatpak query does not show a known-incomplete count' '?' QUERY_RC=1
expect_update 'update runs native then Flatpak then notification and refresh' 0 $'yay\nflatpak\nnotification\n'"$REFRESH"
expect_update 'failed native update does not continue or notify success' 1 $'yay\n'"$REFRESH" NATIVE_RC=1
expect_update 'failed Flatpak update does not notify success' 1 $'yay\nflatpak\n'"$REFRESH" FLATPAK_RC=1

mv "$BIN/flatpak" "$BIN/flatpak-disabled"
expect_count 'count remains usable when Flatpak is not installed' 5
expect_update 'updates remain usable when Flatpak is not installed' 0 $'yay\nnotification\n'"$REFRESH"
ln -s "$BIN/yay" "$BIN/paru"
expect_update 'paru is preferred when both AUR helpers are installed' 0 $'paru\nnotification\n'"$REFRESH"

summary 'test-distro-update'
