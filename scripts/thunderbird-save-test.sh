#!/usr/bin/env bash
# thunderbird-save on a fixture profile (settings as Thunderbird 153 wrote them, values replaced) with a fake chezmoi.
set -euo pipefail
cd "$(dirname "$0")/.."
script=$PWD/home/dot_local/bin/executable_thunderbird-save
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp/home PATH=$tmp/bin:$PATH
p=$HOME/.thunderbird/dotfiles
mkdir -p "$p" "$tmp/bin"
# cat prints the source's user.js, add records its call
cat >"$tmp/bin/chezmoi" <<EOF
#!/bin/sh
case " \$* " in
    *' cat '*) cat "$tmp/source.js" ;;
    *) echo "\$@" >>"$tmp/calls"; [ ! -e "$tmp/add-fails" ] || exit 1; cp "$p/user.js" "$tmp/source.js" ;;
esac
EOF
chmod +x "$tmp/bin/chezmoi"
fail() {
    echo "thunderbird-save-test: $1" >&2
    exit 1
}
seed() {
    cp scripts/fixtures/thunderbird/prefs.js "$p/prefs.js"
    printf '%s\n' '// head' 'user_pref("mail.server.default.autosync_max_age_days", 90);' \
        'user_pref("mail.identity.default.compose_html", false);' 'user_pref("mail.smtpserver.default.try_ssl", 3);' \
        'user_pref("mail.identity.id9.useremail", "gone@old.invalid");' >"$p/user.js"
    cp "$p/user.js" "$tmp/source.js"
    rm -f "$p/lock" "$tmp/calls" "$tmp/add-fails"
}
has() { grep -qF -- "$1" "$p/user.js" || fail "user.js lacks: $1"; }
hasnt() { ! grep -qF -- "$1" "$p/user.js" || fail "user.js still has: $1"; }

seed
python3 "$script" --source /src >/dev/null
has '// head'
has '"mail.server.default.autosync_max_age_days", 90'
has '"mail.identity.default.compose_html", false'
has '"mail.smtpserver.default.try_ssl", 3'
has '"mail.accountmanager.accounts", "account1,account2"'
has '"mail.identity.id1.htmlSigText", "Ana \"A\"\nMüller"'
has '"mail.identity.id1.organization", "a\u0009b'$'\xe2\x80\xa8''c"' # U+2028 as bytes: \u needs a UTF-8 locale; Mozilla's parser has no \t
has '"mail.smtpservers", "smtp1"'
hasnt gone@old.invalid  # an account removed in the app
hasnt cancelled.invalid # an SMTP server a cancelled setup left
for v in serverIDResponse clientid lastFilterTime '.directory"' /home/; do hasnt "$v"; done
[[ $(stat -c %a "$p/user.js") == 600 ]] || fail 'user.js is not mode 600'
[[ $(<"$tmp/calls") == "--source /src add --encrypt $p/user.js" ]] || fail "chezmoi was called with: $(<"$tmp/calls")"
cp "$p/user.js" "$tmp/first"
python3 "$script" >/dev/null
cmp -s "$tmp/first" "$p/user.js" || fail 'a second run changed user.js'

refuses() { # refuses <what> <message>
    cp "$p/user.js" "$tmp/before"
    ! python3 "$script" >/dev/null 2>"$tmp/err" || fail "$1 was accepted"
    grep -qF "$2" "$tmp/err" || fail "$1: unexpected message: $(<"$tmp/err")"
    cmp -s "$tmp/before" "$p/user.js" || fail "$1 changed user.js"
    [[ ! -e $tmp/calls ]] || fail "$1 reached chezmoi"
}
seed && ln -s "127.0.1.1:+$$" "$p/lock"
refuses 'a running Thunderbird' 'is running'
seed && sed -i '/accountmanager.accounts/d' "$p/prefs.js"
refuses 'a profile without accounts' 'no mail account'
seed && echo 'user_pref("mail.identity.id1.attach_signature", true);' >>"$p/prefs.js"
refuses 'a signature file' 'signature from a file'
seed && echo 'user_pref("mail.identity.id1.x", broken' >>"$p/prefs.js"
refuses 'an unreadable line' "can't read"
seed && echo '// newer' >>"$tmp/source.js"
refuses 'a source this machine has not applied' 'differs from the dotfiles source'
seed && rm "$tmp/source.js"
refuses 'a source without user.js (a mistyped --source)' "can't read user.js"
seed && touch "$tmp/add-fails" && cp "$p/user.js" "$tmp/before"
! python3 "$script" >/dev/null 2>&1 || fail 'a failed chezmoi add was reported as saved'
cmp -s "$tmp/before" "$p/user.js" || fail 'a failed chezmoi add left user.js changed'
echo 'thunderbird-save: ok'
