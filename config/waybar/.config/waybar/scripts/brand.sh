#!/usr/bin/env bash
set -u

# Read distro info (Kali/Debian/Ubuntu/etc.)
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
fi

icon=""  # generic Linux fallback
case " ${ID:-} ${ID_LIKE:-} " in
  *" kali "*)     icon="" ;;
  *" debian "*)   icon="" ;;
  *" ubuntu "*)   icon="" ;;
  *" arch "*)     icon="" ;;
  *" fedora "*)   icon="" ;;
  *" manjaro "*)  icon="" ;;
  *" opensuse "*) icon="" ;;
  *" alpine "*)   icon="" ;;
esac

user="${USER:-$(id -un)}"
user="$(printf '%s' "$user" | tr '[:lower:]' '[:upper:]')"

printf '%s  %s\n' "$icon" "$user"
