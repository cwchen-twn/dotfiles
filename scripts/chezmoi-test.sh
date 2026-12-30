#!/bin/sh
# Build the whole source state for a fresh machine with every option selected (ci/chezmoi.toml) and apply it
# as a dry run into an empty directory. Catches broken templates, .chezmoiignore and attribute mistakes.
# Encrypted files (no key in CI), externals (network) and scripts (never run here) are left out.
# Also renders home/.chezmoi.toml.tmpl with fixed prompt answers (valid and invalid Claude profile names), and as
# macOS, Ubuntu and arm64, which it refuses. Then devices.yaml (#499): each listed device, unlisted machines, every
# mistake the config template refuses, and the check that stops on a chezmoi.toml that lags behind.
set -eu

# The pre-push hook exports GIT_DIR and friends: left set, the `git init` of the scratch copy below would re-initialise
# the real repository (from a linked worktree it can write core.bare=true to its shared config). Drop them, and the
# user's config, before the first git or chezmoi call.
# shellcheck disable=SC2046 # one variable name per word
unset $(env | sed -n 's/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p')
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

dest=$(mktemp -d)
log=$(mktemp)
cfg=$(mktemp -d) # a directory: chezmoi picks the config format from the file's extension
empty_toml=$cfg/empty.toml
out=$cfg/chezmoi.toml
# an unlisted machine, whichever machine runs the test
printf '[data]\ndmiProduct = "ci"\n' >"$empty_toml"
trap 'rm -rf "$dest" "$log" "$cfg"' EXIT
mkdir -p build
status=0
chezmoi --source home --config ci/chezmoi.toml --persistent-state build/chezmoistate.boltdb \
    --destination "$dest" --no-tty \
    apply --dry-run --exclude encrypted,externals,scripts >"$log" 2>&1 || status=$?
# the fixture is not generated from .chezmoi.toml.tmpl, so chezmoi always warns about that: drop the line
grep -v 'config file template has changed' "$log" >&2 || true

# The config template only prompts, so the apply above never renders it. Prompt keys are the prompt text and the
# flag value is CSV (the profile prompt has a comma, so it is quoted). A *.toml with only dmiProduct stands in for the
# config.
prompt='Extra Claude Code profiles (comma-separated names, empty for none)'
render_config() { # <profiles> [chezmoi flag ...]
    profiles=$1
    shift
    chezmoi execute-template --init --source home --config "$empty_toml" \
        --persistent-state build/chezmoistate.boltdb \
        --promptString "\"$prompt=$profiles\"" --promptMultichoice "Extras=claude-code" "$@" \
        <home/.chezmoi.toml.tmpl >"$out" 2>"$log"
}
if render_config work; then
    if ! chezmoi --source home --config "$out" --persistent-state build/chezmoistate.boltdb data --format json 2>&1 | tr -d ' \n' \
        | grep -qF '"claudeProfiles":["work"]'; then
        echo 'chezmoi.toml.tmpl: output does not parse or claudeProfiles is not ["work"]' >&2
        status=1
    fi
else
    cat "$log" >&2
    echo 'chezmoi.toml.tmpl: render failed with a valid profile name' >&2
    status=1
fi
for bad in main 'a b'; do
    if render_config "$bad"; then
        echo "chezmoi.toml.tmpl: profile name '$bad' was accepted" >&2
        status=1
    fi
done
# The valid render above is the supported system, Debian on amd64. Each of these differs from it in one field, and
# the guard (.chezmoitemplates/supported-system) must refuse it: a failure for another reason doesn't count.
refused() { # <os> <arch> <os-release id>
    if render_config work --override-data "{\"chezmoi\":{\"os\":\"$1\",\"arch\":\"$2\",\"osRelease\":{\"id\":\"$3\"}}}"; then
        echo "chezmoi.toml.tmpl: $1 $2 $3 was accepted" >&2
        status=1
    elif ! grep -qF 'only Debian on amd64 is supported' "$log"; then
        cat "$log" >&2
        echo "chezmoi.toml.tmpl: $1 $2 $3 failed, but not with the guard's message" >&2
        status=1
    fi
}
refused darwin amd64 debian
refused linux amd64 ubuntu
refused linux arm64 debian
# devices.yaml (#499). The tests work on a copy of the source, which they can break, with a real `chezmoi init` whose
# stdin is closed: a prompt that no flag answers then fails, so a listed machine that is asked more than the four
# questions every machine answers shows.
tree=$cfg/tree
conf=$cfg/machine.toml
dest2=$cfg/dest
mkdir -p "$tree/ansible/vars" "$dest2"
cp -R home .chezmoiroot devices.yaml "$tree"
cp ansible/vars/main.yml "$tree/ansible/vars"
git init -q "$tree"
[ -e "$tree/.git" ] || {
    echo "chezmoi-test: git init did not create $tree/.git" >&2
    exit 1
}

