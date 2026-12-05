#!/bin/sh
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-arch-unattended.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fixture=$tmp/fixture
fake_bin=$tmp/bin
home=$tmp/home
pacman_log=$tmp/pacman.log
sudo_log=$tmp/sudo.log
network_ready=$tmp/network-ready
mkdir -p "$fixture/scripts" "$fake_bin" "$home"
cp "$repo/scripts/install-missing-packages.sh" "$repo/scripts/install-packages.sh" \
    "$repo/scripts/resolve-simpleserve-role.sh" "$fixture/scripts/"

cat >"$fixture/scripts/detect-platform.sh" <<'EOF'
#!/bin/sh
printf '%s\n' arch
EOF

cat >"$fake_bin/id" <<'EOF'
#!/bin/sh
printf '%s\n' 1000
EOF

cat >"$fake_bin/pkg-config" <<'EOF'
#!/bin/sh
set -eu
[ "${1-}" = --exists ]
[ "${2-}" = avahi-client ]
[ -f "$FAKE_NETWORK_READY" ]
EOF

cat >"$fake_bin/sudo" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$FAKE_SUDO_LOG"
if [ "${1-}" = -n ]; then
    shift
fi
exec "$@"
EOF

cat >"$fake_bin/pacman" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$FAKE_PACMAN_LOG"
[ "$1" = -Q ] && [ -f "$FAKE_NETWORK_READY" ]
EOF

for command_name in \
    avahi-daemon avahi-browse mount.nfs mount.cifs ssh sshd; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$fake_bin/$command_name"
done

chmod 755 "$fixture/scripts"/* "$fake_bin"/*

if HOME="$home" PATH="$fake_bin:/usr/bin:/bin" \
FAKE_NETWORK_READY="$network_ready" FAKE_PACMAN_LOG="$pacman_log" \
FAKE_SUDO_LOG="$sudo_log" SCRIPTORIUM_PACKAGES_SCOPE=network \
SCRIPTORIUM_NONINTERACTIVE=1 SIMPLESUITE_NETWORK_ROLE=client \
    "$fixture/scripts/install-packages.sh" >"$tmp/install.log" 2>&1; then
    echo 'Missing Arch network dependencies were accepted' >&2
    exit 1
fi

grep -q 'Missing: nfs-utils avahi cifs-utils openssh' "$tmp/install.log"
for package in nfs-utils avahi cifs-utils openssh; do
    grep -qx -- "-Q $package" "$pacman_log"
done
[ "$(wc -l < "$pacman_log")" -eq 4 ]
[ ! -e "$sudo_log" ]
touch "$network_ready"
HOME="$home" PATH="$fake_bin:/usr/bin:/bin" FAKE_NETWORK_READY="$network_ready" \
    FAKE_SUDO_LOG="$sudo_log" FAKE_PACMAN_LOG="$pacman_log" \
    SCRIPTORIUM_PACKAGES_SCOPE=network SIMPLESUITE_NETWORK_ROLE=client \
    SCRIPTORIUM_NONINTERACTIVE=1 "$fixture/scripts/install-packages.sh" >"$tmp/recheck.log"
grep -q 'Trident client dependencies already present' "$tmp/recheck.log"
[ "$(wc -l < "$pacman_log")" -eq 4 ]
echo 'OK unattended Arch setup queries missing dependencies and reuses provisioned tools'
