# dotfiles

Personal dotfiles for Debian on amd64, managed with [chezmoi](https://www.chezmoi.io/).
chezmoi deploys the configs, [Ansible](ansible/) installs system packages (apt), and
[mise](https://mise.jdx.dev/) manages CLI tools and language runtimes.

Debian on amd64 is the only supported system: on any other, `chezmoi init` refuses before its first prompt, naming
what it found. A machine that is already set up is covered by the playbook, which asserts the same before its first
change (`chezmoi apply` doesn't evaluate the config template).

Primary repo: <https://git.chenantunez.com/cwchen-twn/dotfiles> (mirrored to GitHub).

## New machine

```sh
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply \
    --source ~/Documents/Gitea/cwchen-twn/dotfiles https://git.chenantunez.com/cwchen-twn/dotfiles.git
```

`init` asks once per machine for the git identity, the SSH key name and extra Claude profile names. What the machine
installs comes from one of two places:

- **A machine listed in [`devices.yaml`](devices.yaml)** (matched by its DMI product name,
  `cat /sys/class/dmi/id/product_name`) takes its role, GUI and HiDPI settings and its four lists from its entry, and
  is asked nothing else.
- **Any other machine** is asked for them: the role (laptop, desktop or dev-server), whether it has a graphical desktop
  (GUI), whether its screen is HiDPI, and a checklist per category.

| Category | Items |
|---|---|
| devops | kubernetes (kubectl, helm, kubectx), terraform, docker, tailscale, qemu (+ qemu-utils, cloud-image-utils) |
| runtimes | node (+pnpm), go, java (+maven, gradle), rust, bun, python (uv) |
| desktop | brave, kitty, libinput-gestures, libreoffice, calibre, obsidian, dbeaver, fcitx5, supersonic, zapfast, thunderbird |
| extras | postgres, openvpn (2.x), openfortivpn, nordvpn, nvidia-cuda, claude-code, mint |

| Setting | What it changes |
|---|---|
| `gui: false` | no LXQt, labwc, boot theme, login screen, fonts, autostarts or desktop helpers; `desktop` takes only the headless apps (Brave), installed without its menu entry, wrapper and policies |
| `role: laptop` | security updates only on AC power, the reboot is yours; Docker starts on first use, PostgreSQL by hand |
| `role: desktop` | as laptop, but updates don't wait for AC power |
| `role: dev-server` | reboots itself at 04:30 after a security update, also with users logged in, and doesn't wait for AC power; Docker and PostgreSQL start at boot; sleep and hibernation are masked; `earlyoom` also spares dockerd, containerd and k3s |
| `hidpi: true` | 2x login screen and panel sizes, scaled GRUB theme (on a MacBook also a bigger GRUB and console font) |

A dev-server is a machine you work on. App servers (internet-facing, minimal) are set up by the hcloud repo, so
these dotfiles have no app-server role.

**Adding a device:** add an entry to `devices.yaml` with its product name and every key (the file's comment says which
values are valid; `chezmoi init` refuses a wrong one, naming it), commit, and on that machine run
`chezmoi apply --init`. Changing an entry works the same way: once the change is pulled, every chezmoi command stops
with "chezmoi.toml is out of date" until `chezmoi apply --init` (or `chezmoi update --init`, which also pulls) has
rewritten `chezmoi.toml` and applied it. A machine set up before `devices.yaml` needs that once too.

With `tailscale` selected, the devops role makes your user the Tailscale operator, and a user service
(`taildrop-receive`) saves files sent to this machine with Taildrop (from the iPhone, say) into `~/Downloads/Taildrop`.

Core tools are always installed: git, gh, glab, tea, fish, tmux, neovim, lazygit, ripgrep, fd, fzf, jq, sops, age,
gitleaks, rtk, codebase-memory-mcp and the Bitwarden CLI. System info / monitoring: fastfetch, btop, duf, gdu (mise);
inxi (`sysinfo`), lm-sensors, smartmontools, iotop-c, nethogs, nvtop, s-tui, acpi, speedtest-cli (apt); `mem-stat [N]`
(where memory is: RAM, pressure, earlyoom's limits and real kills, zram, swap partition and swapfile with their roles,
`/tmp`, and the top N apps' RAM and swap; `mem-stat --where [N]` uses sudo to split each app's swap per device),
`battery` (status, health, charge cap; `battery full` charges to 100% once, `battery
limit` caps it again, `battery info`/`tlp` for upower and TLP) and `sudo intel_gpu_top` on MacBooks. The
JetBrainsMono Nerd Font is installed on a machine with a GUI, and it is the default `monospace`
(`~/.config/fontconfig/conf.d/50-monospace.conf`), so every terminal and code font gets Nerd Font icons.

Network toolbox (apt unless noted; `myip` and `ports` are fish functions):

| Area | Tools |
|---|---|
| DNS | dig, nslookup, host (bind9-dnsutils), whois, doggo (mise) |
| Reachability / path | mtr, traceroute, arping, gping (mise) |
| Scanning / discovery | nmap, ncat, arp-scan (`sudo arp-scan -l`), netcat |
| HTTP / TLS / APIs | xh, grpcurl, websocat (mise), testssl (Debian's name for testssl.sh), sslscan |
| Mail | swaks |
| Capture | tcpdump, tshark, ngrep (with sudo) |
| Bandwidth | iperf3, iftop, nload, nethogs, speedtest-cli |
| Wi-Fi / links | wavemon, iw, ethtool, nmcli |
| Interfaces / routes | ip, ss (iproute2) |
| Addressing / sockets | ipcalc, socat, `myip` (public IPv4/IPv6 + local), `ports` (listeners + processes) |

Change the selection later in the machine's `devices.yaml` entry, then `chezmoi apply --init`; on an unlisted
machine, with `chezmoi init --prompt` (or `chezmoi edit-config`), then `chezmoi apply`. Deselecting something stops
managing it; it does not uninstall it, and turning `gui` off leaves the desktop that is installed.

Bootstrap order (`home/.chezmoiscripts/`): install ansible, install mise, fetch the age key from Vaultwarden, log in to
GitHub (`gh`, optional: Ansible and mise download ~20 release binaries through the GitHub API, which allows only 60
anonymous requests/h; with the login they use `gh auth token`), apply the dotfiles, then run the Ansible playbook,
`mise install`, fisher, the ssh-agent unit, and the Claude plugins/MCP servers. Finally, create this machine's SSH key
if it's missing.

A desktop app downloaded from its own releases (libinput-gestures, DBeaver, ZapFast, Obsidian) doesn't block the
rest when its download or install fails: the playbook and the other scripts finish, `chezmoi apply` then names the app
and exits non-zero, and the next apply tries just that app again (`ansible/optional-apps.yml`), then, if it
installed, adds it to the LXQt panel and menu.

Afterwards: log out and back in (login shell, groups, desktop settings), then run `register-ssh-key` (fish). It logs in
to `gh`, `glab` and `tea` where needed and uploads the key. If you skipped the GitHub login and a step hit the rate
limit: `gh auth login`, then `chezmoi apply` (re-runs only what changed or failed).

## Fresh Debian install from USB (laptops)

`install/debian/` builds an unattended Debian netinst ISO: Debian testing (forky) + LXQt on Wayland, no disk
encryption, GPT/EFI/ext4. The ISO is Debian's daily testing netinst, so the installer and the system it installs are
both forky, the same system this repo runs (#57, #66). A stable netinst can't install testing: its installer sets the
target to its own release whatever the preseed says.

```sh
cdisk iso build install/debian --write sdX   # asks username, full name, Wi-Fi and passwords; writes the stick
```

`cdisk` is the catopia-disk CLI (mise installs it); `iso build` needs xorriso and `--write` needs udisks2, both from
the desktop Ansible role. It downloads the daily testing netinst (`~/.cache/catopia-disk/`, checked against Debian's
`SHA256SUMS`, downloaded again when a new daily build is out: ~940 MB), renders the profile
(`install/debian/profile.toml`) and leaves `./debian-forky-<hostname>.iso` (mode 0600: it holds the password hash and
the Wi-Fi password). Without `--write` it only builds. `sdX` is the whole USB disk, such as `sdb`: cdisk refuses an
internal disk. Every value has a default or is asked in the form, and can come from
`~/.config/catopia-disk/config.toml` (a `[debian]` table), `CATOPIA_DISK_<KEY>` or `--set key=value`, except the two
secrets (`wifi_pass`, `password`), which are only typed in or fetched. The profile carries no personal value: the
username and full name have no default.

Boot the target from the stick (Mac: hold Option, pick "EFI Boot"). The default boot entry
**wipes the first non-USB disk** and installs without questions (~15 min, needs the Wi-Fi from the build). Built
with an empty SSID (the form then asks no Wi-Fi password), it stops once to ask for the network.
The login screen already runs on Wayland (weston kiosk); log into "LXQt (Wayland)", then run `~/bootstrap.sh`, which
is the chezmoi one-liner above, and log in again with "LXQt (labwc)".

- `profile.toml`, `preseed.cfg.tmpl` and the `boot/grub/` and `isolinux/` menu templates: the profile. The installer
  answers and the boot menus are Go templates; the values, secrets included, are filled in at build time and only live
  in the ISO (mode 0600).
- `pick-disk.sh`: picks the internal disk and zeroes its old partition tables (used drives, APFS, LVM). It stops the
  install, with the disks untouched, when the installer's release isn't the profile's (forky).
- `late.sh`: points SDDM's greeter at weston (2x on Retina MacBooks; forky's desktop task brings no X server), drops
  `~/bootstrap.sh` and writes a NetworkManager profile for the install's Wi-Fi (WPA2-PSK, PMF optional:
  NetworkManager's automatic choice of WPA3-SAE fails on WPA2/WPA3 mixed APs with the MacBook's Broadcom chip).
- On MacBooks the `macbook` Ansible role runs automatically (DMI product name): Broadcom Wi-Fi firmware, `mbpfan`,
  `tlp`, F1-F12 as function keys, the FaceTime HD camera (`facetimehd` driver via DKMS + firmware extracted from Apple's
  update), hibernation (`install/debian/hibernate.sh`: resumes from a swap partition >= RAM + 16 GB, else creates a
  swap file of that size, about 24 GB with 8 GB of RAM, leaving at least 5 GB of disk free; a smaller partition stays
  as ordinary swap, filled after zram and before the file, so the file keeps room for the image; earlyoom acts at 45%
  free swap; the Wi-Fi driver `brcmfmac` is unloaded around every suspend/hibernate by
  `/usr/lib/systemd/system-sleep/50-dotfiles-macbook`, which first waits for a driver that is still starting: otherwise
  resume hangs and Wi-Fi doesn't come back after suspend; a failed hibernation shows a notification that stays until
  dismissed), lid closed = suspend, then hibernate after 2 h on battery (plain suspend on AC; logind handles the lid,
  not LXQt), hibernate at 5% battery, charging stops at 80% (SMC key BCLM, via a patched `applesmc` built by DKMS:
  `battery-charge-limit.service` sets it at boot), three-finger drag restarted after every wake-up, a quieter
  `mbpfan` curve, a macOS-like touchpad (tap to click, natural scrolling, two-finger right-click: labwc's `rc.xml`),
  and the keyboard backlight (Fn+F5/F6 via `brightnessctl`, off after 60 s idle: swayidle runs
  `~/.local/bin/kbd-backlight-idle`).
- FaceTime camera in browsers/Meet: facetimehd reports its sizes as a range, which Chromium's camera code skips (also
  through PipeWire), so Brave/Chrome see no camera. Before a call run `camera-on` and pick "FaceTime HD (relay)": a
  v4l2loopback camera (`/dev/video10`, fixed 1280x720) fed by ffmpeg. `camera-off` afterwards (the LED goes off).
- The build asks for the swap partition size (default 16 GB). `hibernate.sh` resumes from it only if it is at least
  the target's RAM + 16 GB; a smaller one is ordinary swap, next to a `/swapfile` for the image.
- The `lxqt` Ansible role sets only specific keys in `~/.config/lxqt/*.conf` (LXQt rewrites those files, so chezmoi
  doesn't own them): system-wide dark mode (LXQt theme/palette, GTK, freedesktop color-scheme);
  Brave as default browser; Thunderbird for `mailto:` links;
  LibreOffice as default for office documents (Calibre claims .docx/.odt too), on its Qt6
  backend (`SAL_USE_VCLPLUGIN=qt6`: LXQt 2.x themes only Qt6, so the Qt5 backend stayed light) with Colibre Dark
  icons and a light page in the dark UI (Appearance "Light": documents' own black text and borders stay readable;
  `/usr/lib/libreoffice/share/registry/zz-dark.xcd`); kitty as terminal (Ctrl+Alt+T); panel quick launch and
  menu favorites (file manager, Brave, Thunderbird, kitty, Obsidian, DBeaver, Supersonic, ZapFast, as
  selected); panel widgets (`lxqt_panel_plugins`: Debian default minus mount and the X11-only tray/keyboard widgets,
  plus the CPU monitor). Qlipper, LXQt's clipboard history, doesn't start
  (`~/.config/autostart/lxqt-qlipper-autostart.desktop`).
- PDFs open in [zathura](https://pwmt.org/projects/zathura/), from the file manager (default for `application/pdf`,
  set by the `lxqt` role) and from nvim (`:e`, nvim-tree, the snacks picker).
  zathura (apt, `desktop` role; `~/.config/zathura/zathurarc`, chezmoi) fits the width, recolours pages to Catppuccin
  Mocha (Ctrl+R shows the original colours) and copies a selection to the clipboard. Keys: j/k, J/K (next/previous
  page), +/-, `/` to search, Tab for the outline, f to follow links.
- File manager bookmarks (pcmanfm-qt's side pane, GTK file dialogs): Documents, Downloads, Pictures and
  `~/Documents/Gitea`, each only if the folder exists (`~/.config/gtk-3.0/bookmarks`, chezmoi). One added in the GUI
  makes `chezmoi apply` ask: add it to the source too.
- Retina boot and login: GRUB console font at 36 px and console in Terminus 16x32 (macbook role); the SDDM greeter
  runs on Wayland inside weston's kiosk shell, 2x on Retina (`/etc/sddm/weston.ini`, labwc role). Locked out by a
  greeter that doesn't start: Ctrl+Alt+F2, log in, `sudo rm /etc/sddm.conf.d/10-wayland.conf`, then
  `sudo systemctl restart sddm`.
- Look (`boottheme` role, desktop machines), Catppuccin Mocha throughout:
  - GRUB: [AstronautGrub](https://github.com/Flava-Clown/AstronautGrub) (pinned; `boottheme_grub_variant` astronaut
    or astronaut_orange). Drawn for 1920x1080, so on Retina its fonts and rows are scaled ×1.6
    (`files/scale-grub-theme.py`) and JetBrains Mono is regenerated at those sizes.
  - Boot splash and SDDM login: AstronautGrub's astronaut image; the login is the
    [sddm-astronaut](https://github.com/Keyitdev/sddm-astronaut-theme) `black_hole` layout (GPL-3.0, pinned),
    recolored key by key in `Themes/astronaut.conf.user`.
  - Desktop wallpaper (lxqt role): `jellyfish` from
    [walls-catppuccin-mocha](https://github.com/orangci/walls-catppuccin-mocha), drawn by swaybg on every monitor
    (`~/.config/labwc/autostart`, image from the `~/.local/share/backgrounds/wallpaper` link). pcmanfm-qt stays the
    file manager, but its desktop is off (on Wayland it spread one image over all monitors and left the external one
    black), so there are no desktop icons: right-click on the desktop opens an app menu instead
    (`~/.config/labwc/menu.xml`, apps by category from labwc-menu-generator).
  - System monitor on the desktop: three Conky windows under all other windows. Right: CPU (per core, temperature, top
    apps) and memory (swap, top apps; the swap file shows only while it is in use). Left: disk and network I/O, the
    connected Wi-Fi network's name, GPU busy % and battery draw in watts. Middle: the to-do window, what's due by Today,
    Next Week, Later and Someday, read from `~/.local/share/calendars/`. Hide with `pkill conky`, restart with
    `conky-desktop`.
    The windows stay on the laptop panel: kanshi restarts Conky on every plug/unplug, and `conky-desktop` first moves
    the cursor to the panel (wlrctl), since labwc opens Conky on the monitor nearest the cursor.
    - **Where it comes from:** the release of
      [cwchen-twn/catopia-deskhud](https://git.chenantunez.com/cwchen-twn/catopia-deskhud) pinned in
      `run_after_38-deskhud`, which checks its SHA-256 and runs the release's `install.sh`. That writes
      `~/.local/share/deskhud/` and links `~/.local/bin/conky-desktop` and `~/.local/bin/deskhud-todo` (the to-do
      reader; `deskhud-todo --check` names a file it can't read) to it; this repo holds no monitor code. Script
      39 restarts it when the pin changes. Conky is upstream's AppImage through mise (Debian 13's 1.22 drew badly on
      Wayland).
    - **New version:** set `DESKHUD_VERSION` and `DESKHUD_SHA256` in script 38 together, by hand (the checksum is
      `sha256sum catopia-deskhud-X.Y.Z.tar.gz` of the release asset; Renovate would bump the version alone), then
      `chezmoi apply`.
    - **Rollback:** revert the change, delete `~/.local/share/deskhud`, `~/.local/bin/conky-desktop` and
      `~/.local/bin/deskhud-todo`, then `chezmoi apply --force` (without it chezmoi prompts about the files it removed).
    - **To-do lists:** `todo` (todoman, mise) adds and completes tasks; `todo new` adds to the phone's To-do list
      (`~/.config/todoman/config.py`). The user timer `vdirsyncer.timer` syncs the folder with the CalDAV server every
      five minutes (`vdirsyncer sync`, then `vdirsyncer metasync` for each list's name and colour), so tasks made on the
      phone show too. Config `~/.config/vdirsyncer/config`; the server's address and the login are in the age-encrypted
      `~/.config/vdirsyncer/caldav` (`url=`, `username=`, `password=` lines). On a new machine run `vdirsyncer discover`
      once, then `chezmoi apply` starts the timer (`run_after_38-vdirsyncer` says so until then); after an edit of its
      config, run `vdirsyncer discover tasks` again, or every sync fails. Make lists on the phone or the server, not
      with `mkdir`: only the server's lists come down (`"from b"`, tasks only), and one pushed up from here isn't a task
      list there.
  - Screen lock: swaylock on the login screen's astronaut background (`~/.local/bin/lock-screen`), run by swayidle
    after 10 min idle, before suspend/hibernate and on LXQt's Lock screen or Ctrl+Alt+L (`loginctl lock-session`).
    There is no password box: type the password and press Enter; the ring turns red on a wrong one.
  - None of this art has a license, so nothing is committed: images are fetched from pinned commits with sha256 checks
    and cropped to the screen in `/usr/local/share/backgrounds/dotfiles/`. Change one in `boottheme_images`
    (`ansible/roles/boottheme/defaults/main.yml`: name, url, sha256); drop an entry and that screen uses the login
    preset's own wallpaper. Preview the login without logging out:
    `sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/sddm-astronaut-theme`. More: gnome-look.org (GRUB
    Themes), store.kde.org (SDDM Login Themes, Qt6 only), r/unixporn.
- Wayland only (labwc role, #66): "LXQt (labwc)" on the login screen, the LXQt panel, desktop and apps on the
  [labwc](https://labwc.github.io) compositor (`/usr/local/bin/startlxqt-labwc`: Debian's lxqt-wayland-session plus
  the fcitx5 fix; on Debian 13, which lacks that package, our own start script). Nothing runs on X11 and the login
  screen lists no X11 session; the X server and xfwm4 stay installed only because sddm and the lxqt metapackage
  depend on them (removing them made apt pull in TigerVNC and 9wm). Xwayland runs X11-only apps. Each monitor gets
  its own scale, so a 1080p external screen is sharp at 1x next to the 2x panel: kanshi profiles in
  `~/.config/kanshi/config`, reapplied on plug/unplug. labwc's config is
  `~/.config/labwc/` (`rc.xml`: workspaces, touchpad, brightness/backlight/media/volume keys; `autostart`: fcitx5,
  kanshi, and swayidle for the keyboard backlight, the lock and screens off; `environment`). Screenshots
  (`~/.local/bin/screenshot`: grim, slurp, satty): Super+Shift+3 whole screen, +4 a region, +5 a region annotated in
  satty (also Screenshot in the app menu); Print / Shift+Print / Ctrl+Print on an external keyboard. Gestures
  press keys through `~/.local/bin/sendkey` (wtype). Title bars in Catppuccin (`themerc-override`).
  `clip-img FILE` puts an image on the clipboard as an image: Ctrl+V in Claude Code attaches it (screenshots are
  copied the same way). kitty takes dropped files and folders too (pastes the path).
- Notifications: Super+N turns the popups of every app off and on (`~/.local/bin/dnd`, LXQt's do-not-disturb), as do
  "Notifications On/Off" in the desktop's right-click menu and the app menu. What arrives meanwhile waits in the
  notification tray icon; one without a timeout (the failed-hibernation warning) shows once they are on again. An
  app's own sounds still play, and the volume keys show no level meanwhile. The tray menu's "Do Not Disturb" is the same
  setting, but its check mark doesn't follow Super+N (lxqt-notificationd 2.4).
- ZapFast (desktop app `zapfast`): a native WhatsApp client, ~220 MiB of RAM where a browser needs far more.
  Unofficial, so WhatsApp may restrict the account. The desktop role installs the newest release's .deb, and updates
  it whenever the playbook runs. Link it once: phone > Linked devices. Its message sounds: Settings > Notifications.
- fcitx5 (desktop app): US keyboard, Chewing and Spanish (Latin American layout, `keyboard-latam`)
  (`~/.config/fcitx5/profile`, chezmoi; stop fcitx5 before editing it by hand, it saves its profile on exit).
  Ctrl+Space toggles between US and the last one used, Shift_L switches temporarily; the tray menu picks Chewing or
  Spanish. CJK font: `fonts-noto-cjk`.
- Brave: fixed defaults are managed policies (`/etc/brave/policies/managed/dotfiles.json`: no
  Rewards/Wallet/VPN/News/Leo, no password manager, Bitwarden extension forced). Bookmarks, extensions and settings
  travel with Brave Sync; the profile directory is deliberately not in this repo.
- Three-finger drag (MacBooks): [linux-3-finger-drag](https://github.com/lmr97/linux-3-finger-drag), built by the
  macbook role into `~/.cargo/bin` (needs the rust runtime), run by the `three-finger-drag` systemd user unit. libinput
  can't do it natively; the program grabs the touchpad and mirrors everything else to a clone.
- `libinput-gestures` (desktop app, autostarted; `~/.config/libinput-gestures.conf`): 4 fingers left/right switch
  workspace, up shows the desktop, down opens the menu; pinch zooms (3 fingers are taken by the drag, as on macOS).
- Leave the Wi-Fi SSID empty to pick the network and type the passphrase on the target instead (the installer may then
  also ask to retry mounting the stick: answer Yes).

## Where things come from

| Source | Tools |
|---|---|
| apt (Ansible) | shell + base CLI, docker, tailscale, qemu, GUI apps, postgres, VPNs, CUDA |
| mise (`~/.config/mise/config.toml`) | node, pnpm, go, java, maven, gradle, kubectl, helm, kubectx, terraform, hcloud (Hetzner), wrangler (Cloudflare), lazygit, neovim, glab, tea, sops, age, rtk, ... |
| chezmoi script (`run_onchange_after_22-git`) | git, mise's conda build, as `/usr/bin/git` ([Git](#git)) |
| chezmoi script (`run_onchange_after_21-helm-plugins`) | the helm-diff plugin, pinned and signature-verified (Helm 4), bumped by Renovate |
| own installers | rustup (`~/.cargo`), bun (`~/.bun`), uv and claude (`~/.local/bin`) |
| Mason (nvim, `~/.local/share/nvim/mason/bin`) | every language server, plus tflint, actionlint, ansible-lint, shellcheck, ruff, prettier. Shared with Claude Code, never installed twice, except ansible-lint: this repo's gate runs apt's, with the Ansible that runs the playbook |

Rule: nothing is copied into `/usr/local/bin` or `/opt` by hand. Anything not covered above goes in `~/.local/bin`.

## Git

Git 2.54+ runs the hooks of the global config beside each repo's own, which the tag guard needs: an agent's push of a
tag is refused unless `AGENT_TAG_PUSH` names it (`~/.config/git/tag-push-guard.sh`; your own pushes are not touched).
`agents-doctor machine` reports an old git, another `/usr/bin/git` or a missing hook section.

`run_onchange_after_22-git` makes `/usr/bin/git` a link to mise's conda build, at the `conda:git` pin
of `mise.git.toml`, about 253 MB, root-owned under `/usr/local/lib/mise-git/<version>`. Apt's `git` stays installed and
unused (ansible-lint and gh depend on it), diverted to `/usr/bin/git.debian`.

- The conda build reads its own system config and CA bundle: `/etc/gitconfig` and a CA added to Debian's store are not
  seen.
- A version bump leaves the previous directory: `sudo rm -rf /usr/local/lib/mise-git/<old version>`.
- The pin is not in `mise.toml`: `mise install` would add a `git` shim ahead of `/usr/bin`, which fails wherever a
  `mise.toml` is untrusted or broken. Where git is older than 2.54, `make test/tag-push-guard` puts a copy in
  `~/.cache/dotfiles-git`.
- The script reruns only when its text or the pin changes. To run it again by hand:
  `chezmoi execute-template <"$(chezmoi source-path)/.chezmoiscripts/run_onchange_after_22-git.sh.tmpl" | bash`
- Undo: `sudo rm /usr/bin/git && sudo dpkg-divert --local --rename --remove /usr/bin/git`.

## Claude Code (extra `claude-code`)

One tool per job, all on the Team plan subscription with no API key. `run_onchange_after_40-claude.sh.tmpl`
installs the set listed in `home/.chezmoidata/claude.yaml`, uninstalls the ones replaced there, and warns about any
missing language server.

Several accounts: `chezmoi init` asks for extra profile names (kept in the machine's chezmoi data, not in this
repo); each gets `~/.claude-<name>`, which `run_after_39-claude-profiles` fills with symlinks to the shared
settings, `CLAUDE.md`, agents, hooks, skills, rules, plugins, projects, file-history and todos (a session resumed
under another account keeps its checkpoints). Credentials, `.claude.json` and `plans/` stay per account (Claude Code
writes a plan file unprompted only inside its own config dir, #316), and the claude script
registers the MCP servers in each. Run `claude-as <name>` and `/login` once;
`claude-as` lists the accounts and `claude-as --default <name|main>` sets the one fish shells use (a universal
`CLAUDE_CONFIG_DIR`, picked up by open shells too).
IDE extensions and the desktop app ignore `CLAUDE_CONFIG_DIR` and keep using the main account.

| Job | Tool | Where |
|---|---|---|
| Code structure (graph) | codebase-memory-mcp + its hooks and 3 agents | mise, `dot_claude/settings.json`, `dot_claude/agents/` |
| Symbol lookup (LSP) | `mason-lsp`: Claude's LSP tool on nvim's Mason servers | `claude-plugins/mason-lsp` (local marketplace `cwchen-local`) |
| Library docs | context7 (hosted MCP, API key) | registered by the claude script (MCP keys below) |
| Frontend design | frontend-design | plugin |
| Specs | OpenSpec (`openspec init` per repo, `/openspec-*` skills) | mise (npm) |
| New project (repo from the Gitea `project-template`, clone, `make init`, Claude on `/kickoff`; or `--no-claude` from the session that talked through the idea, which continues kickoff itself) | `new-project` script + `kickoff` skill | `dot_local/bin/`, `dot_config/agents/skills/` |
| Stage handoff (the next stage's issue as its brief, then `claude-next <repo> <issue>` finds the checkout by its origin URL under `CLAUDE_NEXT_ROOT`, Gitea or GitLab, and opens the session in a tmux window) | `handoff` skill + `claude-next` script | `dot_config/agents/skills/`, `dot_local/bin/` |
| Drift report (`agents-doctor [repo...]`: per repo, what drifted from `home/dot_config/agents/standard.md`, each finding with its rule ID, what, why, fix and `[new]` since the last run. It reads origin's default branch (`ls-remote`, fetch, `git show`), not the working tree; a repo's level (`full`, `light`, `none`) comes from the encrypted `levels.tsv`, then the Git profile's `standard:`, and `waive:` lines excuse a rule with a reason. Profile keys, auto-merge classes, shared skills and contract targets are read from `profile.md`, the skills folder and `Makefile.base`. `--offline` reads the last fetch, `-v` shows ok and waived lines, `--digest` prints only repos on the personal Gitea and counts the rest by level; read-only, it never runs make; roots in `AGENTS_DOCTOR_ROOT`; tests: `make test/agents-doctor`) | `agents-doctor` script, `standard.md` | `dot_local/bin/`, `dot_config/agents/` |
| This machine (`agents-doctor machine`: each script chezmoi manages in `~/.local/bin` is the first of its name on PATH, git is 2.54+, `/usr/bin/git` is mise's and the tag guard is configured; it judges the PATH of the session that runs it, so it is not a `run_after_` script) | `agents-doctor` script | `dot_local/bin/` |
| PRD, flows, sitemap, HTML mockups | `product-docs` skill | `dot_config/agents/skills/` |
| LaTeX (`tectonic file.tex`: XeTeX, fetches only the packages a document uses; texlab for `.tex` in nvim and Claude) | Tectonic, texlab | mise (GitHub release), Mason |
| Mermaid syntax check (`mermaid-check file.md...`: `mermaid.parse()` on every block in headless Brave; the `mermaid` package is pinned, no Puppeteer, no Chromium download) | `mermaid-check` script | `dot_local/bin/`, mise (npm) |
| Git (issue → branch in its own worktree → draft PR → fast-forward merge, on tea, glab or gh) | `git-flow` skill + the repo's `## Git profile`; hooks deny edits in a main checkout and plans without a `Merge:` line; a git pre-push hook refuses an agent's tag push nobody asked for ([Git](#git)); `harness-log.sh` logs the harness's own use to `~/.local/state/claude-harness/` (local only) | `dot_config/agents/skills/`, `dot_claude/hooks/` |
| Task interface (`make help`, `make audit` = the gate) | `makefile` skill | `dot_config/agents/skills/` |
| Review | built-in `/code-review`, plus pr-review-toolkit | plugin |
| Security | built-in `/security-review`, plus security-guidance (patterns + Sonnet commit review; per-turn review off) | plugin, `env` in settings |
| Implementation | `implementer` agent (Sonnet): the approved plan from the issue body, in the issue's worktree; commits, never pushes | `dot_claude/agents/` |
| Tests | `test-runner` agent (Haiku, `make audit`) | `dot_claude/agents/` |
| E2E | `e2e-tester` agent (Playwright MCP, scoped to the agent, drives the installed Brave) | `dot_claude/agents/`, mise (npm) |
| UI mockups | local HTML reviewed live in your browser; headless Brave screenshots are Claude's own layout check; Artifact only on request | `product-docs` skill |
| Web performance | `perf-auditor` agent (chrome-devtools-mcp, scoped; uses Brave where installed) | `dot_claude/agents/`, mise (npm) |
| Infra review | `infra-reviewer` agent (read-only plan, diff, lint) | `dot_claude/agents/` |
| Cloudflare | cloudflare plugin (skills) + its MCP server, by API token | plugin; server registered by the claude script |

- **Browsers:** every browser tool drives the installed Brave, so nothing downloads a second Chromium. A machine
  without Brave gets Playwright's Chromium for e2e-tester from the script, and perf-auditor there needs Chrome.
- **Agent-scoped MCP servers** start only when their agent runs, so they cost nothing while idle. The main
  session runs Opus; the agents run Sonnet or Haiku, because subagents draw on the same usage limits
  (`infra-reviewer` at `high` effort, since it is a safety gate). The `codebase-memory*` agents set no
  model and `/code-review` takes none, so both run on the main session's model: a review's level is chosen on purpose
  (git-flow `references/review-range.md`).
- **Language servers are installed by `chezmoi apply`**: `run_onchange_after_35-nvim-mason.sh` reruns whenever the
  nvim config changes, installs every Mason package the config declares (headless, `cwchen.util.mason_sync`), and
  repairs half-finished installs. Run it by hand in nvim with `:lua require("cwchen.util.mason_sync").run()`.
- **MCP keys (context7, cloudflare):** authenticated on every machine by API key, not OAuth. OAuth logins can't be
  copied between machines, because their refresh tokens rotate. Once per key, on any machine:
  `claude-mcp-key context7` (free key: context7.com/dashboard) and `claude-mcp-key cloudflare` (API token:
  dash.cloudflare.com -> My Profile -> API Tokens; scope it narrowly, no client-IP filter). That reads the key
  hidden, stores it age-encrypted in this repo, and applies; then commit the new `encrypted_*.age` through git-flow.
  `claude-mcp-headers` sends it as `Authorization: Bearer` (Claude's `headersHelper`), so the key never lands in
  `~/.claude.json`. Our user-scope `cloudflare` outranks the cloudflare plugin's own copy, and the plugin's skills
  stay. `chezmoi apply` reminds you about missing keys (`run_after_41`).
- **No "install <lang>-lsp plugin?" prompts:** Claude Code offers an official LSP plugin whenever its server binary is
  on PATH, and Mason puts them there. mason-lsp already serves those languages, so the claude script turns the
  suggestions off (`lspRecommendationDisabled`), and the Mason sync uninstalls servers the nvim config no longer
  declares.
- **Adding a language server:** add the Mason package to the nvim config (a LazyVim `lang.*` extra, or `servers` /
  `ensure_installed` in `nvim/lua/cwchen/plugins/editor.lua`), then add one entry to
  `claude-plugins/mason-lsp/.claude-plugin/plugin.json`.
  Claude maps servers by file extension, so `.yaml` always goes to yaml-language-server, and helm_ls and ansiblels
  run in nvim only.
- **Not installed on purpose:**
  - Serena, GitNexus, other code graphs (they duplicate the graph and LSP);
  - document-skills and example-skills (they duplicate the Team plan's skills and frontend-design);
  - the official `*-lsp` plugins (they need their own server binaries);
  - the terraform and kubernetes MCP servers (the CLIs are enough).

## Performance (8 GB machines)

- Memory: zram swap (zstd, as big as RAM up to 8 GB, priority over the disk swap; a new size applies at the next
  reboot), `vm.swappiness=180`, `vm.watermark_scale_factor=125` (reclaim starts earlier, so apps stall less), and
  `earlyoom` (kills the heaviest browser tab before the machine freezes; avoids labwc/SDDM/the session, and on a
  dev-server the container runtimes). Check: `zramctl`, `systemctl status earlyoom`; `mem-stat` shows all of it, and
  what the swap partition and swapfile hold.
- `/tmp` is in RAM on Debian (tmpfs): files untouched for 3 days are deleted, daily by the wall clock (`/var/tmp`:
  30 days). Check: `systemctl list-timers systemd-tmpfiles-clean.timer`.
- Memory history: `sysstat` samples every 10 minutes and keeps 35 days. `sar -r` (memory), `-S` (swap space), `-W`
  (swapping), `-B` (paging); a past day with `-f /var/log/sysstat/saYYYYMMDD`.
- On demand instead of at boot (a dev-server starts Docker and PostgreSQL at boot): Docker (`docker.socket`: the first
  `docker` command starts it; containers don't auto-start at boot), VPNs (see [VPNs](#vpns); NordVPN's socket unit can't
  start it lazily), PostgreSQL (`pgstart` / `pgstop`). ModemManager, cups-browsed and NetworkManager-wait-online are
  off; printing still works through `cups.socket`.
- Brave: Memory Saver on (balanced), no background mode, Dark Reader installed by policy (`brave://policy`).
- MacBook: turbo boost only on AC (`/etc/tlp.d/50-dotfiles.conf`).

## Tool updates

Stability first: one reviewed batch a month, not a stream of PRs.

| What | How it moves |
|---|---|
| This repo's pins: `mise.toml` (the gate's tools), `mise.git.toml` (git), pre-commit revs, CI actions, mise itself, `rtk` and the neovim minor in the global mise config | **Renovate**, preset `renovate-config:stable` (`renovate.json`): one grouped PR "monthly tool updates" on the 1st, releases at least 14 days old; majors only after a tick on the Dependency Dashboard issue; nothing merges itself |
| The CI image (`dotfiles-ci`, `ci/Dockerfile`) | A `vX.Y.Z` tag builds it, then Renovate opens a PR for `ci.yaml` at its next run; when to tag: `CLAUDE.md`, "The CI image" |
| `latest` entries in `~/.config/mise/config.toml` | `mise up` on each machine |
| nvim plugins (`lazy-lock.json`) and Mason's packages | `make nvim/update` (Lazy sync, Mason upgrade, `lazy-lock.json` copied back here). Renovate can't read them; its monthly PR is the reminder |
| apt packages | below |

Everything Renovate needs lives in `cwchen-twn/renovate-config`: the presets, the pinned Renovate version and the runner
(daily; it autodiscovers every `cwchen-twn` repo with a `renovate.json`). Apps and infra (rigel-ledger, hcloud, projects
from `project-template`) use the weekly `renovate-config:fast` preset instead, where patch bumps of mise and CI version
pins merge themselves on green CI.

## OS updates (Debian)

- **Security updates install themselves; on a laptop or desktop the reboot is yours.** `unattended-upgrades` runs daily,
  Debian security only (Ansible base role, `/etc/apt/apt.conf.d/51unattended-upgrades-local`): a laptop only on AC
  power, and neither reboots by itself. A dev-server reboots at 04:30 when an update needs it. When a newer kernel or a
  library waits for a reboot, `reboot-needed` says so: in yellow when a fish shell starts, and as a red "Reboot" line on
  the desktop monitor. Log: `/var/log/unattended-upgrades/`.
- Everything else (point releases, Brave, Docker and other third-party repos): `sudo apt update && sudo apt upgrade`.
- **Release upgrades (Debian 13 trixie -> 14 forky) are manual.** The sources name the codename, not `stable`, so a new
  release changes nothing by itself. Wait for the x.1 point release, read the release notes, then
  `debian-release-upgrade --dry-run` and `debian-release-upgrade`. It refuses until the release is out and the
  machine is ready (AC power, free space, no broken or held packages). Then it backs up and switches the Debian
  sources, runs `upgrade --without-new-pkgs` and `full-upgrade`, and finishes with `chezmoi apply`. The Ansible
  playbook reruns whenever the OS codename changes, so Docker, Tailscale, PostgreSQL and the other repos follow.
- **Debian testing before the release** (#57): `debian-release-upgrade --testing` moves to the next codename while it
  is still testing, so the machine becomes the new stable at release. It adds apt-listbugs and apt-listchanges and
  keeps the running kernel as the boot fallback (out-of-tree drivers such as facetimehd). On testing,
  unattended-upgrades installs only security fixes; the rest is `sudo apt update && sudo apt full-upgrade`, reading
  what it removes. Docker has no repo for an unreleased Debian, so its newest stable one (trixie) is used.
  - **A package with "no available installation candidate" may be pinned by apt-listbugs** (#217). Without a
    terminal (`chezmoi apply` runs Ansible) it doesn't ask: it pins each package with a release-critical bug at
    priority -30000 and aborts the whole apt install, so unrelated packages in the same task fail too. An interactive
    apt run can pin one as well. The sign: `apt-cache policy <pkg>` shows -30000. The pins are in
    `/etc/apt/preferences.d/apt-listbugs`, one stanza per package with the bug number and title. The daily
    `apt-listbugs.timer` removes a pin once the bug is fixed; or read the bug and delete the stanza (an FTBFS bug
    doesn't affect the binary already built).
- The hcloud server is different: it reboots itself at 04:00 when a patch needs it (see that repo's `host/CLAUDE.md`).

## What this repo manages, and how to list it

| What | Command |
|---|---|
| mise tools and versions | `mise ls --current`; missing: `mise ls --missing`; updates: `mise outdated`, `mise up` |
| files deployed by chezmoi | `chezmoi managed`; drift: `chezmoi status`, `chezmoi diff` |
| this machine's selections | `chezmoi data \| jq '{device,role,gui,hidpi,devops,runtimes,desktop,extras}'` (change: `devices.yaml`, or `chezmoi init --prompt` on an unlisted machine) |
| apt packages | `ansible/roles/*/tasks/main.yml`: base (core + monitoring), desktop (`apt_map`), devops, runtimes, macbook, vpn, nvidia, postgres; `ansible-playbook ansible/setup.yml --list-tasks` |
| what apt installed by hand | `apt-mark showmanual` |
| Claude Code plugins / MCP | `claude plugin list`, `claude mcp list` |
| Neovim plugins / LSP tools | `:Lazy`, `:Mason` (lockfile: `~/.config/nvim/lazy-lock.json`) |
| keyboard shortcuts | `keys` or Super+/ (cheat sheet generated from the live config: desktop, terminal, Neovim, PDF viewer; [details](home/dot_config/nvim/README.md)). Neovim: `nvim-keys`, `:Cheatsheet`, or press Space and wait |

## Secrets

The repo is public. Secrets are never committed in plain text:

- Whole files (e.g. `~/.ssh/config.d/work`) are age-encrypted chezmoi files (`encrypted_*.age`).
- The age identity lives in the personal Vaultwarden (`vw.chenantunez.com`, item `chezmoi-age-key`). It is fetched once
  to `~/.config/chezmoi/key.txt`; use `bwp` (fish function) for the personal vault.
- The SOPS age key for the infra repo (hcloud: k3s Secrets, Terraform/CLI secrets, `RESTIC_PASSWORD`) is a chezmoi
  encrypted file, `~/.config/sops/age/keys.txt`, on machines with the `terraform` or `kubernetes` devops group. mise
  uses it for project `[env]` SOPS files (`sops.age_key_file`), so inside hcloud the CLIs and Terraform are
  authenticated. **This makes the chezmoi key a master key for the infra too. Keep an offline copy of it, outside
  Vaultwarden: Vaultwarden runs in the cluster that these secrets restore.**
- Project tool versions belong in the project's `mise.toml` (hcloud pins terraform/helm to its CI versions); the
  global config here is `latest`.
- Work hosts: `ssh-fleet` runs one step on every host of the encrypted SSH config. `keys` installs this machine's key,
  `ufw --from <source>` opens the PostgreSQL port, `check` tests the logins. The first two only print the plan without
  `--apply`; `ssh-fleet --help` explains what `--from` lets in.
- SSH private keys are per machine and never synced. Each new key is registered with GitHub, GitLab and Gitea.
- Git HTTPS credentials come from `gh`, `glab` and `tea` credential helpers, not from `~/.git-credentials`.
- `make init` installs the git hooks. On commit: gitleaks on staged changes, then `make lint` (which includes the
  internal-IP and work-domain check, `scripts/check-public.sh`). On push: the gate, `make audit`.

## Printing, scanning and Bluetooth (Linux desktops)

Driverless: any printer that speaks IPP Everywhere / AirPrint (almost every network printer since ~2013) works
without a vendor driver; the same goes for its scanner (eSCL, via `sane-airscan`).

```sh
printers                     # printers on this network, sorted by name: model, host, color, duplex, scan, added?
printer-add 2 --default      # add #2 from that list (queue named after the model); no sudo (lpadmin group)
lp FILE                      # or any app's print dialog; lpstat -p shows queues
printer-rm 2                 # remove #2's queue (or printer-rm QUEUE; no argument lists the queues)
simple-scan                  # scan (scanimage -L lists scanners)
```

Queues point at the printer's `.local` name, so they survive DHCP changes. `cups-browsed` stays off: it would add
every printer on every network you join.

Bluetooth: `bluez` + `blueman` (tray icon, "Bluetooth Manager") + `pulseaudio-module-bluetooth` for headphones.
`bt-pair` scans classic Bluetooth only (12 s, almost no CPU, unlike Bluetooth Manager's search in a crowded room) and
lists what it hears; `bt-pair N` (or a name/address) pairs, trusts, connects and switches the sound to it. Headphones
must be in pairing mode, not just on; ignore `LE_<name>` entries (Fast Pair beacons, no audio).
Calls: headphones switch to the headset profile (HFP: mic on, phone-call quality) whenever an app records, e.g.
joining a Meet, and back to A2DP music quality afterwards (`~/.config/pulse/default.pa`, `auto_switch=2`). For better
voice quality, pick the MacBook's mic in the meeting instead and the headphones stay in A2DP. Pick the output in
the panel volume menu / `pavucontrol` (profile A2DP for music, HSP/HFP when you need the mic).

## Mail (Thunderbird)

- **Thunderbird** (desktop app `thunderbird`): every account in one unified inbox, dark, with its signature.
  chezmoi deploys the `dotfiles` profile (`~/.thunderbird/dotfiles`).
- **Accounts** and signatures live in the age-encrypted `user.js` of that profile. Thunderbird applies it at every
  start, so what is changed in the app reverts at the next one, a new account included, unless it is saved first:
  change it in the app, quit Thunderbird, run `thunderbird-save`, and commit the encrypted file through git-flow
  (`thunderbird-save --source <worktree>/home` writes it straight into the issue's worktree). The other settings:
  `chezmoi edit --apply ~/.thunderbird/dotfiles/user.js`. The folder view is only seeded (`xulstore.json`), so that
  one can be changed in the app.
- **On a new machine:** put the age key in place first, then start Thunderbird and sign in once per account: in the
  browser for providers with OAuth, else with the password (an app password with 2FA on). Tokens and passwords stay on
  the machine.
- **Old mail:** the last 90 days are downloaded for offline use; older messages load when opened.
- **Version:** the ESR, from Debian's security updates. On Debian testing it comes from trixie-security, pinned for this
  package only: testing gets security releases late (153.9 was blocked while testing stayed on 153.7), and its build
  depends on `rnp`, flagged for removal over security bugs. A drop-in on `apt-daily-upgrade.service` upgrades it daily
  (on a laptop, on AC power only); trixie-security is not an unattended-upgrades origin, because that would also move
  dbus and WebKit to trixie's builds. The release channel is only needed for Microsoft Graph (154+).
- **Existing machine:** add `thunderbird` to `desktop` in its `devices.yaml` entry and run `chezmoi apply --init` (an
  unlisted machine: `~/.config/chezmoi/chezmoi.toml`). Other profiles are kept, and Thunderbird opens the `dotfiles`
  one; `thunderbird -P` picks another.

## Music (Navidrome)

- **Supersonic** (desktop app `supersonic`): a native Navidrome/Subsonic player, Go + libmpv, a few % CPU where the
  Navidrome web UI in a Brave tab took most of a core. From the Supersonic GitHub release via mise, libmpv2 and
  playerctl from apt, menu entry + panel favorite. Log in to the server once in the app (the password goes to the
  keyring, never to the repo).
- **Opus streaming:** `~/.config/supersonic/config.toml` is a chezmoi *modify* template that only enforces
  `[Transcoding]`: Opus at 192 kbps, transcoded by Navidrome on the server, about 5x less Wi-Fi traffic than the raw
  FLAC. Raw files again: `RequestTranscode = false` in `home/dot_config/supersonic/modify_config.toml`.
- **Media keys:** Fn+F7 / Fn+F8 / Fn+F9 = previous / play-pause / next for whichever player is active (MPRIS via
  playerctl: Supersonic, Brave, ...). The F-row is function keys on the MacBook, hence Fn.
- **Volume keys:** Fn+F10 / F11 / F12 = mute / down / up on the *current default output* (`~/.local/bin/vol`, 5% steps,
  max 100%, with a popup naming the device), bound in labwc's `rc.xml`. `media-check` verifies all six keys.
- **Volume icon:** `pasystray` in the tray instead of the panel's volume widget (removed: it controls one fixed
  device). Its icon follows the default output; scroll = volume, middle-click = mute, left-click = pick the output
  or input and move an app's sound to another device. Same 100% cap and 5% steps as the keys
  (`~/.config/autostart/pasystray.desktop`).
- **YouTube (Brave) on Intel graphics:** hardware video decoding needs two things on this 2015 MacBook Pro
  (Broadwell / Iris 6100), both set up by the desktop role:
  1. **enhanced-h264ify** (Brave policy): YouTube sends H.264 (up to 1080p). Broadwell decodes H.264 and VP8 in
     hardware but not the VP9/AV1 YouTube prefers.
  2. **`intel-media-va-driver-non-free`**: Chromium's VA-API decoder needs the driver's video post-processing
     (`VAEntrypointVideoProc`). Debian's free build leaves those GPU kernels out (7 entrypoints instead of 20), so
     every video fell back to CPU decoding (`FFmpegVideoDecoder`, renderer ~120% of a core for 1080p60) while
     `brave://gpu` still said "Hardware accelerated".

  On X11 (until #66) a third part was needed, Vulkan compositing (`--enable-features=Vulkan,DefaultANGLEVulkan,
  VulkanFromANGLE`): Chromium couldn't pass decoded frames zero-copy there (that needs EGL, blocked for Intel on X11)
  and its OpenGL conversion showed coloured squares. On Wayland Brave has EGL: `VaapiVideoDecoder` with hardware
  decoding and no extra flags (`media-check --decode`). Sources from that hunt: the i965 fork's
  [Chromium artefacts issue](https://github.com/irql-notlessorequal/intel-vaapi-driver/issues/26) and
  [known issues](https://github.com/irql-notlessorequal/intel-vaapi-driver/issues/12), the
  [Arch forum VA-API thread](https://bbs.archlinux.org/viewtopic.php?id=244031&p=45).
- **Brave CPU:** with the above, video and page raster run on the GPU; what stays is page
  JavaScript on each tab's main thread. Brave's task manager (Shift+Esc) or `cpu-stat` shows which tab. Dark Reader
  is gone for that reason (it restyles from a script in every tab on each DOM change); pages are darkened natively
  by Blink's `WebContentsForceDark` flag, set on every machine through the same launchers.
- **`brave-decode-test`** is the real proof: it plays a 1080p60 H.264 clip in a throwaway Brave (temporary profile,
  DevTools) and reports the decoder Chromium actually used, its media log and the CPU per process type.
- **mpv for long videos:** `yt URL` (or `yt` with a link on the clipboard) plays it in mpv, H.264 up to 1080p with
  VA-API (`~/.config/mpv/mpv.conf`). yt-dlp comes from mise, kept current with `mise up` (YouTube breaks old
  versions within weeks); Debian's is removed and pinned out.
- **`media-check`** lists every decision above against the running system (✔ / ✘ with a hint / – n/a), including
  the VA-API post-processing Brave needs, and `media-check --decode` runs `brave-decode-test`: the quick
  way to notice when Brave, PulseAudio or the OS changed something. The expected values sit at the top of the script.
- **`cpu-stat [SECONDS] [N]`** shows where the CPU goes right now: per app in % of one core over a few seconds
  (Brave split into renderer / gpu / network / ...), total busy %, Wi-Fi interrupts/s and the battery draw.
- **Bluetooth codec:** PulseAudio picks LDAC for headphones that offer it, about half a core to encode on a 2015
  dual-core. The `bt-codec` user service switches them to SBC XQ 552 kbps whenever they connect or come back from a
  call (`journalctl --user -u bt-codec` shows each switch); `BT_CODEC=` in the unit keeps PulseAudio's choice.
  Under PipeWire (Debian 14 desktops) WirePlumber picks the codec instead, from SBC XQ and SBC only
  (`~/.config/wireplumber/wireplumber.conf.d/51-bluez-codecs.conf`); bt-codec then stays off, PulseAudio's units
  are masked so it can't take the socket back, and Bluetooth audio comes from `libspa-0.2-bluetooth`.

## Kubernetes access

Each cluster has a `cwchen-admin` ServiceAccount (kube-system) bound to `cluster-admin`, with a manually created
token Secret: it never expires and is revoked by deleting the Secret or the binding. No copied
`admin.conf`/`k3s.yaml` certs (one-year expiry, shared identity, can't be revoked); those stay on the control nodes as
break-glass.

- `KUBECONFIG=~/.kube/config:~/.kube/clusters.yaml`. `clusters.yaml` is age-encrypted in chezmoi (clusters, CA, tokens);
  `~/.kube/config` is unmanaged and only holds current-context (kubectx writes there), so `chezmoi diff` stays clean.
- New cluster or rotation: `kube-admin-sa <context>` (applies the SA/Secret/binding using the context's current
  credentials and writes the token user into `clusters.yaml`), then `chezmoi add --encrypt ~/.kube/clusters.yaml`.
- Revoke: `kubectl -n kube-system delete secret cwchen-admin-token`.
- Reaching the API servers: the work clusters over the HIS VPN (`hisvpn`), the personal one over Tailscale only.

## VPNs

All on demand (nothing connects at boot); profiles are age-encrypted in chezmoi and installed root-only to `/etc` by
`run_onchange_after_55-vpn-configs` for the distro's systemd template units.

| VPN | Client (extra) | Start / stop | Unit |
|---|---|---|---|
| HIS | OpenVPN 2.x (`openvpn`) | `hisvpn` / `hisvpnstop` | `openvpn-client@dgtic` (`/etc/openvpn/client/dgtic.{conf,auth}`) |
| MITIC | openfortivpn (`openfortivpn`) | `miticvpn` / `miticvpnstop` | `openfortivpn@mitic` (`/etc/openfortivpn/mitic.conf`) |
| NordVPN | nordvpn (`nordvpn`) | `nordvpnstart` / `nordvpnstop`, then `nordvpn connect` | `nordvpnd` |

`vpns` shows the state of each (plus Tailscale). OpenVPN 2.x rather than OpenVPN 3: it reads the saved login file,
handles the HIS server's CBC + comp-lzo, and runs as a plain systemd unit.

DNS on HIS: the profile ignores the DNS the server pushes and sends every lookup to our own DNS server (set in
the encrypted profile; it forwards the rest upstream) via systemd-resolved, so private names are added there. The vpn
role makes `/etc/resolv.conf` the resolved stub (Tailscale then plugs MagicDNS into resolved instead of overwriting
the file). Check with `resolvectl status tun0`.

## DBeaver

When `dbeaver` is selected, chezmoi ships the connections (`workspace6/General/.dbeaver/`): `data-sources.json`
(connections, folders, SSH network profiles) and `credentials-config.json` (saved passwords; DBeaver's own encryption
uses a public key, so it's age-encrypted here like plaintext), plus a few default preferences (`create_`: written once,
then DBeaver owns them). SQL scripts stay local.

- SSH tunnels log in with a password, or with **Agent** auth (the machine's ssh-agent key), never a key path, so the
  files stay identical across machines. A new machine's public key must be added to those bastions once.
- DBeaver rewrites these files itself. After changing connections: `chezmoi re-add`, commit, push; elsewhere
  `chezmoi update` (with DBeaver closed). If both sides changed, re-add first, or `chezmoi apply` asks before
  overwriting.

## Daily use

```sh
chezmoi edit ~/.config/fish/config.fish   # edit source, apply on save with --apply
chezmoi re-add                             # pull changes made directly in $HOME back into the source
chezmoi diff && chezmoi apply
mise up                                    # upgrade tools
chezmoi cd && git commit -am "..." && git push
```

## Layout

```text
home/       chezmoi source state (.chezmoiroot)
devices.yaml  each listed machine's setup, matched by its DMI product name
ansible/    playbook + roles run by home/.chezmoiscripts/run_onchange_after_10-ansible.sh.tmpl
install/    unattended OS installers (Debian preseed ISO)
claude-plugins/  local Claude Code marketplace (mason-lsp), added by the claude script
Makefile    the task interface (`make help`); `make audit` is the gate run before a push and by CI
mise.toml   pinned versions of the gate's linters (not deployed: the machines' tools are in home/dot_config/mise)
mise.git.toml  the git pin, apart so mise makes no git shim (see Git)
scripts/    helpers the Makefile calls (template rendering, shell file discovery, public-repo, skill-snippet, budget, and citation checks of the agent config and definitions)
ci/         chezmoi fixture config for CI (every option selected, placeholder identity) and the CI image's Dockerfile
.gitea/     Gitea Actions: make audit on every PR and on main; the CI image, pushed on a vX.Y.Z tag
```

### Agent config layers

What the agents read, from always loaded to loaded on demand. Each layer has a size budget that `make lint` checks
(`scripts/check-budgets.sh`; the mutation tests are in `make test`):

| Layer | Where | Loaded | Budget |
|---|---|---|---|
| `AGENTS.md` | `home/dot_config/agents/AGENTS.md` | every session | 10 KB |
| Path-scoped rules | `home/dot_config/agents/rules/*.md`, linked to `~/.claude/rules` | when a file matching the rule's `paths:` is read or edited | 4 KB each |
| Skills | `home/dot_config/agents/skills/<name>/SKILL.md` and its `references/` | when the skill triggers | 12 KB per SKILL.md |
| Agent definitions | `home/dot_claude/agents/` | when the subagent runs | 8 KB each |
| Repo `CLAUDE.md` | each repo | sessions in that repo | 12 KB, warning |

A lesson goes in the first layer that fits (git-flow's "Pick the lessons" step has the same ladder):

1. A check can enforce it (lint, hook, test, template): do that.
2. It concerns one repo or stack: the repo's `CLAUDE.md` or `.claude/rules`.
3. It concerns one file type: a path-scoped rule.
4. It concerns one workflow step or subagent: that skill or agent file.
5. It is a new principle for every session: one line in `AGENTS.md`. A new instance of an existing principle only
   adds an example to that principle's reference.

A lesson that lands in a skill's reference also updates that skill's routing: the `SKILL.md` row or line that points
to the reference, and the skill's `description`, name the lesson's case. They decide whether an agent ever opens the
reference. Example: in #286 the doc-rewriting rule went into the checks skill's `references/fail-loud.md`, but its
`SKILL.md` table row and description didn't cover it until `/code-review` caught it (a5a2db0).

Only Claude Code reads `~/.claude/rules`. `home/dot_config/agents/RULES.md` (deployed beside `AGENTS.md`) names each
rule file with its `paths:` patterns, so another agent can tell which rule to read before it edits a file. `make lint`
checks it against the rules' frontmatter (`scripts/check-rules-index.sh`: a missing or stale section, a pattern in one
place only, or a line it can't read fails; the mutation tests are in `make test`). An index never goes inside
`rules/`: Claude Code loads every `.md` there.

Later: when a second agent is adopted, first probe what it loads (instruction file, skills, size limits). Then generate
its instruction file from the same sources with a chezmoi template: `AGENTS.md` plus `RULES.md`, or plus all the rule
files for an agent with a large context. The generator isn't built yet.

### Checks

`make init` once per clone, then `make lint` runs on every commit (pre-commit hook) and `make audit` before every push
(pre-push hook) and on every PR (Gitea Actions). `make tidy` fixes formatting. Templates are rendered with
`ci/chezmoi.toml`.