fail() {
    echo "chezmoi-test: $*" >&2
    status=1
}
czt() {
    chezmoi --source "$tree" --config "$conf" --persistent-state "$cfg/state.boltdb" --cache "$cfg/cache" \
        --destination "$dest2" --no-tty "$@" </dev/null >"$log" 2>&1
}
data() { # <python expression over d, the machine's data>
    chezmoi --source "$tree" --config "$conf" --persistent-state "$cfg/state.boltdb" --cache "$cfg/cache" \
        data --format json | python3 -I -c "import json, sys; d = json.load(sys.stdin); print($1)"
}
# The answers every machine gives, listed or not. The profiles prompt has a comma, so it is quoted for the CSV flag.
common='Git user name=ci,Git user email=ci@example.invalid,SSH key file in ~/.ssh used for git hosts=id_ed25519_ci'
# chezmoi init on a machine with this product name. dmiProduct goes back into the data afterwards: the config
# template never writes it. $saved holds answers the chezmoi.toml already has.
saved=
init_machine() { # <product> [chezmoi init flag ...]
    product=$1
    shift
    printf '[data]\ndmiProduct = "%s"\n%s' "$product" "$saved" >"$conf"
    czt init --promptString "$common" --promptString "\"$prompt=work\"" "$@" || return 1
    if grep -q dmiProduct "$conf"; then
        fail 'chezmoi.toml.tmpl wrote dmiProduct'
    fi
    sed -i "/^\[data\]\$/a dmiProduct = \"$product\"" "$conf"
}
dry_apply() { czt apply --dry-run --exclude encrypted,externals,scripts; }

# Every listed device, named by devices.yaml itself: its choices are its entry's, and its apply goes through.
printf '' >"$conf"
# shellcheck disable=SC2016 # a chezmoi template, not shell
if ! czt execute-template '{{ range $n, $d := include (joinPath .chezmoi.workingTree "devices.yaml") | fromYaml }}{{ printf "%s|%s\n" $n $d.product }}{{ end }}' \
    || [ ! -s "$log" ]; then
    cat "$log" >&2
    fail 'devices.yaml: no device listed, or it does not parse'
fi
cp "$log" "$cfg/devices"
while IFS='|' read -r name product; do
    if ! init_machine "$product"; then
        cat "$log" >&2
        fail "$name: chezmoi init failed, or asked more than name, email, SSH key and Claude profiles"
        continue
    fi
    # shellcheck disable=SC2016
    czt execute-template '{{ includeTemplate "device" . }}' || fail "$name: the device template failed"
    cp "$log" "$cfg/entry.json"
    got=$(data "[k for k in ('device', 'role', 'gui', 'hidpi', 'devops', 'runtimes', 'desktop', 'extras') if d.get(k, '') != json.load(open('$cfg/entry.json'))[k]] or d['device']")
    [ "$got" = "$name" ] || fail "$name: chezmoi.toml does not hold the entry's choices: $got"
    dry_apply || {
        cat "$log" >&2
        fail "$name: apply failed"
    }
done <"$cfg/devices"

