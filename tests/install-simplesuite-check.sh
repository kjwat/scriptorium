#!/bin/sh
set -eu

SOURCE_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-suite-check.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

export HOME="$TMP/home"
FAKE_SCRIPTORIUM="$TMP/scriptorium"
FAKE_REPO="$TMP/simple-source"
FAKE_BIN="$TMP/test-bin"
REAL_GIT_DIR="$(dirname "$(command -v git)")"
SIMPLESUITE_SYSTEM_BIN_DIR="$TMP/system-bin"
SIMPLESUITE_SYSTEM_DATA_DIR="$TMP/system-share/simplesuite"
SIMPLESERVE_DAEMON_BINARY="$TMP/system-sbin/simpleserved"
export SIMPLESUITE_SYSTEM_BIN_DIR SIMPLESUITE_SYSTEM_DATA_DIR SIMPLESERVE_DAEMON_BINARY
SCRIPTORIUM_OS_RELEASE_FILE="$TMP/os-release"
export SCRIPTORIUM_OS_RELEASE_FILE
printf 'ID=debian\n' >"$SCRIPTORIUM_OS_RELEASE_FILE"
mkdir -p "$HOME" "$FAKE_SCRIPTORIUM/scripts" "$FAKE_REPO" "$FAKE_BIN" \
    "$SIMPLESUITE_SYSTEM_BIN_DIR" "${SIMPLESERVE_DAEMON_BINARY%/*}"
ln -s simplewords "$SIMPLESUITE_SYSTEM_BIN_DIR/words"
ln -s "$SIMPLESUITE_SYSTEM_BIN_DIR/simplecal" "$SIMPLESUITE_SYSTEM_BIN_DIR/cal"
printf '%s\n' unrelated-clock >"$SIMPLESUITE_SYSTEM_BIN_DIR/clock"
printf '%s\n' '#!/bin/sh' '# frozen SimpleOS daemon' 'exit 99' \
    >"$SIMPLESERVE_DAEMON_BINARY"
chmod 755 "$SIMPLESERVE_DAEMON_BINARY"
cat >"$FAKE_BIN/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
chmod 755 "$FAKE_BIN/sudo"
cat >"$FAKE_REPO/program-manifest.sh" <<'EOF'
simplesuite_program_aliases() {
    printf '%s\n' browse:simplebrowse burn:simpleburn change:simplechange cal:simplecal clock:simpleclock \
        files:simplefiles flac:simpleflac game:simplegame mail:simplemail \
        news:simplenews note:simplenote book:simplebook pod:simplepod radio:simpleradio \
        save:simplesave search:simplesearch stats:simplestats suite-uninstall:simplesuite-uninstall \
        ver:simplever vis:simplevis words:simplewords
    case $1 in Linux) printf '%s\n' net:simplenet blue:simpleblue vol:simplevol ;; \
        FreeBSD) printf '%s\n' net:simplenet ;; esac
    case $1 in Linux|Darwin) printf '%s\n' mp3:simplemp3 ;; esac
    [ "$2" = 1 ] && printf '%s\n' serve:simpleserve || :
}
simplesuite_programs() {
    simplesuite_program_aliases "$1" "$2" | sed '/simplesuite-uninstall$/d;s/.*://'
    printf '%s\n' simplebook-mobi
    [ "$2" = 1 ] && printf '%s\n' simpleserved || :
}
EOF

cp "$SOURCE_ROOT/scripts/install-simplesuite.sh" \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh"
cp "$SOURCE_ROOT/scripts/resolve-simpleserve-role.sh" \
    "$FAKE_SCRIPTORIUM/scripts/resolve-simpleserve-role.sh"
cp "$SOURCE_ROOT/scripts/bounded-command.sh" \
    "$FAKE_SCRIPTORIUM/scripts/bounded-command.sh"
printf '%s\n' '#!/bin/sh' 'touch "$HOME/dependency-audit-ran"; exit 17' >"$FAKE_SCRIPTORIUM/scripts/checkdeps.sh"
chmod 755 "$FAKE_SCRIPTORIUM/scripts/checkdeps.sh"
printf '%s\n' '#!/bin/sh' 'printf "%s\n" yes >"$HOME/package-install-ran"' \
    >"$FAKE_SCRIPTORIUM/scripts/install-packages.sh"
