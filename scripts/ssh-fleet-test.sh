#!/bin/bash
# ssh-fleet against fake ssh and ssh-copy-id commands: no network, no real key. Hosts and addresses are examples.
#   scripts/ssh-fleet-test.sh [path to ssh-fleet]
set -euo pipefail

script=${1:-home/dot_local/bin/executable_ssh-fleet}
[ -x "$script" ] || {
    echo "ssh-fleet-test: $script is not an executable file" >&2
    exit 1
}
fx=$(mktemp -d)
trap 'rm -rf "$fx"' EXIT
export FX=$fx HOME=$fx/home
mkdir -p "$fx/bin" "$fx/log" "$HOME/.ssh/config.d"
ssh-keygen -q -t ed25519 -N '' -C test -f "$HOME/.ssh/id_ed25519"
ssh-keygen -q -t ed25519 -N secret -C test -f "$HOME/.ssh/locked"
cp "$HOME/.ssh/id_ed25519" "$HOME/.ssh/stale"
cp "$HOME/.ssh/locked.pub" "$HOME/.ssh/stale.pub"
export SSH_AUTH_SOCK=$fx/no-agent
cat >"$HOME/.ssh/config.d/work" <<'CONF'
Host bastion 203.0.113.1
    HostName 203.0.113.1

Host alpha 203.0.113.2
    HostName 203.0.113.2
    ProxyJump bastion

Host beta 203.0.113.3   # behind the bastion too
    ProxyJump admin@203.0.113.1:22

Host down 203.0.113.4
    ProxyJump bastion

Host direct 203.0.113.5
    HostName 203.0.113.5

Host inner 203.0.113.6
    HostName 203.0.113.6
    ProxyJump bastion

Host deep 203.0.113.7
    ProxyJump inner

Host far 203.0.113.8
    ProxyJump gw.example.org:2222,inner

Host locked 203.0.113.9
    IdentityFile ~/.ssh/locked

Host twin 203.0.113.11
    HostName 203.0.113.6
    ProxyJump gw2.example.org

Host command 203.0.113.12
    ProxyCommand ssh -W %h:%p bastion

Host fallback 203.0.113.13
    IdentityFile ~/.ssh/locked
    IdentityFile ~/.ssh/id_ed25519

Host stale 203.0.113.14
    IdentityFile ~/.ssh/stale

Host token 203.0.113.15
    IdentityFile %d/.ssh/id_ed25519

Host nopub 203.0.113.10
    IdentityFile ~/.ssh/none

Host alpha beta bastion
    ForwardAgent no

Host *
    User nobody
CONF
real_ssh=$(command -v ssh)
export REAL_SSH=$real_ssh

# Fake ssh: names are resolved by the real ssh -G on the fixture. `down` never answers; a remote command runs in a local sh with a fake sudo.
cat >"$fx/bin/ssh" <<'FAKE'
#!/bin/bash
[ "$1" != -G ] || exec "$REAL_SSH" -F "$HOME/.ssh/config.d/work" "$@"
while [ "${1:-}" = -o ]; do shift 2; done
host=$1
echo "$*" >>"$FX/log/ssh.$host"
hop
[ "$host" != down ] || { echo "ssh: connect to host down port 22: Connection timed out" >&2; exit 255; }
if [ "$2" = true ]; then
    ! grep -qxF -e "$host" "$FX/locked-out" 2>/dev/null || { echo "u@$host: Permission denied" >&2; exit 255; }
    exit 0
fi
FAKE_HOST=$host SSH_CONNECTION="198.51.100.7 50000 203.0.113.2 22" sh -c "$2"
FAKE
cat >"$fx/bin/sudo" <<'FAKE'
#!/bin/bash
IFS= read -r pw
[ "$pw" = 'p w$1' ] || { echo "sudo: 1 incorrect password attempt" >&2; exit 1; }
[ "$1 $2 $3 $4" = "-k -S -p " ] || exit 9
shift 4
exec "$@"
FAKE
# Fake ufw: the rules are in $FX/rules, as `ufw show added` prints them (format from ufw 0.36.2's own parser)
cat >"$fx/bin/ufw" <<'FAKE'
#!/bin/bash
if [ "$*" = "show added" ]; then
    echo "Added user rules (see 'ufw status' for running firewall):"
    cat "$FX/rules"
    exit 0