# An unlisted machine works from its answers alone: role, GUI, HiDPI and the checklists.
answers() { # <role> <gui> <hidpi> <devops> <runtimes> <apps> <extras>, lists separated by /
    init_machine unlisted-box \
        --promptChoice "Role of this machine=$1" --promptBool "Graphical desktop (GUI)=$2" \
        --promptBool "HiDPI screen (2x scale)=$3" --promptMultichoice "DevOps tools=$4" \
        --promptMultichoice "Language runtimes=$5" --promptMultichoice "Desktop apps=$6" \
        --promptMultichoice "Extras=$7"
}
unlisted() { # <label> <expected data> <answers ...>
    label=$1
    want=$2
    shift 2
    if ! answers "$@"; then
        cat "$log" >&2
        fail "unlisted, $label: chezmoi init failed"
        return
    fi
    got=$(data "'|'.join(str(d[k]) for k in ('device', 'role', 'gui', 'hidpi', 'devops', 'runtimes', 'desktop', 'extras'))")
    [ "$got" = "$want" ] || fail "unlisted, $label: chezmoi.toml holds $got, not $want"
    dry_apply || {
        cat "$log" >&2
        fail "unlisted, $label: apply failed"
    }
}
unlisted 'a dev-server with Brave' "|dev-server|False|False|['docker']|['go']|['brave']|['postgres']" \
    dev-server false false docker go brave postgres
unlisted 'a desktop with a screen' "|desktop|True|True|['qemu']|['node']|['kitty', 'brave']|['mint']" \
    desktop true true qemu node kitty/brave mint
# Nothing selected. No flag answers a multichoice with nothing ("X=" is one empty string), so the lists are saved ones.
saved='devops = []
runtimes = []
desktop = []
extras = []
'
if ! init_machine unlisted-box --promptChoice "Role of this machine=laptop" \
    --promptBool "Graphical desktop (GUI)=false" --promptBool "HiDPI screen (2x scale)=false"; then
    cat "$log" >&2
    fail 'unlisted, nothing selected: chezmoi init failed'
else
    dry_apply || {
        cat "$log" >&2
        fail 'unlisted, nothing selected: apply failed'
    }
fi
saved=

# A saved app that needs a GUI, on a machine that answers it has none.
printf '[data]\ndmiProduct = "unlisted-box"\ndesktop = ["kitty"]\n' >"$conf"
if czt init --promptString "$common" --promptChoice "Role of this machine=dev-server" \
    --promptBool "Graphical desktop (GUI)=false" --promptBool "HiDPI screen (2x scale)=false" \
    --promptMultichoice "DevOps tools=docker" --promptMultichoice "Language runtimes=go" \
    --promptMultichoice "Extras=mint"; then
    fail 'unlisted: kitty was accepted without a GUI'
elif ! grep -qF 'desktop app "kitty" needs a GUI, but gui is false' "$log"; then
    cat "$log" >&2
    fail 'unlisted: kitty without a GUI failed, but not with its message'
fi

# The mistakes and the stale cases run on a fixture of their own, so that they don't depend on which machines and apps
# devices.yaml lists today. The entry the edits change is the last one, so that a range on it ends with the file.
cat >"$cfg/devices.yaml" <<'EOF'
fix-laptop:
  product: Fixture Laptop
  role: laptop
  gui: true
  hidpi: true
  desktop: [brave, kitty, fcitx5]
  devops: [docker, qemu]
  runtimes: [go]
  extras: [postgres]

fix-dev-server:
  product: Fixture Dev-server
  role: dev-server
  gui: false
  hidpi: false
  desktop: [brave]
  devops: [docker, tailscale]
  runtimes: [go]
  extras: [postgres]
EOF
cp "$cfg/devices.yaml" "$tree/devices.yaml"

# Every mistake in devices.yaml stops chezmoi init, on any machine, naming the entry and the value. Each is one edit
# of the fixture, which the first run accepts.
valid() { answers laptop true false docker go brave postgres; }
valid || {
    cat "$log" >&2
    fail 'the fixture devices.yaml was refused'
}
# An unlisted Retina MacBook is offered HiDPI by default, and nothing else is (--promptDefaults takes every default).
hidpi_default() { # <product> <True or False>: what a machine with this product name saves
    init_machine "$1" --promptDefaults || {
        cat "$log" >&2
        fail "$1: chezmoi init with the defaults failed"
    }
    [ "$(data "d['hidpi']")" = "$2" ] || fail "$1: hidpi does not default to $2"
}
hidpi_default MacBookPro14,1 True
hidpi_default MacBook9,1 True
hidpi_default MacBookPro9,2 False
hidpi_default unlisted-box False
# the check can fail: with another pattern the Retina MacBook is offered none
sed -i 's/"^MacBookPro1\[0-9\],/"^MacBookPro2[0-9],/' "$tree/home/.chezmoi.toml.tmpl"
if cmp -s home/.chezmoi.toml.tmpl "$tree/home/.chezmoi.toml.tmpl"; then
    fail 'the edit of the Retina pattern changed nothing'
