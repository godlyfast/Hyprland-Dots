#!/usr/bin/env bash
# ==================================================
#  KoolDots (2026)
#  Project URL: https://github.com/LinuxBeginnings
#  License: GNU GPLv3
#  SPDX-License-Identifier: GPL-3.0-or-later
# ==================================================
# Simple bash script to check and will try to update your system

# Local Paths
iDIR="${XDG_CONFIG_HOME:-$HOME/.config}/swaync/images"

aur_helper=
if command -v paru &> /dev/null; then
  aur_helper=paru
elif command -v yay &> /dev/null; then
  aur_helper=yay
fi

# Waybar count: repository packages, AUR packages, and Flatpak apps/runtimes.
if [[ ${1:-} == --count ]]; then
  repo_updates=$(checkupdates --nocolor)
  case $? in
    0|2) ;;
    *) echo '?'; exit 0 ;;
  esac

  aur_updates=
  if [[ -n $aur_helper ]]; then
    aur_updates=$("$aur_helper" -Qua --color never)
    case $? in
      0|1) ;;
      *) echo '?'; exit 0 ;;
    esac
  fi

  system_updates= user_updates=
  if command -v flatpak &> /dev/null; then
    if ! system_updates=$(flatpak remote-ls --system --updates --columns=ref) ||
       ! user_updates=$(flatpak remote-ls --user --updates --columns=ref); then
      echo '?'
      exit 0
    fi
  fi

  printf '%s\n' "$repo_updates" "$aur_updates" "$system_updates" "$user_updates" |
    awk 'NF {count++} END {print count+0}'
  exit
fi

# Check for required tools (kitty)
if ! command -v kitty &> /dev/null; then
  notify-send -i "$iDIR/error.png" "Need Kitty:" "Kitty terminal not found. Please install Kitty terminal."
  exit 1
fi

# Detect distribution and update accordingly
if [[ -n $aur_helper ]]; then
  # Arch-based: update native packages first, then user and system Flatpaks.
  kitty -T update -e bash -c '
    if "$1" -Syu && { ! command -v flatpak &> /dev/null || flatpak update; }; then
      notify-send -i "$2/ja.png" -u low "Arch-based system" "Updates completed."
    else
      echo
      read -rp "Update failed — press Enter to close..."
      exit 1
    fi
  ' bash "$aur_helper" "$iDIR"
  status=$?
  pkill -RTMIN+4 -u "$UID" -x waybar || true
  exit "$status"
elif command -v dnf &> /dev/null; then
  # Fedora-based
  kitty -T update -e sudo dnf update --refresh -y
  notify-send -i "$iDIR/ja.png" -u low 'Fedora system' 'has been updated.'
elif command -v apt &> /dev/null; then
  # Debian-based (Debian, Ubuntu, etc.)
  kitty -T update -e bash -c "sudo apt update && sudo apt upgrade -y"
  notify-send -i "$iDIR/ja.png" -u low 'Debian/Ubuntu system' 'has been updated.'
elif command -v zypper &> /dev/null; then
  # openSUSE-based
  kitty -T update -e sudo zypper dup -y
  notify-send -i "$iDIR/ja.png" -u low 'openSUSE system' 'has been updated.'
else
  # Unsupported distro
  notify-send -i "$iDIR/error.png" -u critical "Unsupported system" "This script does not support your distribution."
  exit 1
fi
