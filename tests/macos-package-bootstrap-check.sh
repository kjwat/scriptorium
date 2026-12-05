#!/bin/sh
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BASH_BIN=$(command -v bash)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-macos-packages.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fake_bin=$tmp/bin
home=$tmp/home
brew_root=$tmp/homebrew
brew_log=$tmp/brew.log
mkdir -p "$fake_bin" "$home" "$brew_root"

cat >"$fake_bin/uname" <<'EOF'
#!/bin/sh
echo Darwin
EOF

cat >"$fake_bin/sw_vers" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_MACOS_VERSION:-15.5}"
EOF

cat >"$fake_bin/xcode-select" <<'EOF'
#!/bin/sh
[ "${1-}" = -p ] || exit 2
echo /Library/Developer/CommandLineTools
EOF

cat >"$fake_bin/xcrun" <<'EOF'
#!/bin/sh
case "${1-}" in
    --find) echo /usr/bin/clang ;;
    --sdk) printf '%s\n' "${FAKE_SDK_VERSION:-15.5}" ;;
    *) exit 2 ;;
esac
EOF

cat >"$fake_bin/pkg-config" <<'EOF'
#!/bin/sh
case "$*" in *evince-*) exit 1 ;; esac
[ "${1-}" = --exists ]
EOF

cat >"$fake_bin/gmake" <<'EOF'
#!/bin/sh
if [ "${1-}" = --version ]; then
    echo 'GNU Make 4.4'
fi
EOF

cat >"$fake_bin/brew" <<'EOF'
#!/bin/sh
set -eu

case "${1-}" in
    --prefix)
        prefix="$FAKE_BREW_ROOT/${2-}"
        mkdir -p "$prefix/lib/pkgconfig" "$prefix/share/pkgconfig"
        printf '%s\n' "$prefix"
        ;;
    list)
        printf '%s\n' "$*" >>"$FAKE_BREW_LOG"
        [ "${HOMEBREW_NO_AUTO_UPDATE:-}" = 1 ]
        [ "$2" != ffmpeg ]
        ;;
    *)
        echo "unexpected brew arguments: $*" >&2
        exit 2
        ;;
esac
EOF

for command_name in \
    cc c++ simpleplay-core glib-compile-resources fc-match update-desktop-database git pdftotext pandoc zip unzip tar file less fzf links mbsync msmtp \
    calcurse curl rsync nano open launchctl dns-sd mount_nfs nfsd sharing \
    ssh sshd; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$fake_bin/$command_name"
done
find "$fake_bin" -type f -exec chmod 755 {} +

for utility in chmod dirname env grep mkdir mktemp rm tee tr; do
    ln -s "$(command -v "$utility")" "$fake_bin/$utility"
done

if HOME="$home" \
FAKE_BIN="$fake_bin" \
FAKE_BREW_ROOT="$brew_root" \
FAKE_BREW_LOG="$brew_log" \
SCRIPTORIUM_SIMPLESERVE_ROLE_FILE="$tmp/no-existing-role" \
PATH="$fake_bin" \
    "$repo/scripts/install-packages.sh" >"$tmp/install.log" 2>&1; then
    echo 'Missing Homebrew packages were accepted' >&2
    exit 1
fi
grep -q 'Missing: ffmpeg' "$tmp/install.log"
for formula in pkgconf ncurses openssl@3 gtk+3 vte3 pcre2 ffmpeg libsidplayfp; do
    grep -qxF "list $formula" "$brew_log"
done
if grep -Ev '^list ' "$brew_log" || grep -Eq 'fontconfig|adwaita-icon-theme|pulseaudio' "$brew_log"; then exit 1; fi

# Supply the missing runtime as an administrator would, then check the fast path.
for name in python3 pdfinfo pdftohtml pdftoppm c44 djvm djvused djvutxt ddjvu ffprobe ebook-convert calibre-debug soffice; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$fake_bin/$name"
done
printf '%s\n' '#!/bin/sh' 'echo " A....D libmp3lame MP3"' >"$fake_bin/ffmpeg"
find "$fake_bin" -type f -exec chmod 755 {} +
HOME="$home" FAKE_BREW_ROOT="$brew_root" FAKE_BREW_LOG="$brew_log" PATH="$fake_bin" \
    "$repo/scripts/install-packages.sh" >"$tmp/recheck.log"
grep -q 'Package dependencies already present' "$tmp/recheck.log"

HOME="$home" \
FAKE_BIN="$fake_bin" \
FAKE_BREW_ROOT="$brew_root" \
FAKE_BREW_LOG="$brew_log" \
SCRIPTORIUM_SIMPLESERVE_ROLE_FILE="$tmp/no-existing-role" \
PATH="$fake_bin:/usr/bin:/bin" \
    "$BASH_BIN" "$repo/scripts/checkdeps.sh" >"$tmp/checkdeps.log" 2>&1
grep -q 'native WKWebView helper' "$tmp/checkdeps.log"
grep -q 'native Core Audio tap' "$tmp/checkdeps.log"
if grep -Eq 'pactl|parec|pulseaudio' "$tmp/checkdeps.log"; then
    echo 'macos-package-bootstrap-check: macOS dependency report requested PulseAudio tooling' >&2
    exit 1
fi

install_count=$(wc -l <"$brew_log" | tr -d ' ')
rm -f "$fake_bin/pdftohtml"
set +e
HOME="$home" \
FAKE_BIN="$fake_bin" \
FAKE_BREW_ROOT="$brew_root" \
FAKE_BREW_LOG="$brew_log" \
FAKE_MACOS_VERSION=13.6 \
SCRIPTORIUM_SIMPLESERVE_ROLE_FILE="$tmp/no-existing-role" \
PATH="$fake_bin:/usr/bin:/bin" \
    "$repo/scripts/install-packages.sh" >"$tmp/old-macos.log" 2>&1
old_status=$?
set -e
[ "$old_status" -ne 0 ]
grep -q 'requires macOS 14.2 or newer' "$tmp/old-macos.log"
[ "$(wc -l <"$brew_log" | tr -d ' ')" -eq "$install_count" ]

echo 'OK Scriptorium detects macOS and reports missing Homebrew dependencies'