elif init_machine MacBookPro14,1 --promptDefaults && [ "$(data "d['hidpi']")" = True ]; then
    fail 'a broken Retina pattern was not noticed'
fi
cp home/.chezmoi.toml.tmpl "$tree/home"
bad() { # <sed script> <message>
    sed "$1" "$cfg/devices.yaml" >"$tree/devices.yaml"
    if cmp -s "$cfg/devices.yaml" "$tree/devices.yaml"; then
        fail "the edit '$1' changed nothing"
    elif valid; then
        fail "devices.yaml with '$1' was accepted"
    elif ! grep -qF "$2" "$log"; then
        cat "$log" >&2
        fail "devices.yaml with '$1' failed, but not with: $2"
    fi
}
d='/^fix-dev-server:/,$'
e='devices.yaml: entry "fix-dev-server":'
bad "$d s/desktop: \[brave\]/desktop: [brave, emacs]/" "$e unknown app \"emacs\" in desktop"
bad "$d s/devops: \[/devops: [ansible, /" "$e unknown tool \"ansible\" in devops"
bad "$d s/runtimes: \[/runtimes: [ruby, /" "$e unknown runtime \"ruby\" in runtimes"
bad "$d s/extras: \[/extras: [nvidia, /" "$e unknown extra \"nvidia\" in extras"
bad "$d s/role: dev-server/role: workstation/" "$e unknown role \"workstation\""
# the name the dev-server role had while it was being written
bad "$d s/role: dev-server/role: server/" "$e unknown role \"server\""
bad "$d s/  role: dev-server/  role: dev-server\n  color: red/" "$e unknown key \"color\""
bad "$d{/hidpi:/d}" "$e missing key \"hidpi\""
bad "$d s/gui: false/gui: maybe/" "$e gui must be true or false, not \"maybe\""
bad "$d s/extras: .*/extras: postgres/" "$e extras must be a list, not \"postgres\""
bad "$d s/product: .*/product: ''/" "$e product must be a non-empty string"
bad "$d s/product: .*/product: Fixture Laptop/" 'entries "fix-dev-server" and "fix-laptop" have the same product "Fixture Laptop"'
bad "$d s/desktop: \[brave\]/desktop: [brave, kitty]/" "$e desktop app \"kitty\" needs a GUI, but gui is false"
cp "$cfg/devices.yaml" "$tree/devices.yaml"

# Saved choices that differ from the machine's entry stop every command that reads the source, with the way out.
stale() { # <what differs> <message>, on the config in $conf
    if dry_apply; then
        fail "stale ($1): apply went through"
    elif ! grep -qF "chezmoi.toml is out of date: it $2" "$log" || ! grep -qF 'Run: chezmoi apply --init' "$log"; then
        cat "$log" >&2
        fail "stale ($1): failed, but not with: $2"
    fi
}
init_machine 'Fixture Laptop' || fail 'fix-laptop: chezmoi init failed'
cp "$conf" "$cfg/listed.toml"
edited() { # <what differs> <sed script> <message>: one edit of the listed machine's chezmoi.toml
    sed "$2" "$cfg/listed.toml" >"$conf"
    if cmp -s "$cfg/listed.toml" "$conf"; then
        fail "the edit '$2' changed nothing"
    else
        stale "$1" "$3"
    fi
}
entry='differs from devices.yaml entry "fix-laptop" in'
edited role 's/^role = .*/role = "dev-server"/' "$entry role."
edited hidpi 's/^hidpi = .*/hidpi = false/' "$entry hidpi."
edited 'an app less' 's/^\(desktop = .*\)"kitty", /\1/' "$entry desktop."
edited 'an extra more' 's/^extras = \[/extras = ["nvidia-cuda", /' "$entry extras."
# a chezmoi.toml from before devices.yaml: no missing-key error from the templates that are read first
edited 'no new keys' '/^\(device\|role\|gui\|hidpi\) = /d' "$entry device, role, gui, hidpi."
grep -qF '.chezmoiexternal.toml.tmpl' "$log" || fail 'stale: the file chezmoi reads first does not check'
# the order of a list is not a difference
sed 's/^desktop = \["brave", \(.*\)\]$/desktop = [\1, "brave"]/' "$cfg/listed.toml" >"$conf"
if cmp -s "$cfg/listed.toml" "$conf" || ! dry_apply; then
    cat "$log" >&2
    fail 'stale: a reordered list was not accepted'
