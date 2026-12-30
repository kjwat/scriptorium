#!/usr/bin/env bash
set -euo pipefail

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-system-paths.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/home/.local/bin" "$tmp/system/bin" "$tmp/system/sbin" "$tmp/suite"

for program in simplewords simplenote simplesave simplesearch simpleburn simplebook simplebright simplevol simplevol-audio simplemp3 simpleplay simpleterm simpleastro simpletranslate simplesuite-uninstall simplecheck simpletrident setup-server; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$tmp/system/bin/$program"
done
cat >"$tmp/system/bin/simplecal" <<'EOF'
#!/bin/sh
[ "$1" = --install-reminders ] || exit 1
printf '%s\n' reminders >>"$TEST_CALL_LOG"
EOF
cat >"$tmp/system/bin/simpleserve" <<'EOF'
#!/bin/sh
printf '%s\n' unexpected-daemon-query >>"$TEST_CALL_LOG"
exit 1
EOF
printf '%s\n' '#!/bin/sh' '# frozen daemon' 'exit 99' \
    >"$tmp/system/sbin/simpleserved"
cat >"$tmp/suite/verify-simpleserve-system.sh" <<'EOF'
#!/bin/sh
set -eu
[ "$#" -eq 2 ]
[ "$1" = "$SIMPLESERVE_DAEMON_BINARY" ]
[ "$2" = "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ -x "$1" ] && [ -x "$2" ]
printf '%s\n' verify >>"$TEST_CALL_LOG"
EOF
chmod 755 "$tmp/system/bin/"* "$tmp/system/sbin/"* \
    "$tmp/suite/verify-simpleserve-system.sh"

for verification_mode in preserve require; do
    HOME="$tmp/home" TEST_ROOT="$repo" TEST_CALL_LOG="$tmp/$verification_mode.calls" \
    SIMPLESUITE_SYSTEM_BIN_DIR="$tmp/system/bin" \
    SIMPLESERVE_DAEMON_BINARY="$tmp/system/sbin/simpleserved" \
    SIMPLESUITE_DIR="$tmp/suite" TEST_MODE="$verification_mode" \
        bash <<'EOF'
set -euo pipefail
ROOT=$TEST_ROOT
HOST_OS=Linux
SIMPLESUITE_INSTALL_SIMPLESERVE=1
SIMPLESUITE_NETWORK_ROLE=client
SCRIPTORIUM_INSTALL_TAILSCALE=1
CHANGES_MADE=0
SHELL_RC_FILES=("$HOME/.bashrc")
EXPECTED_SIMPLESUITE_COMMANDS=(simplewords simplenote simplesave simplesearch simpleburn simplebright simplevol simplecal simpleserve simpleserved simplecheck)
EXPECTED_SIMPLESUITE_HELPERS=(simplesuite-uninstall)
say() { :; }
warn() { printf '%s\n' "$*" >&2; }
run_as_root() { "$@"; }
scriptorium_program_aliases() {
    printf '%s\n' words:simplewords note:simplenote save:simplesave search:simplesearch burn:simpleburn book:simplebook bright:simplebright vol:simplevol mp3:simplemp3 play:simpleplay term:simpleterm astro:simpleastro translate:simpletranslate cal:simplecal serve:simpleserve check:simplecheck \
        absent:scriptorium_test_missing_program
}

# Exercise the actual install PATH, aliases and reminder setup.
if [[ $TEST_MODE == require ]]; then
    SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=require
    SCRIPTORIUM_INSTALL_TAILSCALE=0
else
    unset SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM
fi
eval "$(awk '/^export PATH=.*SIMPLESUITE_SYSTEM_BIN_DIR/ { print }' "$ROOT/install.sh")"
printf '%s\n' stale >"$HOME/.local/bin/setup-server"
eval "$(awk '
    /^say "Installing website server bootstrap"/ { copying=1 }
    /^say "Configuring SimpleCal"/ { exit }
    copying { print }
' "$ROOT/install.sh")"
cmp "$ROOT/setup-server.sh" "$SIMPLESUITE_SYSTEM_BIN_DIR/setup-server"
[[ ! -e $HOME/.local/bin/setup-server ]]
eval "$(awk '
    /^ensure_simplesuite_aliases_in_file\(\)/ { copying=1 }
    /^remove_legacy_program_symlinks\(\)/ { exit }
    copying { print }
' "$ROOT/install.sh")"
if [[ $TEST_MODE == preserve ]]; then
    printf '%s\n' '# BEGIN SimpleOS application aliases' "alias words='simplewords'" \
        '# END SimpleOS application aliases' >"$HOME/.bashrc"
else
    printf '%s\n' "alias words='simplewords'" '# SimpleSuite aliases' >"$HOME/.bashrc"
fi
printf '%s\n' "alias read='simpleread'" 'alias read="/usr/local/bin/simpleread"' >>"$HOME/.bashrc"
ensure_simplesuite_aliases
ensure_simplesuite_aliases
! grep -q '^alias read=' "$HOME/.bashrc"
printf '%s\n' "alias read='my-personal-reader'" >>"$HOME/.bashrc"
ensure_simplesuite_aliases
grep -qx "alias read='my-personal-reader'" "$HOME/.bashrc"
[[ $(grep -c "^alias vol='simplevol'$" "$HOME/.bashrc") == 1 ]]
[[ $(grep -c "^alias bright='simplebright'$" "$HOME/.bashrc") == 1 ]]
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias bright; bright' >"$HOME/bright-check" 2>/dev/null
grep -qx "alias bright='simplebright'" "$HOME/bright-check"
[[ $(grep -c "^alias mp3='simplemp3'$" "$HOME/.bashrc") == 1 ]]
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias mp3; mp3' >"$HOME/mp3-check" 2>/dev/null
grep -qx "alias mp3='simplemp3'" "$HOME/mp3-check"
[[ $(grep -c "^alias words='simplewords'$" "$HOME/.bashrc") == 1 ]]
[[ $(grep -c "^alias note='simplenote'$" "$HOME/.bashrc") == 1 ]]
[[ $(grep -c "^alias save='simplesave'$" "$HOME/.bashrc") == 1 ]]
[[ $(grep -c "^alias search='simplesearch'$" "$HOME/.bashrc") == 1 ]]
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias search; search' >"$HOME/search-check" 2>/dev/null
grep -qx "alias search='simplesearch'" "$HOME/search-check"
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias save; save' >"$HOME/save-check" 2>/dev/null
grep -qx "alias save='simplesave'" "$HOME/save-check"
[[ $(grep -c "^alias burn='simpleburn'$" "$HOME/.bashrc") == 1 ]]
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias burn; burn' >"$HOME/burn-check" 2>/dev/null
grep -qx "alias burn='simpleburn'" "$HOME/burn-check"
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias book; book' >"$HOME/book-check" 2>/dev/null
grep -qx "alias book='simplebook'" "$HOME/book-check"
if [[ $TEST_MODE == preserve ]]; then
    sed -n '/^# BEGIN SimpleOS application aliases$/,/^# END SimpleOS application aliases$/p' \
        "$HOME/.bashrc" | grep -qx "alias vol='simplevol'"
    ! grep -q '^# SimpleSuite aliases$' "$HOME/.bashrc"
fi
for mapping in words:simplewords note:simplenote save:simplesave search:simplesearch burn:simpleburn bright:simplebright vol:simplevol play:simpleplay term:simpleterm astro:simpleastro translate:simpletranslate cal:simplecal serve:simpleserve check:simplecheck; do
    grep -qx "alias ${mapping%%:*}='${mapping#*:}'" "$HOME/.bashrc"
done
bash --noprofile --rcfile "$HOME/.bashrc" -ic 'alias play; play; alias term; term; alias astro; astro; alias translate; translate' >"$HOME/desktop-check" 2>/dev/null
grep -qx "alias play='simpleplay'" "$HOME/desktop-check"
[[ $(grep -cx "alias astro='simpleastro'" "$HOME/.bashrc") == 1 ]]
grep -qx "alias astro='simpleastro'" "$HOME/desktop-check"
[[ $(grep -cx "alias translate='simpletranslate'" "$HOME/.bashrc") == 1 ]]
grep -qx "alias translate='simpletranslate'" "$HOME/desktop-check"
grep -qx "alias term='simpleterm'" "$HOME/desktop-check"
! grep -q 'alias absent=' "$HOME/.bashrc"
eval "$(awk '
    /^say "Installing SimpleCal reminder backend"/ { copying=1 }
    /^offer_server_promotion$/ { exit }
    copying { print }
' "$ROOT/install.sh")"
grep -qx reminders "$TEST_CALL_LOG"
! grep -q unexpected-daemon-query "$TEST_CALL_LOG"
! grep -q verify "$TEST_CALL_LOG"
! grep -q '"$ROOT/scripts/verify-installed-programs.sh"' "$ROOT/install.sh"
[[ ! -e $HOME/.local/bin/simplewords ]]
[[ ! -e $HOME/.local/bin/simplecal ]]
[[ ! -e $HOME/.local/bin/simpleserve ]]
EOF
done

# The installed manifest uses whitespace; the alias consumer uses colons.
SIMPLESUITE_MANIFEST_FILE=$tmp/absent-manifest
SIMPLESUITE_INSTALLED_MANIFEST=$tmp/installed-abbreviations
printf '%s\n' '# installed commands' 'words simplewords' 'note simplenote' 'save simplesave' 'search simplesearch' 'burn simpleburn' 'vol simplevol' 'mp3 simplemp3' \
    >"$SIMPLESUITE_INSTALLED_MANIFEST"
. "$repo/scripts/simple-programs.sh"
aliases=$(scriptorium_program_aliases Linux 0)
[[ $(printf '%s\n' "$aliases" | grep -cx 'vol:simplevol') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'mp3:simplemp3') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'note:simplenote') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'save:simplesave') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'search:simplesearch') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'burn:simpleburn') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'term:simpleterm') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'play:simpleplay') == 1 ]]
[[ $(scriptorium_program_aliases FreeBSD 0 | grep -cx 'play:simpleplay') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'translate:simpletranslate') == 1 ]]
[[ $(printf '%s\n' "$aliases" | grep -cx 'astro:simpleastro') == 1 ]]
! scriptorium_program_aliases FreeBSD 0 | grep -q '^astro:'
! scriptorium_program_aliases Darwin 0 | grep -q '^astro:'
! scriptorium_program_aliases FreeBSD 0 | grep -q '^translate:'
! scriptorium_program_aliases Darwin 0 | grep -q '^translate:'
! scriptorium_program_aliases Darwin 0 | grep -q '^play:'
[[ $(scriptorium_suite_programs Linux 0) == $'simplewords\nsimplenote\nsimplesave\nsimplesearch\nsimpleburn\nsimplevol\nsimplemp3' ]]

echo 'OK installer aliases use system binaries and reminder setup does not run service audits'
