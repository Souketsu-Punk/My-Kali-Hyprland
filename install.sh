#!/usr/bin/env bash
# kali-rice installer — idempotent, backs up anything it replaces.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.rice-backup/$(date +%Y%m%d-%H%M%S)"
MIN_HYPRLAND="0.55.0"
DRY=0
SKIP_PKGS=0
ASSUME_YES=0
CONFIG_MODE="lua"        # lua (>=0.55) or conf (legacy <0.55)
HYPRLAND_MODE_NOTE=""

# tools installed with cargo / by this script live here
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

usage() {
  cat <<'USAGE'
Usage: ./install.sh [options]

Installs the whole kali-rice desktop on a Debian-family system (Kali, Debian, Ubuntu): Hyprland itself,
everything it needs, and the configuration. Anything already installed is skipped. Your existing desktop
(GNOME, KDE, XFCE...) is left untouched: Hyprland is added as one more session at the login screen.

  --dry-run       Show exactly what would happen, change nothing
  --yes, -y       Do not ask for confirmation
  --no-packages   Do not install any software; only set up the configuration
  -h, --help      Show this help
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --dry-run)     DRY=1 ;;
    --no-packages) SKIP_PKGS=1 ;;
    --yes|-y)      ASSUME_YES=1 ;;
    -h|--help)     usage; exit 0 ;;
    *)             echo "Unknown option: $arg" >&2; usage; exit 1 ;;
  esac
done

info() { printf '\033[1;36m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
run()  { if ((DRY)); then printf '   [dry-run] %s\n' "$*"; else "$@"; fi; }

check_hyprland() {
  if ! command -v Hyprland >/dev/null 2>&1; then
    warn "Hyprland not found. Install it first (see README)."
    return 0
  fi
  local ver
  ver="$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  if [[ -z "$ver" ]]; then
    warn "Could not detect the Hyprland version; assuming Lua config mode."
    CONFIG_MODE="lua"
  elif ver_ge "$ver" "$MIN_HYPRLAND"; then
    CONFIG_MODE="lua"
    info "Hyprland $ver OK (Lua config)"
  else
    CONFIG_MODE="conf"
    HYPRLAND_MODE_NOTE="Hyprland $ver is older than $MIN_HYPRLAND. Installing the MINIMAL legacy .conf config (many features missing). Upgrade to Hyprland >= $MIN_HYPRLAND and rerun ./install.sh to switch to the full Lua config."
    warn "$HYPRLAND_MODE_NOTE"
  fi
}

# ============================================================ packages (the "install everything" part)

FAMILY="other"
DISTRO_ID="unknown"
detect_family() {
  local osr="${RICE_OS_RELEASE:-/etc/os-release}" id="" like=""
  if [[ -r "$osr" ]]; then
    id="$(. "$osr"; echo "${ID:-}")"
    like="$(. "$osr"; echo "${ID_LIKE:-}")"
  fi
  DISTRO_ID="${id:-unknown}"
  case " $id $like " in
    *" kali "*|*" debian "*|*" ubuntu "*) FAMILY="debian" ;;
  esac
}

preflight() {
  local euid="${RICE_FORCE_EUID:-$EUID}"
  ((euid != 0)) || die "Run this as your normal user, not as root. It asks for sudo only when it needs it."
  [[ -d "$REPO/config" && -f "$REPO/packages/apt.txt" ]] || die "This does not look like the kali-rice folder (config/ or packages/apt.txt is missing)."
}

unsupported_distro() {
  warn "Automatic software installation supports Debian-family systems (Kali, Debian, Ubuntu). Detected: $DISTRO_ID."
  info "Install these with your package manager, then run:  ./install.sh --no-packages"
  sed 's/#.*//' "$REPO/packages/apt.txt" | awk 'NF { sub(/^!/, "", $1); split($1, a, "|"); print "   " a[1] }'
  die "Nothing was changed."
}

ver_of() { grep -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"${1:-}" | head -n1 || true; }
ver_ge() { [[ -n "${1:-}" && "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" == "$2" ]]; }   # $1 >= $2

pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q '^install ok installed'; }
pkg_candidate() {
  local c
  c="$(apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
  if [[ "$c" == "(none)" ]]; then c=""; fi
  printf '%s' "$c"
}
find_cmd() {   # path of a command wherever it came from (PATH, ~/.cargo/bin, ~/.local/bin)
  local p
  p="$(command -v "$1" 2>/dev/null || true)"
  if [[ -z "$p" && -x "$HOME/.cargo/bin/$1" ]]; then p="$HOME/.cargo/bin/$1"; fi
  if [[ -z "$p" && -x "$HOME/.local/bin/$1" ]]; then p="$HOME/.local/bin/$1"; fi
  printf '%s' "$p"
}