fi

# The entry changes under the machine's unchanged chezmoi.toml.
moved() { # <what differs> <sed script of devices.yaml> <message>
    sed "$2" "$cfg/devices.yaml" >"$tree/devices.yaml"
    cp "$cfg/listed.toml" "$conf"
    if cmp -s "$cfg/devices.yaml" "$tree/devices.yaml"; then
        fail "the edit '$2' changed nothing"
    else
        stale "$1" "$3"
    fi
    cp "$cfg/devices.yaml" "$tree/devices.yaml"
}
gone='holds the choices of devices.yaml entry "fix-laptop", which no longer matches this machine.'
moved 'entry removed' '/^fix-laptop:/,/^fix-dev-server:/{/^fix-dev-server:/!d}' "$gone"
moved 'product changed' 's/product: Fixture Laptop/product: Fixture Laptop 2/' "$gone"
moved 'entry renamed' 's/^fix-laptop:/fix-notebook:/' 'differs from devices.yaml entry "fix-notebook" in device.'

# An unlisted machine: a chezmoi.toml without the new keys, and a machine that gets listed.
printf '[data]\ndmiProduct = "unlisted-box"\ndesktop = []\ndevops = []\nruntimes = []\nextras = []\n' >"$conf"
stale 'unlisted, no new keys' 'lacks device, role, gui, hidpi.'
valid || fail 'unlisted: chezmoi init failed'
sed "$d s/product: .*/product: unlisted-box/" "$cfg/devices.yaml" >"$tree/devices.yaml"
stale 'unlisted, then listed' 'differs from devices.yaml entry "fix-dev-server" in'
cp "$cfg/devices.yaml" "$tree/devices.yaml"

# A GUI app saved by hand beside gui = false, on an unlisted machine: apply stops and says how to get out. apply --init
# alone doesn't, and the edit the message names does.
answers dev-server false false docker go brave postgres || fail 'unlisted: chezmoi init failed'
cp "$conf" "$cfg/headless.toml"
by_hand() { sed 's/^desktop = .*/desktop = ["brave", "kitty"]/' "$cfg/headless.toml" >"$conf"; }
by_hand
needs_gui='chezmoi.toml has gui = false and the desktop app "kitty", which needs a GUI. Run chezmoi edit-config'
if dry_apply; then
    fail 'gui = false with kitty: apply went through'
elif ! grep -qF "$needs_gui" "$log"; then
    cat "$log" >&2
    fail 'gui = false with kitty: apply failed, but not with its message'
fi
if czt apply --init --exclude encrypted,externals,scripts; then
    fail 'gui = false with kitty: apply --init went through'
elif ! grep -qF 'desktop app "kitty" needs a GUI, but gui is false' "$log"; then
    cat "$log" >&2
    fail 'gui = false with kitty: apply --init failed, but not with its message'