chmod 755 "$FAKE_SCRIPTORIUM/scripts/install-packages.sh"

cat >"$FAKE_BIN/uname" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_UNAME:-FreeBSD}"
EOF
chmod 755 "$FAKE_BIN/uname"

cat >"$FAKE_BIN/brew" <<'EOF'
#!/bin/sh
set -eu
if [ "${1-}" = --prefix ] && [ -n "${2-}" ]; then
    prefix="$FAKE_BREW_ROOT/${2-}"
    mkdir -p "$prefix/lib/pkgconfig" "$prefix/share/pkgconfig"
    printf '%s\n' "$prefix"
    exit 0
fi
echo "unexpected brew arguments: $*" >&2
exit 2
EOF
chmod 755 "$FAKE_BIN/brew"

cat >"$FAKE_REPO/build.sh" <<'EOF'
#!/bin/sh
set -eu

[ "$#" -eq 2 ]
case $1 in BINDIR=*) fixture_bindir=${1#BINDIR=} ;; *) exit 2 ;; esac
case $2 in SIMPLESUITE_DATADIR=*) fixture_datadir=${2#SIMPLESUITE_DATADIR=} ;; *) exit 2 ;; esac
[ "$fixture_bindir" != "$HOME/.local/bin" ]
printf '%s\n' "$fixture_bindir" >"$HOME/install-stage"
[ "${SIMPLESUITE_REQUIRE_CLEAN:-}" = 1 ]
[ "${SIMPLESUITE_SOURCE_SHA:-}" = "$(git rev-parse --verify HEAD^{commit})" ]
[ "${SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM:-}" = skip ]

programs='simplebrowse simpleburn simplechange simplecal simpleclock simplefiles simpleflac simplegame simplemail simplenote simplebook simplepod simpleradio simplenews simplesave simplesearch simplestats simplever simplevis simplewords'
aliases='browse:simplebrowse burn:simpleburn change:simplechange cal:simplecal clock:simpleclock files:simplefiles flac:simpleflac game:simplegame mail:simplemail news:simplenews note:simplenote book:simplebook pod:simplepod radio:simpleradio save:simplesave search:simplesearch stats:simplestats suite-uninstall:simplesuite-uninstall ver:simplever vis:simplevis words:simplewords'
case "$(uname -s)" in
    Linux)
        programs="$programs simplenet simpleblue simplevol"
        aliases="$aliases net:simplenet blue:simpleblue vol:simplevol"
        ;;
    FreeBSD)
        programs="$programs simplenet"
        aliases="$aliases net:simplenet"
        ;;
esac
case "$(uname -s)" in
    Linux | Darwin)
        programs="$programs simplemp3"
        aliases="$aliases mp3:simplemp3"
        ;;
esac
case "$(uname -s)" in
    Darwin | FreeBSD | Linux)
        if [ "${SIMPLESUITE_INSTALL_SIMPLESERVE:-1}" -eq 1 ]; then
            programs="$programs simpleserve simpleserved"
            aliases="$aliases serve:simpleserve"
        fi
        ;;
esac
helpers='simplechange-engine simplebrowse-webkitd simplebrowse-jsdump simplemail-fetch simplebook-mobi simplesuite-uninstall'
if [ "$(uname -s)" = Linux ]; then helpers="$helpers simplevol-audio"; fi
if [ "$(uname -s)" = Darwin ]; then
    helpers="$helpers simplefiles-macos-helper simplevis-macos-capture"
fi
assets='SIMPLECHANGE.md screenshots/simplechange.png screenshots/simplechange-document.png screenshots/simplechange-ebook.png simplecal-alarm.mp3 simplewords-typewriter.wav simplewords-typewriter-alt.wav simplewords-typewriter-space.wav simplewords-typewriter-enter.wav simplewords-typewriter-delete.wav simplewords-typewriter-NOTICE.md install-source install-manifest command-abbreviations program-manifest.sh'
if [ "$(uname -s)" = Linux ]; then assets="$assets simplevol-meter.so SIMPLEVOL.md"; fi