declare -a PLAN_INSTALL=() PLAN_PRESENT=() PLAN_MISSING=() PLAN_REQUIRED_MISSING=() PLAN_NOTES=()
declare -a RESULT_INSTALLED=() RESULT_FAILED=()
NEED_CARGO_MATUGEN=0

plan_has() {   # is this package already in some plan list?
  local x
  for x in "${PLAN_INSTALL[@]:-}"; do [[ "$x" == "$1" ]] && return 0; done
  for x in "${PLAN_PRESENT[@]:-}"; do [[ "${x%% *}" == "$1" ]] && return 0; done
  for x in "${PLAN_MISSING[@]:-}"; do [[ "$x" == "$1" ]] && return 0; done
  return 1
}

note_handbuilt() {   # a hand-built Hyprland tool is kept, but flagged: it can shadow or clash with packaged libraries
  case "$1" in hypr*) ;; *) return 0 ;; esac
  local path real
  path="$(find_cmd "$2")"
  real="$(readlink -f "$path" 2>/dev/null || echo "$path")"
  if ! dpkg -S "$real" >/dev/null 2>&1; then
    PLAN_NOTES+=("$2 at $path was not installed by apt (built by hand?). It is kept as it is. Hand-built Hyprland tools mixed with packaged libraries can crash; if that happens, install the packaged one and move the old copy aside (see the README, Lock screen).")
  fi
}

consider() {   # spec: [!]package[|command]
  local spec="$1" req=0 pkg cmd="" cand path
  if [[ "$spec" == '!'* ]]; then req=1; spec="${spec#!}"; fi
  pkg="${spec%%|*}"
  if [[ "$spec" == *'|'* ]]; then cmd="${spec#*|}"; fi
  plan_has "$pkg" && return 0
  if pkg_installed "$pkg"; then
    PLAN_PRESENT+=("$pkg (installed)")
    return 0
  fi
  if [[ -n "$cmd" ]]; then
    path="$(find_cmd "$cmd")"
    if [[ -n "$path" ]]; then
      PLAN_PRESENT+=("$pkg (you already have '$cmd': $path)")
      note_handbuilt "$pkg" "$cmd"
      return 0
    fi
  fi
  cand="$(pkg_candidate "$pkg")"
  if [[ -n "$cand" ]]; then
    PLAN_INSTALL+=("$pkg")
  else
    PLAN_MISSING+=("$pkg")
    if ((req)); then PLAN_REQUIRED_MISSING+=("$pkg"); fi
  fi
  return 0
}

hyprland_gate() {
  # Pick config format based on Hyprland version: Lua for >= MIN_HYPRLAND, legacy .conf for older.
  local have="" cand candv
  if command -v Hyprland >/dev/null 2>&1; then
    have="$(ver_of "$(Hyprland --version 2>/dev/null | head -n1)")"
  fi

  if [[ -n "$have" ]] && ver_ge "$have" "$MIN_HYPRLAND"; then
    CONFIG_MODE="lua"
    return 0
  fi

  cand="$(pkg_candidate hyprland)"
  candv="$(ver_of "$cand")"

  # New enough Hyprland is available from apt: upgrade/install it and use Lua.
  if [[ -n "$candv" ]] && ver_ge "$candv" "$MIN_HYPRLAND"; then
    if [[ -n "$have" ]]; then
      if pkg_installed hyprland; then
        PLAN_NOTES+=("Hyprland $have is installed but older than $MIN_HYPRLAND (needed for the Lua config): it will be upgraded to $candv.")
        PLAN_INSTALL+=("hyprland")
      else
        die "A hand-built Hyprland $have is installed, older than $MIN_HYPRLAND which the Lua config needs. Upgrade or remove it yourself, then run ./install.sh again. Nothing was changed."
      fi
    fi
    CONFIG_MODE="lua"
    return 0
  fi

  # No new-enough Hyprland available. If old Hyprland exists (or old apt candidate), fall back to .conf.
  if [[ -n "$have" ]]; then
    CONFIG_MODE="conf"
    HYPRLAND_MODE_NOTE="Hyprland $have is older than $MIN_HYPRLAND. Installing the MINIMAL legacy .conf config (many features missing). Upgrade to Hyprland >= $MIN_HYPRLAND and rerun ./install.sh to switch to the full Lua config."
    warn "$HYPRLAND_MODE_NOTE"
    return 0
  fi

  if [[ -n "$candv" ]]; then
    CONFIG_MODE="conf"
    HYPRLAND_MODE_NOTE="Your package sources offer Hyprland $candv (older than $MIN_HYPRLAND). Installing the MINIMAL legacy .conf config (many features missing). After install, upgrade to Hyprland >= $MIN_HYPRLAND and rerun ./install.sh to switch to the full Lua config."
    warn "$HYPRLAND_MODE_NOTE"
    return 0
  fi

  if [[ -z "$cand" ]]; then
    die "Your package sources do not offer 'hyprland' (typical for Debian stable and Ubuntu). Use Kali or Debian testing/unstable, or install Hyprland yourself and run ./install.sh --no-packages. Nothing was changed."
  fi

  die "Could not determine a usable Hyprland version. Nothing was changed."
}