fi
echo "ufw $*" >>"$FX/log/ufw.$FAKE_HOST"
echo "Rule added"
FAKE
: >"$fx/rules"
# Fake ssh-copy-id: asks the way ssh does, and refuses a script that also answers other questions.
cat >"$fx/bin/ssh-copy-id" <<'FAKE'
#!/bin/bash
host=${!#}
echo "$*" >>"$FX/log/copy.$host"
[ "$SSH_ASKPASS_REQUIRE" = force ] || exit 9
"$SSH_ASKPASS" "Are you sure you want to continue connecting (yes/no)?" 2>/dev/null && exit 9
hop
addr=$("$REAL_SSH" -F "$HOME/.ssh/config.d/work" -G "$host" 2>/dev/null </dev/null | awk '$1 == "hostname" { print $2 }')
prompt="nobody@$addr's password: "
[ "$host" != beta ] || prompt="(nobody@$addr) Password: "
[ "$("$SSH_ASKPASS" "$prompt")" = 'p w$1' ] || { echo "Permission denied" >&2; exit 1; }
FAKE
# A hop whose ssh asks for a password ($FX/hop-asks holds the prompt): that ssh must be ended, without an answer.
cat >"$fx/bin/hop" <<'FAKE'
#!/bin/bash
[ -f "$FX/hop-asks" ] || exit 0
bash -c '"$SSH_ASKPASS" "$1" >>"$FX/log/leak"; echo survived >>"$FX/log/leak"' _ "$(cat "$FX/hop-asks")"
kill "$PPID"
FAKE
chmod +x "$fx"/bin/*
export PATH=$fx/bin:$PATH

fail=0
bad() {
    echo "FAIL $*" >&2
    fail=1
}
# t <name> <expected status> <stdin> <args...>; the output is left in $out
t() {
    local name=$1 want=$2 input=$3 rc=0
    shift 3
    rm -f "$fx"/log/*
    out=$("$script" "$@" 2>&1 <<<"$input") || rc=$?
    [ "$rc" = "$want" ] || bad "$name: exit $rc, expected $want: $out"
}
has() { grep -qF -e "$2" <<<"$out" || bad "$1: no '$2' in: $out"; }
hasnt() { ! grep -qF -e "$2" <<<"$out" || bad "$1: unexpected '$2' in: $out"; }
quiet() { [ -z "$(ls "$fx/log")" ] || bad "$1: ran a command: $(ls "$fx/log")"; }
# shellcheck disable=SC2016 # a literal $: the password must reach the server unexpanded
pw='p w$1'

t plan-keys 0 "" keys
has plan-keys "13 host(s)"
has plan-keys "Left out (bastions): bastion inner"
quiet plan-keys
t plan-ufw 0 "" ufw --from=198.51.100.0/24
has plan-ufw "from 198.51.100.0/24 to any port 5432"
quiet plan-ufw

t keys 1 "$pw" keys --apply
has keys "8 of 13 ok"
grep -qF "$HOME/.ssh/id_ed25519.pub" "$fx/log/copy.fallback" || bad "keys: didn't go on to the next usable key"
has keys "ok    fallback: key works: $HOME/.ssh/id_ed25519.pub"
has keys "FAIL  stale: $HOME/.ssh/stale.pub is not the public key"
has keys "FAIL  token: its IdentityFile uses a token"
has keys "FAIL  locked: $HOME/.ssh/locked needs its passphrase"
has keys "FAIL  nopub: its IdentityFile"
[ ! -f "$fx/log/copy.locked" ] || bad "keys: installed a key that can't log in"
has keys "FAIL  down: ssh: connect to host down port 22: Connection timed out"
hasnt keys "$pw"
[ -f "$fx/log/copy.alpha" ] && [ -f "$fx/log/copy.beta" ] || bad "keys: a host was skipped"
t keys-wrong-password 1 wrong keys --apply alpha
has keys-wrong-password "FAIL  alpha: Permission denied"

t ufw 0 "$pw" ufw --from 198.51.100.9 --apply alpha beta
has ufw "2 of 2 ok"
[ "$(cat "$fx/log/ufw.alpha" 2>/dev/null)" = "ufw allow proto tcp from 198.51.100.9 to any port 5432 comment ssh-fleet" ] \
    || bad "ufw: wrong rule: $(cat "$fx/log/ufw.alpha" 2>&1)"
! grep -rqF -e "$pw" "$fx/log" || bad "ufw: the password is in an argument"
t ufw-client 0 "$pw" ufw --from ssh-client --port 5433 --apply alpha
grep -qF "from 198.51.100.7 to any port 5433 " "$fx/log/ufw.alpha" || bad "ufw-client: wrong rule"
t ufw-wrong-password 1 wrong ufw --from 198.51.100.9 --apply alpha
has ufw-wrong-password "incorrect password"

# rule <name> <expected status> <expected output> <rule adding expected: yes|no> <existing rule>
rule() {
    echo "$5" >"$fx/rules"
    t "$1" "$2" "$pw" ufw --from "${from:-198.51.100.9}" --apply alpha
    has "$1" "$3"
    if [ "$4" = yes ]; then [ -f "$fx/log/ufw.alpha" ]; else [ ! -f "$fx/log/ufw.alpha" ]; fi || bad "$1: adding: not $4"
}
from=
for old in "ufw deny from 198.51.100.9 to any port 5432 proto tcp comment 'blocked'" \
    "ufw deny log from 198.51.100.9 to any port 5432 proto tcp" "ufw limit from 198.51.100.9 to any port 5432" \
    "ufw reject in on eth0 from 198.51.100.9 to any port 5432 proto tcp"; do
    rule "kept: $old" 1 "kept the existing rule: $old" no "$old"
done
rule same-rule 0 "already allowed" no "ufw allow from 198.51.100.9 to any port 5432 proto tcp comment 'mine'"
for old in "ufw deny from 198.51.100.9 to any port 54321 proto tcp" "ufw deny from 198.51.100.9 to any port 5432 proto udp" \
    "ufw deny from 198.51.100.99 to any port 5432 proto tcp" "ufw allow in on eth0 from 198.51.100.9 to any port 5432 proto tcp"; do
    rule "unrelated: $old" 0 "Rule added" yes "$old"
done
from=198.51.100.5/24 rule normalized 1 "kept the existing rule" no "ufw deny from 198.51.100.0/24 to any port 5432 proto tcp"
: >"$fx/rules"

# A hop that asks for a password gets none and is ended, for every command
for prompt in "nobody@203.0.113.1's password: " "(nobody@203.0.113.1) Password: " "admin@203.0.113.2's password: " \
    "(nobody@203.0.113.1) Verification code: "; do
    echo "$prompt" >"$fx/hop-asks"
    for c in "keys --apply" "ufw --from 198.51.100.9 --apply" check; do
        # shellcheck disable=SC2086 # split into arguments
        t "hop $c" 1 "$pw" $c alpha
        has "hop $c" "FAIL  alpha: a bastion asked: $prompt"
        [ ! -s "$fx/log/leak" ] || bad "hop $c: $(cat "$fx/log/leak")"
        [ ! -f "$fx/log/ufw.alpha" ] || bad "hop $c: went on"
    done
done
# The next host behind the same bastion is skipped, one that goes another way is not
t hop-skip 1 "$pw" keys --apply alpha down deep
has hop-skip "FAIL  down: skipped: its bastion asked for a password"
[ ! -f "$fx/log/copy.down" ] && [ -f "$fx/log/copy.deep" ] || bad "hop-skip: $(ls "$fx/log")"
# Without a bastion nothing is shared, so nothing is skipped; and the target's own other questions skip nobody
t direct-no-skip 1 "$pw" keys --apply direct fallback
hasnt direct-no-skip skipped
echo "(nobody@203.0.113.2) Old password: " >"$fx/hop-asks"
t target-asks 1 "" check alpha down
has target-asks "FAIL  alpha: the server asked: "
hasnt target-asks skipped
rm "$fx/hop-asks"
echo alpha >"$fx/locked-out"
t key-rejected 1 "$pw" keys --apply alpha
has key-rejected "Permission denied"
rm "$fx/locked-out"
t bastion-key 0 "$pw" keys --apply bastion
[ -f "$fx/log/copy.bastion" ] || bad "bastion-key: not installed"

t check 1 "" check
has check "12 of 13 ok"
t bastion-by-name 0 "" check bastion
has bastion-by-name "1 of 1 ok"

for from in any 0.0.0.0/0 1.2.3.400 '1.2.3.4;id' ''; do
    t "from '$from'" 1 "$pw" ufw "--from=$from" --apply
    quiet "from '$from'"
done
t no-from 1 "$pw" ufw --apply
t bad-port 1 "$pw" ufw --from 198.51.100.9 --port 70000 --apply
t unknown-host 1 "$pw" keys --apply gamma
t unknown-option 1 "$pw" keys --aply
t no-password 1 "" keys --apply
[ -z "$(find "$fx/log" -name 'copy.*')" ] || bad "no-password: went on"
cp "$HOME/.ssh/config.d/work" "$fx/work"
echo "    NoSuchOption yes" >>"$HOME/.ssh/config.d/work"
t broken-config 1 "" check
has broken-config "ssh-fleet: ssh -G bastion: "
t broken-config-named 1 "" check alpha
has broken-config-named "ssh-fleet: ssh -G alpha: "
cp "$fx/work" "$HOME/.ssh/config.d/work"
touch "$HOME/.ssh/config.d/other"
t two-files 1 "" keys
has two-files "--file"
t file-by-name 0 "" keys --file work
t file-elsewhere 1 "" keys --file "$HOME/.ssh/config.d/work"

[ "$fail" = 0 ] || exit 1
echo "ssh-fleet: all cases pass"