mkdir -p "$fixture_bindir" "$fixture_datadir" "$PWD/build" \
    "$HOME/.config/simplefiles" "$HOME/.config/simplemail" \
    "$HOME/.config/simplenews" "$HOME/.config/simplewords"
for name in $programs $helpers; do
    printf '%s\n' '#!/bin/sh' '# staged build output' 'exit 0' >"$fixture_bindir/$name"
    chmod 755 "$fixture_bindir/$name"
    case $name in
        simplesuite-uninstall | simplebrowse-webkitd | simplebrowse-jsdump) ;;
        *)
            cp "$fixture_bindir/$name" "$PWD/build/$name"
            chmod 755 "$PWD/build/$name"
            ;;
    esac
done
if [ -x "$fixture_bindir/simplemp3" ]; then
    cat >"$fixture_bindir/simplemp3" <<'SIMPLEMP3_EOF'
#!/bin/sh
set -eu
[ "${1-}" = --prepare ]
printf '%s\n' "$*" >>"$HOME/simplemp3-prepare.calls"
[ "${FAKE_FAIL_MP3_PREPARE:-0}" != 1 ] || exit 21
SIMPLEMP3_EOF
    cp "$fixture_bindir/simplemp3" "$PWD/build/simplemp3"
fi
# Simulate failure after install has already written executable payload.
[ "${FAKE_FAIL_BUILD:-0}" != 1 ] || exit 19
cat >"$fixture_bindir/simplewords" <<SIMPLEWORDS_EOF
#!/bin/sh
if [ "\${1-}" = --version ]; then
    printf '%s\n' 'simplewords ${SIMPLESUITE_SOURCE_SHA:?}'
fi
exit 0
SIMPLEWORDS_EOF
chmod 755 "$fixture_bindir/simplewords"
cp "$fixture_bindir/simplewords" "$PWD/build/simplewords"
for mapping in $aliases; do
    short=${mapping%%:*}
    full=${mapping#*:}
    [ "$short" = "$full" ] || ln -s "$full" "$fixture_bindir/$short"
done
printf '%s\n' "${SIMPLESUITE_INSTALL_SIMPLESERVE:-unset}" \
    >"$HOME/simpleserve-component-selection"
printf '%s\n' "${SIMPLESUITE_NETWORK_ROLE:-unset}" \
    >"$HOME/simpleserve-network-role"
for name in $assets; do
    mkdir -p "$(dirname "$fixture_datadir/$name")"
    printf '%s\n' fixture >"$fixture_datadir/$name"
done
printf '%s\n' $aliases | tr ':' ' ' >"$fixture_datadir/command-abbreviations"
printf 'simplesuite_source_sha=%s\nsimplewords_build_revision=%s\n' \
    "${SIMPLESUITE_SOURCE_SHA:?}" "${SIMPLESUITE_SOURCE_SHA:?}" \
    >"$fixture_datadir/install-manifest"
if [ ! -e "$HOME/.config/simplewords/config" ]; then
    printf '%s\n' 'typewriter_sound=false' 'typewriter_sound_volume=70' \
        >"$HOME/.config/simplewords/config"
fi
printf '%s\n' 'TRASH_DIR=$HOME/.local/share/simplefiles/trash' \
    >"$HOME/.config/simplefiles/config"
printf '%s\n' 'maildir=$HOME/.local/share/simplemail/mail' \
    >"$HOME/.config/simplemail/config"
printf '%s\n' 'feed_timeout=18' \
    >"$HOME/.config/simplenews/config.example"
printf '%s\n' '# feeds' \
    >"$HOME/.config/simplenews/urls.example"

case "$(uname -s)" in
    FreeBSD)
        [ "${SIMPLESUITE_INSTALL_PACKAGES:-}" = 0 ]
        [ "${SIMPLESUITE_INSTALL_SIMPLESERVE:-}" = 1 ]
        [ "${SIMPLESUITE_NETWORK_ROLE:-}" = client ]
        [ "${SIMPLESUITE_INSTALL_FREEBSD_HELPER:-}" = require ]
        [ -n "${FREEBSD_UNMOUNT_HELPER:-}" ]
        mkdir -p "$(dirname "$FREEBSD_UNMOUNT_HELPER")"
        printf '%s\n' '#!/bin/sh' 'exit 0' >"$FREEBSD_UNMOUNT_HELPER"
        chmod 755 "$FREEBSD_UNMOUNT_HELPER"
        ;;
    Darwin)
        [ "${SIMPLESUITE_INSTALL_PACKAGES:-}" = 0 ]
        [ "${SIMPLESUITE_NETWORK_ROLE:-}" = client ]
        [ "${MAKE:-}" = gmake ]
        printf '%s\n' yes >"$HOME/macos-build-ran"
        ;;
    Linux)
        [ "${SIMPLESUITE_INSTALL_PACKAGES:-}" = 0 ]
        if [ "${SIMPLESUITE_INSTALL_SIMPLESERVE:-}" = 1 ]; then
            case "${SIMPLESUITE_NETWORK_ROLE:-}" in
                client | server) ;;
                *) exit 1 ;;
            esac
        else
            [ "${SIMPLESUITE_NETWORK_ROLE:-}" = none ]
        fi
        [ -z "${MAKE:-}" ]
        printf '%s\n' yes >"$HOME/linux-build-ran"
        ;;
