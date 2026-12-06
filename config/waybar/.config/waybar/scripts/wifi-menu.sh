#!/usr/bin/env bash
# Wi-Fi menu for Waybar (right-click the network module).
# Lists networks in rofi, asks for the password in rofi when one is needed
# (nmcli's own prompt only works in a terminal, which Waybar does not have).
set -u

THEME="$HOME/.config/rofi/rice.rasi"
ICON=$'\U000f0928'   # nf-md-wifi
LOCK=$'\uf023'       # padlock

notify() {
  if command -v notify-send >/dev/null 2>&1; then notify-send -a wifi "$1" "${2:-}" || true; fi
}

menu() {
  local theme_args=()
  [[ -f "$THEME" ]] && theme_args=(-theme "$THEME")
  rofi -dmenu -i "${theme_args[@]}" "$@"
}

ask_password() {
  menu -password -p "Password for $1" -theme-str 'listview { lines: 0; fixed-height: false; }' </dev/null
}

short_error() {  # first useful line of an nmcli error
  printf '%s' "$1" | sed 's/^Error: //' | grep -v '^[[:space:]]*$' | head -n1
}

command -v nmcli >/dev/null 2>&1 || { notify "Wi-Fi" "nmcli not found (install network-manager)"; exit 1; }

if ! nmcli radio wifi 2>/dev/null | grep -q enabled; then
  nmcli radio wifi on >/dev/null 2>&1 || true
  sleep 2
fi

nmcli device wifi rescan >/dev/null 2>&1 || true
sleep 1

active_ssid="$(nmcli -t --escape no -f ACTIVE,SSID device wifi 2>/dev/null | awk -F: '$1=="yes"{sub(/^yes:/,""); print; exit}')"

# strongest access point first; one line per network name
mapfile -t rows < <(nmcli -t --escape no -f IN-USE,SIGNAL,SECURITY,SSID device wifi list 2>/dev/null | sort -t: -k2,2nr)
declare -a ssids=() secs=() labels=()
declare -A seen=()
for row in "${rows[@]}"; do
  IFS=: read -r _inuse signal sec ssid <<<"$row"
  [[ -z "$ssid" || -n "${seen[$ssid]:-}" ]] && continue   # skip hidden / duplicate names
  seen[$ssid]=1
  mark="  "; [[ "$ssid" == "$active_ssid" ]] && mark="✓ "
  lock=""; [[ -n "$sec" && "$sec" != "--" ]] && lock="  $LOCK"
  ssids+=("$ssid"); secs+=("$sec"); labels+=("${mark}${ssid}   ${signal}%${lock}")
done

if ((${#ssids[@]} == 0)); then
  notify "Wi-Fi" "No networks found"
  exit 0
fi

choice="$(printf '%s\n' "${labels[@]}" | menu -format i -p "$ICON  Connect Wi-Fi")" || exit 0
[[ "$choice" =~ ^[0-9]+$ ]] || exit 0
ssid="${ssids[$choice]}"
sec="${secs[$choice]}"

# Picked the network you are already on: offer to disconnect
if [[ "$ssid" == "$active_ssid" ]]; then
  action="$(printf 'Disconnect\nCancel\n' | menu -p "$ssid")" || exit 0
  if [[ "$action" == "Disconnect" ]]; then
    dev="$(nmcli -t -f DEVICE,TYPE device 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')"
    [[ -n "$dev" ]] && nmcli device disconnect "$dev" >/dev/null 2>&1 && notify "Wi-Fi" "Disconnected from $ssid"
  fi
  exit 0
fi

if [[ "$sec" == *802.1X* ]]; then
  notify "Wi-Fi" "$ssid is a company/school (802.1X) network. Set it up once with: nm-connection-editor"
  exit 0
fi
secured=1; [[ -z "$sec" || "$sec" == "--" ]] && secured=0

# Is there already a saved profile for this network name?
saved_profile() {
  local name
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    if [[ "$(nmcli -g 802-11-wireless.ssid connection show id "$name" 2>/dev/null)" == "$1" ]]; then
      printf '%s' "$name"; return 0
    fi
  done < <(nmcli -t --escape no -f NAME,TYPE connection show 2>/dev/null | awk -F: '$NF=="802-11-wireless"{sub(/:802-11-wireless$/,""); print}')
  return 1
}

success() { notify "Wi-Fi" "Connected to $ssid"; exit 0; }
failure() { notify "Wi-Fi: could not connect to $ssid" "$(short_error "$1")"; exit 1; }

profile="$(saved_profile "$ssid" || true)"

if [[ -n "$profile" ]]; then
  # Known network: just bring it up. If that fails (changed/wrong password), ask again.
  if out="$(nmcli --wait 25 connection up id "$profile" 2>&1)"; then success; fi
  ((secured)) || failure "$out"
  pw="$(ask_password "$ssid")" || exit 0
  [[ -n "$pw" ]] || exit 0
  nmcli connection modify id "$profile" wifi-sec.psk "$pw" >/dev/null 2>&1
  if out="$(nmcli --wait 25 connection up id "$profile" 2>&1)"; then success; fi
  failure "$out"
fi

# New network
if ((secured)); then
  pw="$(ask_password "$ssid")" || exit 0
  [[ -n "$pw" ]] || exit 0
  if out="$(nmcli --wait 25 device wifi connect "$ssid" password "$pw" 2>&1)"; then success; fi
  # A failed attempt leaves a broken profile behind that NetworkManager keeps retrying: remove it.
  nmcli connection delete id "$ssid" >/dev/null 2>&1 || true
  failure "$out"
else
  if out="$(nmcli --wait 25 device wifi connect "$ssid" 2>&1)"; then success; fi
  nmcli connection delete id "$ssid" >/dev/null 2>&1 || true
  failure "$out"
fi