dynamic_specs() {   # extra packages THIS machine needs, decided from what it already has
  local x any

  # a notification daemon (the one from another desktop does not run inside Hyprland)
  any=0
  for x in mako dunst swaync; do [[ -n "$(find_cmd "$x")" ]] && any=1; done
  ((any)) || echo "mako-notifier|mako"

  # audio: never replace PulseAudio with PipeWire (or the reverse) on someone's machine
  if [[ -n "$(find_cmd pipewire)" ]]; then
    echo "wireplumber|wpctl"
  elif [[ -n "$(find_cmd pulseaudio)" ]] || pkg_installed pulseaudio; then
    :
  else
    echo "pipewire|pipewire"; echo "pipewire-pulse"; echo "wireplumber|wpctl"
  fi

  # a file manager (SUPER+E)
  any=0
  if [[ -n "$(find_cmd xdg-mime)" && -n "$(xdg-mime query default inode/directory 2>/dev/null || true)" ]]; then any=1; fi
  for x in thunar nautilus dolphin pcmanfm pcmanfm-qt nemo caja; do [[ -n "$(find_cmd "$x")" ]] && any=1; done
  ((any)) || echo "thunar|thunar"

  # a web browser (SUPER+B)
  any=0
  if [[ -n "$(find_cmd xdg-mime)" && -n "$(xdg-mime query default x-scheme-handler/https 2>/dev/null || true)" ]]; then any=1; fi
  for x in firefox-esr firefox brave-browser chromium librewolf epiphany; do [[ -n "$(find_cmd "$x")" ]] && any=1; done
  ((any)) || echo "firefox-esr|firefox-esr"
}

resolve_matugen_via_cargo() {
  # matugen is not packaged on every distro: if apt lacks it, build it with cargo (needs cargo + a C compiler)
  [[ -n "$(find_cmd matugen)" ]] && return 0
  local x found=0 keep=()
  for x in "${PLAN_MISSING[@]:-}"; do
    if [[ "$x" == "matugen" ]]; then found=1; else keep+=("$x"); fi
  done
  ((found)) || return 0
  PLAN_MISSING=("${keep[@]:-}")
  [[ "${PLAN_MISSING[0]:-}" == "" ]] && PLAN_MISSING=()
  NEED_CARGO_MATUGEN=1
  PLAN_NOTES+=("matugen is not in your package sources: it will be built with cargo (takes a few minutes).")
  consider "cargo|cargo"
  consider "build-essential|cc"
}

build_plan() {
  local spec
  while IFS= read -r spec; do
    [[ -n "$spec" ]] && consider "$spec"
  done < <(sed 's/#.*//' "$REPO/packages/apt.txt" | awk 'NF { print $1 }')
  while IFS= read -r spec; do
    [[ -n "$spec" ]] && consider "$spec"
  done < <(dynamic_specs)
  resolve_matugen_via_cargo
}

