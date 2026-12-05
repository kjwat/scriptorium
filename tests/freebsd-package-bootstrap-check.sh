#!/bin/sh
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-freebsd-packages.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fixture=$tmp/fixture
fake_bin=$tmp/bin
home=$tmp/home
pkg_log=$tmp/pkg.log
js_ready=$tmp/simplebrowse-js-ready
mkdir -p "$fixture/scripts" "$fake_bin" "$home"
cp "$repo/scripts/install-missing-packages.sh" "$repo/scripts/install-packages.sh" \
    "$repo/scripts/resolve-simpleserve-role.sh" "$fixture/scripts/"

cat >"$fixture/scripts/detect-platform.sh" <<'EOF'
#!/bin/sh
printf '%s\n' freebsd
EOF

cat >"$fake_bin/uname" <<'EOF'
#!/bin/sh
printf '%s\n' FreeBSD
EOF

cat >"$fake_bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF

cat >"$fake_bin/pkg" <<'EOF'
#!/bin/sh
set -eu
case "${1-}" in
    info)
        [ "$2" = -e ]
        printf '%s\n' "$*" >>"$FAKE_PKG_LOG"
        [ "$3" != webkit2-gtk_41 ] || [ -f "$FAKE_JS_READY" ]
        ;;
    *)
        echo "unexpected pkg arguments: $*" >&2
        exit 2
        ;;
esac
EOF

cat >"$fake_bin/pkg-config" <<'EOF'
#!/bin/sh
[ "${1-}" = --exists ]
EOF

cat >"$fake_bin/gmake" <<'EOF'
#!/bin/sh
if [ "${1-}" = --version ]; then
    printf '%s\n' 'GNU Make 4.4'
fi
EOF

cat >"$fake_bin/python3" <<'EOF'
#!/bin/sh
[ -f "$FAKE_JS_READY" ]
EOF

for command_name in \
    cc c++ simpleplay-core glib-compile-resources fc-match update-desktop-database git ebook-convert calibre-debug soffice pdfinfo pdftohtml pdftoppm \
    c44 djvm djvused djvutxt ddjvu pdftotext pandoc zip unzip tar file less fzf links mbsync \
    msmtp calcurse curl rsync nano crontab xdg-open gio umount bsdisks \
    e2fsck exfatfsck mount.exfat ntfsfix ifconfig route wpa_cli xclip pactl \
    parec avahi-daemon avahi-browse avahi-publish-service mount_nfs blkid nfsd \
    ssh sshd; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$fake_bin/$command_name"
done

for utility in awk chmod cmp dirname env grep id mktemp rm sed stat tee; do
    ln -s "$(command -v "$utility")" "$fake_bin/$utility"
done
find "$fixture/scripts" "$fake_bin" -type f -exec chmod 755 {} +

if HOME="$home" FAKE_PKG_LOG="$pkg_log" FAKE_JS_READY="$js_ready" \
PATH="$fake_bin" SIMPLESUITE_NETWORK_ROLE=server \
    "$fixture/scripts/install-packages.sh" >"$tmp/install.log" 2>&1; then
    echo 'Missing FreeBSD dependencies were accepted' >&2
    exit 1
fi
grep -q 'Missing: webkit2-gtk_41' "$tmp/install.log"
for package_name in calibre libreoffice djvulibre devel/py-pygobject webkit2-gtk_41 avahi-app e2fsprogs sudo fzf \
    gtk3 evince vte3 pcre2 ffmpeg sdl2 libass fluidsynth libsidplayfp json-glib fluid-soundfont; do
    grep -qxF "info -e $package_name" "$pkg_log"
done
if grep -v '^info -e ' "$pkg_log"; then exit 1; fi
touch "$js_ready"
: >"$pkg_log"
HOME="$home" FAKE_PKG_LOG="$pkg_log" FAKE_JS_READY="$js_ready" \
PATH="$fake_bin" SIMPLESUITE_NETWORK_ROLE=server \
    "$fixture/scripts/install-packages.sh" >"$tmp/recheck.log" 2>&1
[ "$(cat "$pkg_log")" = "info -e gvfs" ] || {
    echo 'freebsd-package-bootstrap-check: verified runtime triggered another pkg transaction' >&2
    exit 1
}
grep -q 'Package dependencies already present' "$tmp/recheck.log"

echo 'OK FreeBSD reports missing packages and reuses provisioned SimpleBrowse JavaScript and Trident dependencies'