fi
VISUAL=true EDITOR=true czt edit-config || {
    cat "$log" >&2
    fail 'gui = false with kitty: chezmoi edit-config, which the message names, does not run'
}
by_hand
sed -i 's/^gui = false$/gui = true/' "$conf"
dry_apply || {
    cat "$log" >&2
    fail 'gui = true with kitty was refused'
}
cp "$cfg/headless.toml" "$conf"
dry_apply || {
    cat "$log" >&2
    fail 'gui = false with Brave alone was refused'
}
# the check can fail
# shellcheck disable=SC2016 # a template's $why, not the shell's
sed -i 's/{{- if and (not $why) /{{- if and false (not $why) /' "$tree/home/.chezmoitemplates/stale-choices"
by_hand
if cmp -s home/.chezmoitemplates/stale-choices "$tree/home/.chezmoitemplates/stale-choices" || ! dry_apply; then
    fail 'the edit that drops the GUI app check changed nothing'
fi
cp home/.chezmoitemplates/stale-choices "$tree/home/.chezmoitemplates"

# .chezmoiignore checks too, for a source without externals.
rm "$tree/home/.chezmoiexternal.toml.tmpl"
edited 'no externals' 's/^role = .*/role = "dev-server"/' "$entry role."
grep -qF '.chezmoiignore' "$log" || fail 'stale: .chezmoiignore does not check'
cp home/.chezmoiexternal.toml.tmpl "$tree/home"

# The way out: apply --init rewrites chezmoi.toml and applies in one run.
sed '/^\(device\|role\|gui\|hidpi\) = /d' "$cfg/listed.toml" >"$conf"
stale 'before apply --init' "$entry"
if ! czt apply --init --exclude encrypted,externals,scripts; then
    cat "$log" >&2
    fail 'stale: apply --init did not go through'
elif ! grep -qF 'device = "fix-laptop"' "$conf" || [ ! -f "$dest2/.tmux.conf" ]; then
    fail 'stale: apply --init did not rewrite chezmoi.toml, or applied nothing'
fi