esac
EOF
chmod 755 "$FAKE_REPO/build.sh"

cat >"$FAKE_REPO/Makefile" <<'EOF'
.PHONY: simplebook simplebook-mobi simpleserve simpleserved
simplebook simplebook-mobi simpleserve simpleserved:
	mkdir -p build
	printf '%s\n' '#!/bin/sh' '# partial PDF build' 'exit 0' >build/$@
	chmod 755 build/$@
EOF

for helper in uninstall.sh simplebrowse-webkitd simplebrowse-jsdump simplemail-fetch; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$FAKE_REPO/$helper"
    chmod 755 "$FAKE_REPO/$helper"
done
printf '%s\n' /build/ >"$FAKE_REPO/.gitignore"

cat >"$FAKE_REPO/verify-simpleserve-system.sh" <<'EOF'
#!/bin/sh
set -eu
[ "$#" -eq 2 ]
[ "$1" = "$SIMPLESERVE_DAEMON_BINARY" ]
[ "$2" = "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ -x "$1" ] && [ -x "$2" ]
grep -q '^# frozen SimpleOS daemon$' "$1"
if [ "${FAKE_SERVICE_FAILURE:-0}" = 1 ]; then
    echo 'fixture: existing daemon is not responding' >&2
    exit 1
fi
printf '%s\n' yes >"$HOME/simpleserve-system-verified"
printf '%s\n' "${SIMPLESUITE_NETWORK_ROLE:-unset}" \
    >"$HOME/simpleserve-system-role-verified"
EOF
chmod 755 "$FAKE_REPO/verify-simpleserve-system.sh"
cat >"$FAKE_REPO/install-simpleserve-system.sh" <<'EOF'
#!/bin/sh
set -eu
[ "$#" -eq 1 ]
[ -x "$1" ]
case "${SIMPLESUITE_NETWORK_ROLE:-}" in client|server) ;; *) exit 1 ;; esac
[ -x "$SIMPLESERVE_CLIENT_BINARY" ]
[ -e "$SIMPLESERVE_DAEMON_BINARY" ] || printf '%s\n' installed >"$HOME/first-service-installed"
mkdir -p "${SIMPLESERVE_DAEMON_BINARY%/*}"
cp "$1" "$SIMPLESERVE_DAEMON_BINARY"
chmod 755 "$SIMPLESERVE_DAEMON_BINARY"
printf '%s\n' "$SIMPLESUITE_NETWORK_ROLE" >>"$HOME/service-installed"
EOF
chmod 755 "$FAKE_REPO/install-simpleserve-system.sh"

git -C "$FAKE_REPO" init -q
git -C "$FAKE_REPO" config user.name 'Scriptorium test'
git -C "$FAKE_REPO" config user.email 'test@example.invalid'
git -C "$FAKE_REPO" add build.sh Makefile program-manifest.sh .gitignore \
    verify-simpleserve-system.sh install-simpleserve-system.sh uninstall.sh simplebrowse-webkitd simplebrowse-jsdump simplemail-fetch