show_plan() {
  local x
  printf '\n'
  if ((${#PLAN_PRESENT[@]})); then
    info "Already on your system, these will be SKIPPED (${#PLAN_PRESENT[@]}):"
    for x in "${PLAN_PRESENT[@]}"; do printf '     %s\n' "$x"; done
  fi
  if ((${#PLAN_INSTALL[@]})); then
    info "Will be INSTALLED with apt (${#PLAN_INSTALL[@]}):"
    printf '     %s\n' "${PLAN_INSTALL[*]}"
  else
    info "Nothing needs installing."
  fi
  if ((${#PLAN_MISSING[@]})); then
    warn "Not offered by your package sources, skipped (${#PLAN_MISSING[@]}): ${PLAN_MISSING[*]}"
  fi
  for x in "${PLAN_NOTES[@]:-}"; do [[ -n "$x" ]] && warn "$x"; done
  printf '\n'
}

confirm() {
  ((ASSUME_YES)) && return 0
  ((DRY)) && return 0
  if [[ ! -t 0 ]]; then
    die "This needs your confirmation but there is no terminal. Run it in a terminal, or add --yes."
  fi
  local ans
  read -r -p "Continue? [Y/n] " ans
  [[ -z "$ans" || "$ans" =~ ^[Yy] ]] || die "Cancelled. Nothing was changed."
}

apply_plan() {
  local pkg
  if ((${#PLAN_INSTALL[@]} == 0)); then return 0; fi
  info "Installing ${#PLAN_INSTALL[@]} package(s); your sudo password may be asked"
  if ! run sudo apt-get install -y -o Dpkg::Options::=--force-confold "${PLAN_INSTALL[@]}"; then
    warn "apt reported a problem; retrying the packages one by one so one bad package cannot block the rest"
    for pkg in "${PLAN_INSTALL[@]}"; do
      run sudo apt-get install -y -o Dpkg::Options::=--force-confold "$pkg" || true
    done
  fi
  ((DRY)) && return 0
  for pkg in "${PLAN_INSTALL[@]}"; do
    if pkg_installed "$pkg"; then RESULT_INSTALLED+=("$pkg"); else RESULT_FAILED+=("$pkg"); fi
  done
  return 0
}

install_matugen_cargo() {
  ((NEED_CARGO_MATUGEN)) || return 0
  [[ -n "$(find_cmd matugen)" ]] && return 0
  if [[ -z "$(find_cmd cargo)" ]] && ((!DRY)); then
    warn "cargo is not available, so matugen could not be built. Install it by hand: cargo install --locked matugen"
    return 0
  fi
  info "Building matugen with cargo (a few minutes)"
  run cargo install --locked matugen
}

packages_phase() {
  command -v apt-cache >/dev/null 2>&1 || die "apt was not found."
  if ((!DRY)); then
    command -v sudo >/dev/null 2>&1 || die "sudo is needed to install software but was not found."
  fi
  if ((DRY)); then
    info "Dry run: package lists are not refreshed, so availability below may be out of date"
  else
    info "Refreshing package lists (sudo)"
    if ! sudo apt-get update; then
      warn "Could not refresh the package lists (no internet?). Continuing with the lists you already have."
    fi
  fi
  hyprland_gate
  build_plan
  show_plan
  if ((${#PLAN_REQUIRED_MISSING[@]})); then
    die "Required packages that your sources do not offer: ${PLAN_REQUIRED_MISSING[*]}. Nothing was changed."
  fi
  confirm
  apply_plan
  install_matugen_cargo
  install_fonts
}

install_fonts() {
  # Waybar icons are Nerd Font glyphs; there is no apt package for the font.
  if command -v fc-list >/dev/null 2>&1 && fc-list 2>/dev/null | grep -qi 'JetBrainsMono Nerd'; then
    info "JetBrainsMono Nerd Font already installed"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl not found: install 'JetBrainsMono Nerd Font' manually (Waybar icons need it)."
    return 0
  fi
  local url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz"
  local dest="$HOME/.local/share/fonts/JetBrainsMonoNerd" tmp
  info "Downloading JetBrainsMono Nerd Font (needed for Waybar icons)"
  if ((DRY)); then
    printf '   [dry-run] download %s -> %s\n' "$url" "$dest"
    return 0
  fi
  tmp="$(mktemp -d)"
  if curl -fsSL -o "$tmp/font.tar.xz" "$url" && mkdir -p "$dest" && tar -xJf "$tmp/font.tar.xz" -C "$dest"; then
    fc-cache -f >/dev/null 2>&1 || true
  else
    warn "Font download failed; install 'JetBrainsMono Nerd Font' manually (Waybar icons need it)."
  fi
  rm -rf "$tmp"
}

ensure_dir() {
  # Make $1 a real directory. If it, or any parent below $HOME, exists as a file or a
  # dangling symlink, back that item up first (mkdir -p would otherwise fail with "File exists").
  local dir="$1" p="$1" rel
  while [[ "$p" != "$HOME" && "$p" != "/" && -n "$p" ]]; do
    if { [[ -e "$p" ]] && [[ ! -d "$p" ]]; } || { [[ -L "$p" ]] && [[ ! -e "$p" ]]; }; then
      rel="${p#"$HOME"/}"
      run mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
      run mv "$p" "$BACKUP_DIR/$rel"
      info "Backed up conflicting non-directory $p"
    fi
    p="$(dirname "$p")"
  done
  run mkdir -p "$dir"
}

link_file() {
  local src="$1" dst="$2" rel
  if [[ -L "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then return 0; fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    rel="${dst#"$HOME"/}"
    run mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
    run mv "$dst" "$BACKUP_DIR/$rel"
    info "Backed up existing $dst"
  fi
  ensure_dir "$(dirname "$dst")"
  run ln -s "$src" "$dst"
}

link_pkg_dir() {
  # Symlink every file under $1 into $HOME (path relative to $1), skipping metadata files.
  local dir="$1" file rel
  [[ -d "$dir" ]] || return 0
  while IFS= read -r -d '' file; do
    rel="${file#"$dir/"}"
    # Pick the Hyprland entrypoint for the detected version.
    if [[ "$rel" == ".config/hypr/hyprland.lua" && "$CONFIG_MODE" != "lua" ]]; then continue; fi
    if [[ "$rel" == ".config/hypr/hyprland.conf" && "$CONFIG_MODE" != "conf" ]]; then continue; fi
    link_file "$file" "$HOME/$rel"
  done < <(find "$dir" -type f ! -name '.generated-targets' -print0 | sort -z)
}

cleanup_stale_hypr_entrypoint() {
  local stale=""
  if [[ "$CONFIG_MODE" == "lua" ]]; then
    stale="$HOME/.config/hypr/hyprland.conf"
  else
    stale="$HOME/.config/hypr/hyprland.lua"
  fi
  if [[ -L "$stale" ]]; then
    local target
    target="$(readlink -f "$stale" 2>/dev/null || true)"
    if [[ "$target" == "$REPO/"* ]]; then
      run rm -f "$stale"
      info "Removed stale Hyprland entrypoint for $CONFIG_MODE mode: $stale"
    fi
  elif [[ -e "$stale" && "$CONFIG_MODE" == "lua" ]]; then
    # switching from legacy conf (our managed file) to lua: back it up
    local rel="${stale#"$HOME"/}"
    run mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
    run mv "$stale" "$BACKUP_DIR/$rel"
    info "Backed up legacy $stale (switched to Lua config)"
  fi
}

link_configs() {
  # config/<pkg>/<path-relative-to-$HOME>  ->  $HOME/<path>   (per-file symlinks)
  info "Linking configs ($CONFIG_MODE mode)"
  cleanup_stale_hypr_entrypoint
  local d
  for d in "$REPO"/config/*/; do link_pkg_dir "${d%/}"; done
}

# Apps that get wallpaper theming only if they are installed:  <dir under optional/>:<binary>
OPTIONAL_APPS=("nvim:nvim" "mako:mako" "dunst:dunst" "swaync:swaync" "hyprlock:hyprlock")

backup_stale_generated() {
  # Files matugen will now own (listed in <pkg>/.generated-targets): back up the user's own
  # version once, but never touch files we generated or seeded ourselves.
  local list="$1/.generated-targets" t dst
  [[ -f "$list" ]] || return 0
  while IFS= read -r t; do
    [[ -z "$t" || "$t" == \#* ]] && continue
    dst="$HOME/$t"
    if [[ -f "$dst" && ! -L "$dst" ]] && ! grep -qE 'GENERATED by matugen|rice-default' "$dst" 2>/dev/null; then
      run mkdir -p "$BACKUP_DIR/$(dirname "$t")"
      run mv "$dst" "$BACKUP_DIR/$t"
      info "Backed up your existing $dst (it is now generated from the wallpaper)"
    fi
  done < "$list"
}

link_optional() {
  info "Checking optional apps (Neovim, notification daemons)"
  local entry pkg bin notif=0
  for entry in "${OPTIONAL_APPS[@]}"; do
    pkg="${entry%%:*}"; bin="${entry##*:}"
    if command -v "$bin" >/dev/null 2>&1; then
      info "  $bin found: enabling wallpaper theming"
      backup_stale_generated "$REPO/optional/$pkg"
      link_pkg_dir "$REPO/optional/$pkg"
      seed_tree "$REPO/optional-defaults/$pkg"
      case "$pkg" in mako|dunst|swaync) notif=1 ;; esac
    else
      info "  $bin not installed: skipped"
    fi
  done
  if ((!notif)); then
    warn "No supported notification daemon (mako, dunst, swaync) installed, so notifications are not themed."
    warn "Recommended: sudo apt install mako-notifier   then re-run ./install.sh"
  fi
}

link_bin() {
  info "Linking scripts into ~/.local/bin"
  local f
  for f in "$REPO"/bin/*; do
    [[ -f "$f" ]] || continue
    link_file "$f" "$HOME/.local/bin/$(basename "$f")"
  done
}

seed_tree() {
  # Files under $1 are COPIED once into $HOME (never overwritten): generated colour
  # files' defaults and the user's own override files live here.
  local dir="$1" file rel dst
  [[ -d "$dir" ]] || return 0
  while IFS= read -r -d '' file; do
    rel="${file#"$dir/"}"; dst="$HOME/$rel"
    [[ -e "$dst" ]] && continue
    ensure_dir "$(dirname "$dst")"
    run cp "$file" "$dst"
  done < <(find "$dir" -type f -print0)
}

seed_defaults() {
  info "Seeding default (generated / user-owned) files"
  seed_tree "$REPO/defaults"
}

seed_wallpapers() {
  local dir="${RICE_WALLPAPERS:-$HOME/Pictures/Wallpapers}"
  run mkdir -p "$dir"
  local f
  for f in "$REPO"/wallpapers/*; do
    case "${f,,}" in
      *.jpg|*.jpeg|*.png|*.webp) [[ -e "$dir/$(basename "$f")" ]] || run cp "$f" "$dir/" ;;
    esac
  done
}

write_pam() {
  # complete stack: auth + account + session (without pam_systemd, so unlocking never opens a new login session)
  printf '%s\n' '#%PAM-1.0' \
    '# hyprlock PAM service, written by kali-rice' \
    '@include common-auth' \
    '@include common-account' \
    'session optional pam_keyinit.so force revoke' \
    '@include common-session-noninteractive' | sudo tee "$1" >/dev/null
}

setup_hyprlock_pam() {
  # Debian/Kali do not ship /etc/pam.d/hyprlock. Without it hyprlock cannot check your password.
  command -v hyprlock >/dev/null 2>&1 || return 0
  local pam="${RICE_PAM_FILE:-/etc/pam.d/hyprlock}"
  if [[ -f "$pam" ]]; then
    # An earlier kali-rice release wrote a shorter file; upgrade exactly that one, never anything else.
    local old
    old="$(printf '%s\n' '#%PAM-1.0' '@include common-auth' '@include common-account')"
    if [[ "$(cat "$pam")" == "$old" ]]; then
      info "Upgrading the hyprlock PAM file written by an earlier kali-rice (adds the session section)"
      if ((DRY)); then printf '   [dry-run] rewrite %s\n' "$pam"; return 0; fi
      write_pam "$pam" || warn "Could not update $pam"
    else
      info "hyprlock PAM file already exists ($pam), leaving it alone"
    fi
    return 0
  fi
  info "Creating $pam so hyprlock can check your password (needs sudo)"
  if ((DRY)); then
    printf '   [dry-run] write %s (auth + account + session via common-* files)\n' "$pam"
    return 0
  fi
  if write_pam "$pam"; then
    info "Created $pam"
  else
    warn "Could not create $pam. Without it you cannot unlock the screen; rice-lock will refuse to lock."
    warn "See the README (Lock screen) for the exact command to create it by hand."
  fi
}

install_session_wrapper() {
  # Fix relogin "no keyboard/mouse" race: on some DMs the logind session is not active yet when
  # Hyprland starts, so libinput rejects all input devices. We wrap start-hyprland with a tiny wait.
  # This is done safely: absolute paths, no login shell, only patches the known default Exec line,
  # and backs up the original desktop entry once.
  local wrapper_src="$REPO/bin/rice-session"
  local wrapper_dst="/usr/local/bin/rice-session"
  local dst="/usr/share/wayland-sessions/hyprland.desktop"
  local bak="/usr/share/wayland-sessions/hyprland.desktop.pre-kali-rice"
  [[ -f "$wrapper_src" ]] || return 0
  command -v start-hyprland >/dev/null 2>&1 || return 0
  [[ -f "$dst" ]] || return 0

  if ((DRY)); then
    printf '   [dry-run] install %s -> %s\n' "$wrapper_src" "$wrapper_dst"
    printf '   [dry-run] patch %s to use %s (backup: %s)\n' "$dst" "$wrapper_dst" "$bak"
    return 0
  fi

  if ! sudo install -m 0755 "$wrapper_src" "$wrapper_dst"; then
    warn "Could not install $wrapper_dst (sudo failed). Relogin input-race fix not applied."
    return 0
  fi

  if grep -q '^Exec=/usr/local/bin/rice-session$' "$dst"; then
    info "Hyprland session wrapper already installed ($dst)"
    return 0
  fi
  if ! grep -q '^Exec=/usr/bin/start-hyprland$' "$dst"; then
    info "Hyprland session entry has a custom Exec; leaving it alone ($dst)"
    return 0
  fi

  if [[ ! -f "$bak" ]]; then
    sudo cp "$dst" "$bak" || warn "Could not back up $dst"
  fi
  if sudo sed -i 's|^Exec=/usr/bin/start-hyprland$|Exec=/usr/local/bin/rice-session|' "$dst"; then
    info "Installed relogin-safe Hyprland session wrapper ($dst)"
  else
    warn "Could not patch $dst. Relogin input-race fix not applied."
  fi
}

check_hyprlock_origin() {
  # A hyprlock built or copied by hand can crash (heap corruption) against the system libraries,
  # and a hand-built copy in /usr/local/bin silently shadows the packaged one.
  command -v hyprlock >/dev/null 2>&1 || return 0
  command -v dpkg >/dev/null 2>&1 || return 0
  local hp ver cand
  hp="$(readlink -f "$(command -v hyprlock)")"
  dpkg -S "$hp" >/dev/null 2>&1 && return 0
  ver="$(hyprlock --version 2>&1 | head -n1)"
  if dpkg -s hyprlock >/dev/null 2>&1; then
    warn "The apt package hyprlock is installed, but a hand-built copy shadows it: $hp ($ver)."
    warn "Move it aside:  mkdir -p ~/handbuilt-backup && sudo mv $hp ~/handbuilt-backup/ && hash -r"
  else
    warn "hyprlock at $hp was not installed by apt ($ver). Hand-built copies can crash against the system libraries."
    cand="$(apt-cache policy hyprlock 2>/dev/null | awk '/Candidate:/{print $2}')"
    if [[ -n "$cand" && "$cand" != "(none)" ]]; then
      warn "apt offers hyprlock $cand. Fix: sudo apt install hyprlock, then move the old copy aside (see README)."
    fi
  fi
}

# ============================================================ verification and report

CHECK_FAILS=0
ck_ok()   { printf '   \033[32mok\033[0m    %s\n' "$*"; }
ck_warn() { printf '   \033[33mwarn\033[0m  %s\n' "$*"; }
ck_fail() { printf '   \033[31mFAIL\033[0m  %s\n' "$*"; CHECK_FAILS=1; }
need_cmd() {   # label command [warn]
  local p
  p="$(find_cmd "$2")"
  if [[ -n "$p" ]]; then ck_ok "$1 ($p)"
  elif [[ "${3:-}" == warn ]]; then ck_warn "$1 not found"
  else ck_fail "$1 not found"; fi
}

post_checks() {
  info "Checking the result"
  local ver x any sess

  ver="$(ver_of "$(Hyprland --version 2>/dev/null | head -n1)")"
  if [[ -z "$(find_cmd Hyprland)" ]]; then ck_fail "Hyprland is not installed"
  elif [[ -z "$ver" ]]; then ck_warn "Hyprland is installed (version unreadable)"
  elif ver_ge "$ver" "$MIN_HYPRLAND"; then ck_ok "Hyprland $ver (Lua config)"
  else
    if [[ "$CONFIG_MODE" == "conf" ]]; then
      ck_warn "Hyprland $ver is older than $MIN_HYPRLAND: using MINIMAL legacy .conf config (upgrade to >= $MIN_HYPRLAND and rerun ./install.sh for full Lua config)"
    else
      ck_fail "Hyprland $ver is older than $MIN_HYPRLAND (the Lua config needs the newer one)"
    fi
  fi

  sess=""
  for x in /usr/share/wayland-sessions/hyprland.desktop /usr/share/wayland-sessions/hyprland-uwsm.desktop; do
    [[ -f "$x" ]] && sess="$x"
  done
  if [[ -n "$sess" ]]; then ck_ok "login-screen session entry: $sess"; else ck_warn "no Hyprland entry in /usr/share/wayland-sessions (you can still start it by typing Hyprland in a text console)"; fi
  if [[ -f /etc/X11/default-display-manager ]]; then ck_ok "login manager: $(cat /etc/X11/default-display-manager)"; else ck_warn "no login manager found: start Hyprland from a text console with  Hyprland"; fi

  need_cmd "Waybar (top bar)" waybar
  need_cmd "rofi (launcher)" rofi
  need_cmd "kitty (terminal)" kitty
  need_cmd "swaybg (wallpaper)" swaybg
  need_cmd "matugen (wallpaper colours)" matugen
  need_cmd "wlogout (power menu)" wlogout warn
  need_cmd "hyprlock (lock screen)" hyprlock warn

  any=0; for x in mako dunst swaync; do [[ -n "$(find_cmd "$x")" ]] && any=1; done
  if ((any)); then ck_ok "notification daemon (mako, dunst or swaync)"; else ck_warn "no mako/dunst/swaync: notifications will not be themed"; fi

  if [[ -n "$(find_cmd wpctl)" || -n "$(find_cmd pactl)" ]]; then ck_ok "audio tools (wpctl or pactl)"; else ck_warn "no wpctl/pactl: the volume keys will not work"; fi
  need_cmd "NetworkManager (nmcli, for the Wi-Fi menu)" nmcli warn
  if command -v fc-list >/dev/null 2>&1 && fc-list 2>/dev/null | grep -qi 'JetBrainsMono Nerd'; then ck_ok "JetBrainsMono Nerd Font (bar icons)"; else ck_warn "JetBrainsMono Nerd Font not found: bar icons may show as boxes"; fi
}

final_report() {
  printf '\n'
  info "Summary"
  printf '     installed now ........ %s\n' "${#RESULT_INSTALLED[@]}"
  printf '     already present ...... %s (skipped)\n' "${#PLAN_PRESENT[@]}"
  printf '     not available ........ %s\n' "${#PLAN_MISSING[@]}"
  printf '     failed ............... %s\n' "${#RESULT_FAILED[@]}"
  if ((${#RESULT_FAILED[@]})); then warn "These failed to install: ${RESULT_FAILED[*]}"; fi
}

main() {
  if ((DRY)); then info "Dry run: nothing will be changed"; fi
  preflight
  if ((SKIP_PKGS)); then
    info "Skipping software installation (--no-packages)"
    check_hyprland
  else
    detect_family
    if [[ "$FAMILY" != "debian" ]]; then unsupported_distro; fi
    info "Detected $DISTRO_ID (Debian family): the full installation will run"
    packages_phase
  fi
  link_configs
  link_bin
  seed_defaults
  link_optional
  setup_hyprlock_pam
  install_session_wrapper
  check_hyprlock_origin
  seed_wallpapers

  if ((DRY)); then
    info "Dry run finished: nothing was changed."
    exit 0
  fi
  post_checks
  if ((!SKIP_PKGS)); then final_report; fi

  if [[ "$CONFIG_MODE" == "conf" ]]; then
    warn "Hyprland is older than $MIN_HYPRLAND: installed the MINIMAL legacy .conf config."
    warn "Many features are missing compared to the full Lua setup. Upgrade Hyprland to >= $MIN_HYPRLAND, then rerun ./install.sh to switch to the full Lua config."
  fi

  cat <<'DONE'

Done. Next steps:
  1. Log out. On the login screen choose the "Hyprland" session (usually a small menu or gear icon),
     then log in. Your normal desktop is untouched: you can switch back the same way.
  2. Put some images in ~/Pictures/Wallpapers (a few samples are fine).
  3. Press SUPER+W, pick a wallpaper, and the whole desktop recolours from it. SUPER+F1 shows the tutorial.
  Terminals started inside Hyprland already know ~/.local/bin and ~/.cargo/bin. If `rice-wallpaper` is
  "not found" elsewhere, add them to your PATH.
DONE
  if ((!SKIP_PKGS && CHECK_FAILS)); then
    warn "Some required parts are missing (FAIL lines above). Fix them, then run ./install.sh again: it skips what is done."
    exit 1
  fi
}
main