# What gui and role decide (#499), on the fixture's dev-server entry with only those two changed. It selects Brave alone,
# so whatever differs between gui true and false is the GUI's doing and not an app's.
dev_server_is() { # <role> <gui>
    sed "$d s/role: dev-server/role: $1/;$d s/gui: false/gui: $2/" "$cfg/devices.yaml" >"$tree/devices.yaml"
    init_machine 'Fixture Dev-server' || {
        cat "$log" >&2
        fail "$1, gui $2: chezmoi init failed"
    }
}
cz() {
    chezmoi --source "$tree" --config "$conf" --persistent-state "$cfg/state.boltdb" --cache "$cfg/cache" \
        --destination "$dest2" --no-tty "$@" 2>"$log"
}
template() { # <source file>: what this machine renders it to, into $cfg/rendered
    cz execute-template <"$tree/home/$1" >"$cfg/rendered" || {
        cat "$log" >&2
        fail "$1 did not render"
    }
}
render() { # one line per thing this machine gets, into $cfg/render
    cz managed --exclude externals,scripts >"$cfg/render" || {
        cat "$log" >&2
        fail 'chezmoi managed failed'
    }
    template .chezmoiexternal.toml.tmpl
    sed -n 's/^\["\(.*\)"\]$/external:\1/p' "$cfg/rendered" >>"$cfg/render"
    for script in run_after_38-deskhud run_after_38-vdirsyncer run_onchange_after_36-fonts \
        run_onchange_after_38-bt-codec run_onchange_after_39-conky run_onchange_after_37-three-finger-drag; do
        template ".chezmoiscripts/$script.sh.tmpl"
        if grep -q . "$cfg/rendered"; then echo "script:$script" >>"$cfg/render"; fi
    done
    template dot_config/mise/config.toml.tmpl
    sed -n 's/^"\{0,1\}\([^ "=]*\)"\{0,1\} = .*/mise:\1/p' "$cfg/rendered" >>"$cfg/render"
    template dot_config/fish/conf.d/alias.fish.tmpl
    sed -n 's/^alias \([^ ]*\) .*/alias:\1/p' "$cfg/rendered" >>"$cfg/render"
    # the extra vars the playbook gets (a quoted JSON string after -e) and their hash, which reruns it on a change
    template .chezmoiscripts/run_onchange_after_10-ansible.sh.tmpl
    sed -n 's/^# selections: \([0-9a-f]*\).*/hash:\1/p' "$cfg/rendered" >>"$cfg/render"
    python3 -I -c '
import json, re, sys
quoted = re.search(r"^\s+-e (\".*\")", sys.stdin.read(), re.M).group(1)
for key, value in json.loads(json.loads(quoted)).items():
    print(f"ansible:{key}={json.dumps(value)}")
' <"$cfg/rendered" >>"$cfg/render" || fail 'no extra vars in the ansible script'
}
# only with a GUI
gui_only='.config/fontconfig/conf.d/50-monospace.conf .config/autostart/conky.desktop
.config/autostart/lxqt-desktop.desktop .config/autostart/lxqt-qlipper-autostart.desktop
.config/autostart/pasystray.desktop .config/mpv/mpv.conf .config/pulse/default.pa .config/gtk-3.0/bookmarks
.config/labwc/rc.xml .config/kanshi/config .config/zathura/zathurarc .config/todoman/config.py .config/vdirsyncer/config
.config/wireplumber/wireplumber.conf.d/51-bluez-codecs.conf .config/systemd/user/bt-codec.service
.config/systemd/user/vdirsyncer.service .config/systemd/user/vdirsyncer.timer .config/fish/functions/bt-pair.fish
.config/fish/functions/clip-img.fish .config/fish/functions/printer-add.fish .config/fish/functions/printer-rm.fish
.config/fish/functions/printers.fish .config/fish/functions/yt.fish .local/bin/brave-decode-test .local/bin/bt-codec
.local/bin/dnd .local/bin/keys .local/bin/lock-screen .local/bin/media-check .local/bin/screenshot .local/bin/sendkey
.local/bin/vol .local/bin/wl-copy .local/share/applications/dnd.desktop .local/share/applications/screenshot.desktop
external:.local/share/fonts/JetBrainsMonoNerdFont script:run_after_38-deskhud script:run_after_38-vdirsyncer
script:run_onchange_after_36-fonts script:run_onchange_after_38-bt-codec script:run_onchange_after_39-conky
mise:github:brndnmtthws/conky mise:github:gabm/Satty mise:pipx:todoman mise:pipx:vdirsyncer alias:nvim-keys
.config/systemd/user/three-finger-drag.service .config/linux-3-finger-drag/3fd-config.json
script:run_onchange_after_37-three-finger-drag'
# with or without one
always='.config/systemd/user/ssh-agent.service .config/systemd/user/taildrop-receive.service .local/bin/reboot-needed
.local/bin/mermaid-check .config/fish/functions/mem-stat.fish .config/mise/config.toml .tmux.conf
external:.tmux/plugins/tpm .local/bin/kbd-backlight-idle .config/systemd/user/camera-relay.service'
problems() { # <role> <gui>: every way $cfg/render is not what such a machine gets, into $cfg/problems
    : >"$cfg/problems"
    for x in $gui_only; do
        if grep -qxF -- "$x" "$cfg/render"; then
            [ "$2" = true ] || echo "gets $x" >>"$cfg/problems"
        else
            [ "$2" = false ] || echo "lacks $x" >>"$cfg/problems"
        fi
    done
    for x in $always "ansible:gui=$2" "ansible:device_role=\"$1\"" ansible:hidpi=false; do
        grep -qxF -- "$x" "$cfg/render" || echo "lacks $x" >>"$cfg/problems"
    done
    x=.config/fish/functions/battery.fish
    if grep -qxF "$x" "$cfg/render"; then
        [ "$1" = laptop ] || echo "gets $x" >>"$cfg/problems"
    else
        [ "$1" != laptop ] || echo "lacks $x" >>"$cfg/problems"
    fi
}
: >"$cfg/hashes"
# The MacBook's keyboard backlight is looked up in a directory of the test's own, so that its branch renders on any host.
kbd_files="$tree/home/.chezmoiignore $tree/home/.chezmoiscripts/run_onchange_after_37-three-finger-drag.sh.tmpl"
for f in $kbd_files; do
    sed -i "s|/sys/class/leds/smc::kbd_backlight|$cfg/kbd|g" "$f"
    grep -qF "$cfg/kbd" "$f" || fail "$f no longer looks for the keyboard backlight"