git -C "$FAKE_REPO" commit -qm fixture

SCRIPTORIUM_SIMPLESERVE_ROLE_FILE=$TMP/no-existing-role
export SCRIPTORIUM_SIMPLESERVE_ROLE_FILE

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=FreeBSD \
FAKE_BREW_ROOT="$TMP/homebrew" \
SIMPLESUITE_REPO_URL="$FAKE_REPO" \
SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
SIMPLESUITE_INSTALL_FREEBSD_HELPER=require \
SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=require \
FREEBSD_UNMOUNT_HELPER="$HOME/system-libexec/simplefiles-freebsd-unmount" \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
    >"$TMP/install.log"

[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesave" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesearch" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplenote" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebook-mobi" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplechange" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplechange-engine" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/SIMPLECHANGE.md" ]
for image in simplechange.png simplechange-document.png simplechange-ebook.png; do
    [ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/screenshots/$image" ]
done
grep -qx 'search simplesearch' "$SIMPLESUITE_SYSTEM_DATA_DIR/command-abbreviations"
grep -qx 'change simplechange' "$SIMPLESUITE_SYSTEM_DATA_DIR/command-abbreviations"
[ ! -e "$(cat "$HOME/install-stage")" ]
[ ! -e "$HOME/.local/bin" ]
[ ! -L "$SIMPLESUITE_SYSTEM_BIN_DIR/words" ]
[ ! -L "$SIMPLESUITE_SYSTEM_BIN_DIR/cal" ]
[ "$(cat "$SIMPLESUITE_SYSTEM_BIN_DIR/clock")" = unrelated-clock ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplenet" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ ! -e "$HOME/.local/bin/simpleserved" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesuite-uninstall" ]
grep -q '^# frozen SimpleOS daemon$' "$SIMPLESERVE_DAEMON_BINARY"
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/simplewords-typewriter.wav" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/simplewords-typewriter-NOTICE.md" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/install-source" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/install-manifest" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/command-abbreviations" ]
[ ! -e "$HOME/.local/bin/net" ]
[ ! -e "$HOME/.local/bin/serve" ]
[ ! -e "$HOME/.local/bin/suite-uninstall" ]
[ ! -e "$HOME/.local/bin/blue" ]
grep -q '^typewriter_sound=false$' "$HOME/.config/simplewords/config"
grep -q '^typewriter_sound_volume=70$' "$HOME/.config/simplewords/config"
[ -r "$HOME/.config/simplefiles/config" ]
[ -r "$HOME/.config/simplemail/config" ]
[ -r "$HOME/.config/simplenews/config.example" ]
[ -r "$HOME/.config/simplenews/urls.example" ]
[ -x "$HOME/system-libexec/simplefiles-freebsd-unmount" ]
[ ! -e "$HOME/simpleserve-system-verified" ]
[ ! -e "$HOME/dependency-audit-ran" ]
grep -q '^yes$' "$HOME/package-install-ran"
grep -q '^client$' "$HOME/simpleserve-network-role"

HOME="$TMP/macos-home"
export HOME
mkdir -p "$HOME"

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Darwin \
FAKE_BREW_ROOT="$TMP/homebrew" \
SIMPLESUITE_REPO_URL="$FAKE_REPO" \
SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
    >"$TMP/install-macos.log"

[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesave" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesearch" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebrowse-webkitd" ]
grep -q "^# staged build output$" "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebrowse-webkitd"
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplefiles-macos-helper" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplevis-macos-capture" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ ! -e "$HOME/.local/bin/simpleserved" ]
[ ! -e "$HOME/simpleserve-system-verified" ]
[ -r "$SIMPLESUITE_SYSTEM_DATA_DIR/install-source" ]
[ ! -e "$HOME/.local/bin/serve" ]
[ ! -e "$HOME/.local/bin/net" ]
[ ! -e "$HOME/.local/bin/blue" ]
grep -q '^yes$' "$HOME/package-install-ran"
grep -q '^yes$' "$HOME/macos-build-ran"
grep -q '^client$' "$HOME/simpleserve-network-role"

HOME="$TMP/linux-home"
export HOME
mkdir -p "$HOME/.local/bin"
printf '%s\n' stale >"$HOME/.local/bin/simpleblue"
printf '%s\n' unrelated >"$HOME/.local/bin/personal-tool"
chmod 755 "$HOME/.local/bin/simpleblue" "$HOME/.local/bin/personal-tool"

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux \
FAKE_BREW_ROOT="$TMP/homebrew" \
SIMPLESUITE_REPO_URL="$FAKE_REPO" \
SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
FAKE_SERVICE_FAILURE=1 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
    >"$TMP/install-linux.log"

[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesave" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesearch" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleblue" ]
[ ! -L "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleblue" ]
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleblue" "$HOME/simplesuite/build/simpleblue"
[ ! -e "$HOME/.local/bin/simpleblue" ]
[ "$(cat "$HOME/.local/bin/personal-tool")" = unrelated ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ ! -e "$HOME/.local/bin/simpleserved" ]
[ ! -e "$HOME/simpleserve-system-verified" ]
grep -q '^# frozen SimpleOS daemon$' "$SIMPLESERVE_DAEMON_BINARY"
[ ! -e "$HOME/package-install-ran" ]
[ ! -e "$HOME/.local/bin/blue" ]
[ ! -e "$HOME/.local/bin/net" ]
[ ! -e "$HOME/.local/bin/serve" ]
grep -q '^yes$' "$HOME/linux-build-ran"
grep -q '^client$' "$HOME/simpleserve-network-role"

HOME="$TMP/linux-client-home"
export HOME
mkdir -p "$HOME"

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux \
FAKE_BREW_ROOT="$TMP/homebrew" \
SIMPLESUITE_REPO_URL="$FAKE_REPO" \
SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
SIMPLESUITE_NETWORK_ROLE=client \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
    >"$TMP/install-linux-client.log"

[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" ]
[ ! -e "$HOME/.local/bin/simpleserved" ]
[ ! -e "$HOME/.local/bin/serve" ]
grep -q '^client$' "$HOME/simpleserve-network-role"
cmp "$HOME/simplesuite/build/simplemp3" "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3"
grep -qx -- '--prepare' "$HOME/simplemp3-prepare.calls"
grep -qx 'mp3 simplemp3' "$SIMPLESUITE_SYSTEM_DATA_DIR/command-abbreviations"
[ ! -e "$SIMPLESUITE_SYSTEM_BIN_DIR/mp3" ]
[ ! -e "$HOME/simpleserve-system-role-verified" ]

# A failed dependency preparation must leave the installed suite intact.
cp -p "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3" "$TMP/working-simplemp3"
printf '%s\n' '# previous SimpleMP3' >>"$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3"
cp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3" "$TMP/previous-simplemp3"
if PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
   FAKE_UNAME=Linux FAKE_FAIL_MP3_PREPARE=1 \
   SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" SIMPLESUITE_INSTALL_REMINDERS=0 \
       "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/mp3-prepare-failure.log" 2>&1; then
    echo 'install-simplesuite-check: failed SimpleMP3 preparation was accepted' >&2
    exit 1
fi
cmp "$TMP/previous-simplemp3" "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3"
cp -p "$TMP/working-simplemp3" "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemp3"

# Repeated application updates also preserve the daemon when it is unhealthy.
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux FAKE_SERVICE_FAILURE=1 \
SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/reinstall.log"
[ ! -e "$HOME/simpleserve-system-verified" ]
grep -q '^# frozen SimpleOS daemon$' "$SIMPLESERVE_DAEMON_BINARY"

# An unavailable update source must stop; cached installs require an explicit opt-in.
offline_sha=$(git -C "$HOME/simplesuite" rev-parse HEAD)
git -C "$HOME/simplesuite" remote set-url origin "$TMP/unavailable-source"
cp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" "$TMP/before-offline"
if PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
   FAKE_UNAME=Linux SIMPLESUITE_DIR="$HOME/simplesuite" SIMPLESUITE_INSTALL_REMINDERS=0 \
       "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/failed-fetch.log" 2>&1; then
    echo 'install-simplesuite-check: failed upstream fetch was accepted' >&2
    exit 1
fi
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" "$TMP/before-offline"
grep -q 'Cannot refresh SimpleSuite' "$TMP/failed-fetch.log"
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux SIMPLESUITE_DIR="$HOME/simplesuite" SIMPLESUITE_INSTALL_REMINDERS=0 \
SCRIPTORIUM_OFFLINE=1 FAKE_FAIL_MP3_PREPARE=1 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/offline.log" 2>&1
grep -q 'building the existing local checkout' "$TMP/offline.log"
grep -qx -- '--prepare --no-update' "$HOME/simplemp3-prepare.calls"
grep -q 'SimpleMP3 will recheck dependencies at launch' "$TMP/offline.log"
[ "$(git -C "$HOME/simplesuite" rev-parse HEAD)" = "$offline_sha" ]
git -C "$HOME/simplesuite" remote set-url origin "$FAKE_REPO"

# Installation must not invoke a live-service health audit, even in require mode.
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
   FAKE_UNAME=Linux FAKE_SERVICE_FAILURE=1 \
   SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
   SIMPLESUITE_INSTALL_REMINDERS=0 SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=require \
       "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
       >"$TMP/require-unhealthy.log" 2>&1
[ ! -e "$HOME/simpleserve-system-verified" ]
[ ! -e "$HOME/dependency-audit-ran" ]

# Preservation still requires the installed daemon file.
mv "$SIMPLESERVE_DAEMON_BINARY" "$TMP/frozen-daemon"
if PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
   FAKE_UNAME=Linux \
   SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
   SIMPLESUITE_INSTALL_REMINDERS=0 SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=preserve \
       "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
       >"$TMP/missing-daemon.log" 2>&1; then
    echo 'install-simplesuite-check: missing preserved daemon was accepted' >&2
    exit 1
fi
grep -q 'Preserved SimpleServe daemon is missing' "$TMP/missing-daemon.log"
# A normal fresh install must bootstrap the service instead of preserving nothing.
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux SIMPLESUITE_NETWORK_ROLE=client \
SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/first-service.log" 2>&1 || {
        tail -20 "$TMP/first-service.log" >&2
        exit 1
    }
[ -x "$SIMPLESERVE_DAEMON_BINARY" ]
grep -qx installed "$HOME/first-service-installed"
rm "$SIMPLESERVE_DAEMON_BINARY"
mv "$TMP/frozen-daemon" "$SIMPLESERVE_DAEMON_BINARY"

HOME="$TMP/linux-without-simpleserve-home"
export HOME
mkdir -p "$HOME/.local/bin"
printf '%s\n' preserved-client >"$HOME/.local/bin/simpleserve"
printf '%s\n' preserved-daemon >"$HOME/.local/bin/simpleserved"
chmod 755 "$HOME/.local/bin/simpleserve" "$HOME/.local/bin/simpleserved"
printf '%s\n' preserved-system-service >"$HOME/simpleserve-system-verified"

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux \
FAKE_BREW_ROOT="$TMP/homebrew" \
SIMPLESUITE_REPO_URL="$FAKE_REPO" \
SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
SIMPLESUITE_INSTALL_SIMPLESERVE=0 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
    >"$TMP/install-linux-without-simpleserve.log"

[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesave" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesearch" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleblue" ]
grep -q '^preserved-client$' "$HOME/.local/bin/simpleserve"
[ ! -e "$HOME/.local/bin/simpleserved" ]
grep -q '^# frozen SimpleOS daemon$' "$SIMPLESERVE_DAEMON_BINARY"
grep -q '^preserved-system-service$' "$HOME/simpleserve-system-verified"
grep -q '^0$' "$HOME/simpleserve-component-selection"
grep -q '^none$' "$HOME/simpleserve-network-role"
[ ! -e "$HOME/.local/bin/blue" ]
[ ! -e "$HOME/.local/bin/net" ]
[ ! -e "$HOME/.local/bin/serve" ]

# Failure during the build must not publish commands into either command path.
HOME="$TMP/failed-build-home"
export HOME
mkdir -p "$HOME/.local/bin"
printf '%s\n' personal >"$HOME/.local/bin/ytmp3"
cp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" "$TMP/words-before-failure"
cp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemail-fetch" "$TMP/mail-helper-before-failure"
if PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
   FAKE_UNAME=Linux FAKE_FAIL_BUILD=1 \
   SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
   SIMPLESUITE_INSTALL_REMINDERS=0 \
       "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" \
       >"$TMP/failed-build.log" 2>&1; then
    echo 'install-simplesuite-check: failed build was accepted' >&2
    exit 1
fi
[ ! -e "$(cat "$HOME/install-stage")" ]
[ "$(ls -A "$HOME/.local/bin")" = ytmp3 ]
[ "$(cat "$HOME/.local/bin/ytmp3")" = personal ]
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" "$TMP/words-before-failure"
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplemail-fetch" "$TMP/mail-helper-before-failure"
grep -q '^# frozen SimpleOS daemon$' "$SIMPLESERVE_DAEMON_BINARY"

# A SimpleBook-only update must publish its converter and new uninstaller too.
HOME="$TMP/pdf-only-home"
export HOME
mkdir -p "$HOME/.local/bin"
printf '%s\n' old >"$HOME/.local/bin/simplebook-mobi"
rm -f "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebook-mobi"
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
FAKE_UNAME=Linux SIMPLESUITE_PROGRAM_FILTER=simplebook \
SIMPLESUITE_REPO_URL="$FAKE_REPO" SIMPLESUITE_DIR="$HOME/simplesuite" \
SIMPLESUITE_INSTALL_REMINDERS=0 \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/pdf-only.log"
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebook" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebook-mobi" ]
[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/simplesuite-uninstall" ]
[ ! -e "$HOME/.local/bin/simplebook-mobi" ]
grep -q '^# partial PDF build$' "$SIMPLESUITE_SYSTEM_BIN_DIR/simplebook-mobi"
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords" "$TMP/words-before-failure"

HOME="$TMP/ubuntu-home"
export HOME
mkdir -p "$HOME"
printf 'ID="ubuntu"\n' >"$SCRIPTORIUM_OS_RELEASE_FILE"
export SIMPLESERVE_SYSTEM_TEST_MODE=1
export FAKE_UNAME=Linux SIMPLESUITE_REPO_URL="$FAKE_REPO"
export SIMPLESUITE_DIR="$HOME/simplesuite" SIMPLESUITE_INSTALL_REMINDERS=0
printf 'server\n' >"$SCRIPTORIUM_SIMPLESERVE_ROLE_FILE"
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/ubuntu-update.log"
cmp "$SIMPLESERVE_DAEMON_BINARY" "$SIMPLESUITE_DIR/build/simpleserved"
grep -qx server "$HOME/service-installed"
[ ! -e "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserved" ]

printf '%s\n' '#!/bin/sh' '# previous daemon' 'exit 99' >"$SIMPLESERVE_DAEMON_BINARY"
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
SIMPLESUITE_PROGRAM_FILTER=simpleserve \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/ubuntu-filtered.log"
cmp "$SIMPLESERVE_DAEMON_BINARY" "$SIMPLESUITE_DIR/build/simpleserved"
cmp "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleserve" "$SIMPLESUITE_DIR/build/simpleserve"
grep -q '^# partial PDF build$' "$SIMPLESERVE_DAEMON_BINARY"
[ "$(wc -l <"$HOME/service-installed")" -eq 2 ]

PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
SIMPLESUITE_PROGRAM_FILTER=simplebook \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/ubuntu-unrelated.log"
[ "$(wc -l <"$HOME/service-installed")" -eq 2 ]

printf '%s\n' '#!/bin/sh' '# explicitly preserved daemon' 'exit 99' >"$SIMPLESERVE_DAEMON_BINARY"
PATH="$FAKE_BIN:$REAL_GIT_DIR:/usr/local/bin:/usr/bin:/bin" \
SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=preserve \
    "$FAKE_SCRIPTORIUM/scripts/install-simplesuite.sh" >"$TMP/ubuntu-preserve.log"
grep -qx '# explicitly preserved daemon' "$SIMPLESERVE_DAEMON_BINARY"
[ "$(wc -l <"$HOME/service-installed")" -eq 2 ]

echo 'OK staged system commands, cross-platform service defaults, and Ubuntu SimpleServe upgrades'
