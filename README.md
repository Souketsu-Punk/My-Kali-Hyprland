# kali-rice

A wallpaper-driven Hyprland desktop for Kali (and other Debian-family systems).
Pick a wallpaper and the whole desktop recolours from it, in the spirit of Ryoku and Omarchy.

**Status: early.** The installer and Lua modules are tested with stubs; see *Known unknowns* below.

## What you get

| Piece | Tool |
|---|---|
| Compositor | Hyprland (Lua config, 0.55+) |
| Colour engine | [matugen](https://github.com/InioX/matugen) (Material You from the wallpaper) |
| Bar / launcher / terminal | Waybar / rofi / kitty (Waybar icons need JetBrainsMono Nerd Font, which the installer fetches) |
| Wallpaper | swaybg (or awww if installed) |
| Control | `rice-wallpaper`, `rice-menu`, `rice-welcome` (tutorial) |

Recoloured automatically: Hyprland borders, Waybar, kitty UI colours, rofi.
Terminal ANSI colours are deliberately fixed so command output stays readable.

## Install (from any other desktop: GNOME, KDE, XFCE...)

```bash
git clone https://github.com/YOUR-USER/kali-rice ~/kali-rice
cd ~/kali-rice
./install.sh --dry-run   # shows exactly what would happen, changes nothing
./install.sh
```

One command installs **everything**, Hyprland included, and sets up the configuration. It works on Debian-family systems
(Kali, Debian, Ubuntu) and **only adds software: your current desktop is not touched**. Hyprland appears as one more
session at the login screen.

**What it does, in order**

1. Checks the machine and refuses to continue (before changing anything) if it cannot work: you are root, the
   distribution is not Debian-family, your repositories do not offer Hyprland, or the offered Hyprland is older than 0.55
   (the config is Lua). Debian stable and Ubuntu usually do not offer a recent Hyprland; Kali and Debian testing do.
2. Works out a plan and shows it: what is **already installed (skipped)**, what **will be installed**, and what your
   repositories do not offer. It asks before doing anything (`--yes` skips the question).
3. Installs the missing packages with one `apt` call (if one package fails, the others still install).
4. Builds `matugen` with cargo only if apt does not have it, and downloads the JetBrainsMono Nerd Font if missing.
5. Links the configuration and scripts, backing up anything it replaces into `~/.rice-backup/<date>/`.
6. Checks the result and prints a summary. **Running it again is safe: it skips whatever is already done.**

**"Already installed" means installed by any means**: an apt package, a command you built by hand, a tool in
`~/.cargo/bin`. It is never installed twice. (A hand-built Hyprland tool is kept but flagged, because mixing hand-built and
packaged Hyprland libraries can crash.)

**It adapts to your machine instead of replacing things**

| If you already have | It does |
|---|---|
| PulseAudio | keeps it; the volume keys use `pactl` (PipeWire users get `wpctl`) |
| no sound server at all | installs PipeWire |
| dunst, mako or swaync | keeps it (and themes it); otherwise installs mako |
| a file manager / browser | uses yours (SUPER+E / SUPER+B follow your system defaults); otherwise installs Thunar / Firefox |
| NetworkManager missing | reports it; it never installs or changes your networking |
| Hyprland older than 0.55 from apt | upgrades it; a hand-built old one is left alone and you are told |

Options: `--dry-run`, `--yes`, `--no-packages` (only the configuration, you install software yourself), `--help`.
After it finishes: **log out, choose the "Hyprland" session on the login screen, log in**, then press SUPER+W.

## Troubleshooting

* **Wi-Fi menu** (right-click the network module) asks for the password in rofi. A wrong password no longer
  leaves a broken saved profile behind.
* **Default browser** (SUPER+B) follows your system default. Change it with
  `xdg-settings set default-web-browser firefox-esr.desktop` (or any `*.desktop` name).
* **Login hangs / lock screen problems:** run `rice-diagnose` (works from a text console: Ctrl+Alt+F3) and read the
  file it writes. To test autostart, `touch ~/.config/hypr/.rice-safe`, log out and in, then delete the file.
* Hyprland is configured with `misc.allow_session_lock_restore`, so a crashed lock screen can be started again
  instead of forcing a reboot. hyprlock itself is not configured by this repo.

## Lock screen and power menu

* **hyprlock** is configured and themed from your wallpaper (`optional/hyprlock/`). Lock with **SUPER+CTRL+L** or the
  power menu. Debian/Kali do not ship `/etc/pam.d/hyprlock`; without it hyprlock cannot check your password, so
  `install.sh` creates it (needs sudo) and `rice-lock` refuses to lock if it is missing.
* **Power menu** (wlogout): Lock -> `rice-lock`, Logout -> `rice-logout`. Hibernate -> `rice-hibernate`, which checks that hibernation can work (needs swap at least as large as RAM) and says why if not. `rice-logout` exits cleanly
  (`uwsm stop` on a uwsm session) and ends the login session if the compositor does not exit within 12 s.
* If hyprlock dies, press Ctrl+Alt+F3, log in, run `rice-lock`, then switch back to the desktop.
* **hyprlock installed by hand?** If `dpkg -S $(readlink -f $(command -v hyprlock))` says "no path found", it did not come
  from apt. Hand-built copies can crash with heap corruption (`malloc(): invalid size`) against the system libraries. Kali packages
  hyprlock: `sudo apt install hyprlock`, and if `type -a hyprlock` still lists an old copy first (for example in `/usr/local/bin`),
  remove that copy. `install.sh` and `rice-wallpaper doctor` warn about this.
* **hyprlock 0.9.2 can abort** (SIGABRT in `pam_end`, a known upstream bug, see hyprwm/hyprlock#953). `rice-lock --minimal`
  locks with a tiny config: if that also aborts, the cause is not the kali-rice config. `pamtester hyprlock $USER authenticate`
  (package `pamtester`) tests the PAM service without hyprlock. To create the PAM file by hand:
  `printf '%s\n' '#%PAM-1.0' '@include common-auth' '@include common-account' 'session optional pam_keyinit.so force revoke' '@include common-session-noninteractive' | sudo tee /etc/pam.d/hyprlock`
* hypridle (auto-lock when idle) is not configured yet.

## Finding a login hang (session recorder)

`rice-sessionlog` starts at every login and writes a log to `~/.local/state/rice/session-logs/` (newest 8 kept), which
**survives a freeze and a forced power-off**. Every 5 seconds it writes a heartbeat: whether the login session is active, the
state of the Hyprland process and what the kernel has it waiting on, load, and each GPU's power state; plus Hyprland's own log
(without the touchpad noise). `rice-logout` leaves notes in it. After a hang: reboot, run `rice-diagnose`, and read the
"session logs" section. If the last heartbeat is far older than the moment you gave up, the whole machine froze; if heartbeats
continue, only the desktop was stuck; if there is no log for that session, the hang happened before autostart.
Disable with `touch ~/.config/hypr/.rice-nolog`.

## Tutorial popup

On every login a quick-start window appears (Start, Keys, Bar, Theming, Customize, Help tabs), coloured from
your wallpaper. Tick **"Don't show this again at startup"** and close it, and it stops appearing.
Reopen it any time with **Super+F1**, the rice menu, or `rice-welcome`; untick the box (or run
`rice-welcome --reset`) to get the popup at login again. Needs `python3-gi` and `gir1.2-gtk-3.0`.

## The bar

Left: brand, media, workspaces. Centre: focused window. Right: network, volume, CPU, memory, temperature,
battery, clock, tray, power. Hover the Wi-Fi module to see the connected network name; right-click it
for the Wi-Fi menu; click the clock/battery/network to toggle their alternate text.
Edit `config/waybar/.config/waybar/config.jsonc` (the brand text is the first module) to make it yours.

## What follows the wallpaper

| Part | Colour role |
|---|---|
| Window borders (focused) | gradient: primary -> tertiary |
| Window borders (unfocused) | secondary, muted |
| Rofi (border, selection, prompt, panels) | tertiary / primary / surface |
| Waybar panels + tooltips | surface, tertiary border |
| Brand, active workspace, window title, network, CPU | primary |
| Memory, volume, clock, media | tertiary |
| Temperature, battery (normal) | secondary |
| Critical states, power button | error (adapts to the palette) |
| Neovim (editor, syntax, diagnostics, diff, popups) | the whole palette; open Neovims update live |
| Notifications (mako / dunst / swaync) | surface background, tertiary border, error for critical |
| Fixed on purpose | battery charging (green), battery low (amber), kitty ANSI palette |

Something not changing? Run `rice-wallpaper doctor`: it checks the tools, templates, generated files and
shows the primary colour each app received.

## Neovim and notifications (optional, auto-detected)

`install.sh` enables these only for apps it finds installed.

**Neovim.** Adds a `rice` colorscheme that is applied on startup and re-applied *live* in every open
Neovim when you change wallpaper. It touches only `colors/rice.lua`, `plugin/rice.lua` and `lua/rice/`
in `~/.config/nvim`, never your `init.lua`. Opt out with `vim.g.rice_disable = true`.
Warnings stay amber on purpose, like the Waybar low-battery colour.

**Notifications.** Supported: **mako**, **dunst** (>= 1.9, uses a drop-in file so your `dunstrc` is untouched)
and **swaync**. mako's `config` and swaync's `style.css` become generated files; your original is backed up to
`~/.rice-backup/` once. Not supported yet: xfce4-notifyd (Kali's XFCE default). Recommended on Hyprland:
`sudo apt install mako-notifier`, then re-run `./install.sh`.

Adding your own app: drop a template plus a `~/.config/matugen/apps.d/<app>.toml` snippet
(see `optional/*/`); `rice-wallpaper` merges all snippets automatically.

## Keys (additions to normal Hyprland binds)

| Keys | Action |
|---|---|
| SUPER+W | Pick wallpaper (thumbnail grid) -> recolour everything |
| SUPER+SHIFT+W | Random wallpaper |
| SUPER+SHIFT+T | Toggle dark/light |
| SUPER+SPACE | Rice menu (wallpaper, mode, colour scheme, reload, edit config, tutorial) |
| SUPER+F1 | Tutorial window |
| SUPER+CTRL+L | Lock the screen |
| SUPER+M | Log out (clean) |
| SUPER+Return / Q / D / B / F / V | Terminal / close / launcher / browser / fullscreen / float |
| SUPER+H J K L (or arrows) | Move focus |
| SUPER+1..0, +SHIFT | Workspace / move window |

## How it works

```
rice-wallpaper -> set wallpaper -> matugen reads templates -> writes colour files -> reload Waybar/kitty/Hyprland
```

* `config/matugen/.config/matugen/templates/` holds one template per app, with placeholders like
  `{{colors.primary.default.hex}}`.
* matugen writes generated files (`~/.config/hypr/colors.lua`, `waybar/colors.css`, ...) into your home, **not** this repo.
* `defaults/` is copied once so everything works before your first wallpaper (your original cyan/purple palette).
* Hyprland falls back to that palette if `colors.lua` is missing or broken.

## Color schemes

Pick a scheme from `SUPER+SPACE` → `Color scheme`, or run `rice-wallpaper scheme <name>`.

* **Matugen schemes** (`scheme-tonal-spot`, `scheme-expressive`, `scheme-neutral`, etc.): generated via matugen templates from the current wallpaper.
* **`souketsu` (Souketsu's)**: a custom wallpaper-driven scheme (no matugen scheme type) built around the **60:30:10** rule:
  - **60% dominant**: deep grey / near-monochrome surfaces (with a slight wallpaper tint) + off-white text.
  - **30% supporting**: a muted, harmonious wallpaper tint for secondary UI tones.
  - **10% accent**: a clear wallpaper accent for primary highlights (borders/cursor/active elements).
  It also keeps white, deep grey, and monochrome tones present so the theme stays cohesive. The generator is `bin/rice-palette-souketsu` (used automatically by `rice-wallpaper` when `souketsu` is selected).

## Customise without breaking updates

* **Your Hyprland changes -> `~/.config/hypr/user.lua`** (loaded last, never overwritten).
* Defaults for programs live in `config/hypr/.config/hypr/modules/programs.lua`.
* Update with `git pull && ./install.sh`.

## Add another app to the theme

1. Create `config/matugen/.config/matugen/templates/<app>-colors.<ext>` using the placeholders.
2. Add a `[templates.<app>]` block to `config/matugen/.config/matugen/config.toml`.
3. Make the app's config import the generated file, and add its reload to `reload_apps` in `bin/rice-wallpaper`.
4. Put a default copy under `defaults/` so first boot works.

Ideas next: hyprlock, GTK/Qt, Firefox, SDDM, a Quickshell control panel.

## Known unknowns (please report!)

* `hl.dsp.window.fullscreen()` (SUPER+F) is a best guess at the Lua API. Check `/usr/share/hypr/stubs/hl.meta.lua`.
* Template placeholder names follow matugen's documented format; versions differ. Check its wiki if a template fails.
* `awww` CLI usage is assumed to match the old `swww` one.
* The installer is tested against simulated machines (fresh, complete, partial, hand-built tools, missing Hyprland, offline,
  failing packages, PulseAudio/dunst/Nautilus desktops) and against a real `apt` for the "not offered" path, but a full
  install on real Kali/Debian machines is the real test: please report what breaks.
* Only Debian-family systems (apt) are supported for automatic installation. On other distributions the installer lists the
  packages to install by hand and stops without changing anything; then run `./install.sh --no-packages`.

## Layout

```
install.sh            installer (--dry-run, --no-packages)
optional/<app>/       linked only if the app is installed (nvim, mako, dunst, swaync, hyprlock)
optional-defaults/    default palette copies for those apps (seeded once)
packages/             apt.txt (what gets installed)
bin/                  rice-wallpaper, rice-menu  (-> ~/.local/bin)
config/<pkg>/...      per-file symlinked into $HOME
defaults/...          copied once, never overwritten
wallpapers/           optional bundled images (redistributable only)
```

## License

MIT. Wallpapers you add keep their own licenses.