done
mkdir "$cfg/kbd"
for machine in 'dev-server false' 'dev-server true' 'laptop false' 'laptop true' 'desktop true'; do
    # shellcheck disable=SC2086 # role and gui, two words
    dev_server_is $machine
    render
    # shellcheck disable=SC2086
    problems $machine
    if [ -s "$cfg/problems" ]; then
        cat "$cfg/problems" >&2
        fail "role and gui '$machine' render the lines above wrong"
    fi
    grep '^hash:' "$cfg/render" >>"$cfg/hashes" || fail "role and gui '$machine': no selections hash"
done
# another role or gui, another hash: run_onchange_after_10-ansible runs the playbook again
[ "$(sort -u "$cfg/hashes" | grep -c .)" -eq 5 ] || fail 'a changed role or gui does not change the selections hash'
# Without that backlight, a machine with a GUI gets no three-finger drag either.
rmdir "$cfg/kbd"
dev_server_is desktop true
render
if grep -qF three-finger-drag "$cfg/render"; then
    fail 'three-finger drag renders without the MacBook keyboard backlight'
fi
mkdir "$cfg/kbd"
# Each kind of assertion can fail: break the condition it watches, on a dev-server without a GUI.
dev_server_is dev-server false
mutant() { # <source file> <sed script> <problem it must cause>
    cp "$tree/home/$1" "$cfg/orig"
    sed "$2" "$cfg/orig" >"$tree/home/$1"
    if cmp -s "$cfg/orig" "$tree/home/$1"; then
        fail "the edit '$2' of $1 changed nothing"
    else
        render
        problems dev-server false
        grep -qxF -- "$3" "$cfg/problems" || fail "$1 with '$2' was not noticed: $3"
    fi
    cp "$cfg/orig" "$tree/home/$1"
}
mutant .chezmoiignore 's/{{ if not .gui }}/{{ if false }}/' 'gets .local/bin/wl-copy'
mutant .chezmoiignore 's/{{ if ne .role "laptop" }}/{{ if false }}/' 'gets .config/fish/functions/battery.fish'
# shellcheck disable=SC2016 # a sed address
mutant .chezmoiignore '$a .config/systemd/user/ssh-agent.service' 'lacks .config/systemd/user/ssh-agent.service'
mutant .chezmoiexternal.toml.tmpl 's/{{- if .gui }}/{{- if true }}/' 'gets external:.local/share/fonts/JetBrainsMonoNerdFont'
for script in run_after_38-deskhud run_after_38-vdirsyncer run_onchange_after_36-fonts \
    run_onchange_after_38-bt-codec run_onchange_after_39-conky; do
    mutant ".chezmoiscripts/$script.sh.tmpl" 's/{{ if .gui -}}/{{ if true -}}/' "gets script:$script"
done
mutant .chezmoiignore 's/{{ if not (and .gui (stat \(.*\))) }}/{{ if not (stat \1) }}/' \
    'gets .config/systemd/user/three-finger-drag.service'
mutant .chezmoiscripts/run_onchange_after_37-three-finger-drag.sh.tmpl 's/and .gui (stat \(.*\)) -}}/stat \1 -}}/' \
    'gets script:run_onchange_after_37-three-finger-drag'
mutant dot_config/mise/config.toml.tmpl 's/{{- if .gui }}/{{- if true }}/' 'gets mise:pipx:todoman'
mutant dot_config/fish/conf.d/alias.fish.tmpl 's/{{- if .gui }}/{{- if true }}/' 'gets alias:nvim-keys'
mutant .chezmoiscripts/run_onchange_after_10-ansible.sh.tmpl 's/"gui" .gui/"gui" true/g' 'lacks ansible:gui=false'
mutant .chezmoiscripts/run_onchange_after_10-ansible.sh.tmpl 's/"device_role" .role/"device_role" "laptop"/g' \
    'lacks ansible:device_role="dev-server"'
mutant .chezmoiscripts/run_onchange_after_10-ansible.sh.tmpl 's/"hidpi" .hidpi/"hidpi" true/g' 'lacks ansible:hidpi=false'
cp "$cfg/devices.yaml" "$tree/devices.yaml"
exit "$status"
