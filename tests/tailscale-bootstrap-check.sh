#!/bin/bash
set -euo pipefail

SOURCE_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-tailscale-check.XXXXXX")
trap 'rm -rf -- "$TEST_ROOT"' EXIT HUP INT TERM

FAKE_BIN=$TEST_ROOT/bin
SYSTEM_ROOT=$TEST_ROOT/system-root
STATE=$TEST_ROOT/tailscale-active
SYSTEMD_STATE=$TEST_ROOT/systemd
SYSTEMCTL_LOG=$TEST_ROOT/systemctl.log
APT_LOG=$TEST_ROOT/apt.log
UP_LOG=$TEST_ROOT/up.log
CURL_LOG=$TEST_ROOT/curl.log
mkdir -p "$FAKE_BIN" "$SYSTEM_ROOT/etc" "$SYSTEMD_STATE"

cat > "$TEST_ROOT/os-release" <<'EOF'
ID=debian
VERSION_CODENAME=trixie
EOF

cat > "$FAKE_BIN/curl" <<'EOF'
#!/bin/bash
set -euo pipefail
output=
url=
while (($#)); do
    case $1 in
        --output)
            shift
            output=$1
            ;;
        http*) url=$1 ;;
    esac
    shift
done
printf '%s\n' "$url" >> "$FAKE_CURL_LOG"
exit 2  # Installer must use the configured package sources.
EOF

cat > "$FAKE_BIN/install" <<'EOF'
#!/bin/bash
set -euo pipefail
args=()
while (($#)); do
    case $1 in
        -o|-g)
            shift
            ;;
        *) args+=("$1") ;;
    esac
    shift
done
exec /usr/bin/install "${args[@]}"
EOF

cat > "$TEST_ROOT/tailscale-template" <<'EOF'
#!/bin/bash
set -euo pipefail
case ${1:-} in
    status)
        if [[ -f $FAKE_TAILSCALE_STATE ]]; then
            printf '%s\n' '{"BackendState":"Running"}'
        else
            printf '%s\n' '{"BackendState":"NeedsLogin"}'
        fi
        ;;
    ip)
        [[ -f $FAKE_TAILSCALE_STATE ]] && printf '%s\n' '100.100.10.20'
        ;;
    up)
        printf '%s\n' "$*" >> "$FAKE_UP_LOG"
        auth_file=
        for argument in "$@"; do
            case $argument in
                --auth-key=file:*) auth_file=${argument#--auth-key=file:} ;;
            esac
        done
        if [[ -n ${FAKE_EXPECTED_AUTH_KEY:-} ]]; then
            [[ -n $auth_file ]]
            [[ $(<"$auth_file") == "$FAKE_EXPECTED_AUTH_KEY" ]]
        fi
        touch "$FAKE_TAILSCALE_STATE"
        ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/apt-get" <<'EOF'
#!/bin/bash
set -euo pipefail
printf '%s\n' "$*" >> "$FAKE_APT_LOG"
exit 2
EOF

cat > "$FAKE_BIN/dpkg-query" <<'EOF'
#!/bin/bash
set -eu
[[ $* == '-W -f=${db:Status-Status} tailscale' ]]
printf '%s\n' "$*" >> "$FAKE_QUERY_LOG"
printf installed
EOF

cat > "$FAKE_BIN/systemctl" <<'EOF'
#!/bin/bash
set -euo pipefail
[[ ${1:-} != --no-block ]] || shift
printf '%s\n' "$*" >> "$FAKE_SYSTEMCTL_LOG"
case ${1:-} in
    is-enabled) [[ -f $FAKE_SYSTEMD_STATE/enabled ]] ;;
    enable) touch "$FAKE_SYSTEMD_STATE/enabled" ;;
    is-active) [[ -f $FAKE_SYSTEMD_STATE/active ]] ;;
    start) touch "$FAKE_SYSTEMD_STATE/active" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/package-manager" <<'EOF'
#!/bin/bash
set -euo pipefail
printf '%s\t%s\n' "$(basename "$0")" "$*" >> "$FAKE_PACKAGE_LOG"
case "$(basename "$0"):$*" in
    'rpm:-q --whatprovides tailscale'|'pacman:-Q tailscale'|'apk:info -e tailscale'|\
    'xbps-query:tailscale'|'pkg:info -e tailscale') exit 0 ;;
    *) exit 2 ;;
esac
EOF
for package_manager in rpm dnf pacman apk xbps-query xbps-install zypper pkg; do
    ln -s package-manager "$FAKE_BIN/$package_manager"
done

cat > "$FAKE_BIN/rc-update" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'rc-update\t%s\n' "$*" >> "$FAKE_SERVICE_LOG"
case ${1:-} in
    show) [[ ! -f $FAKE_OPENRC_STATE/enabled ]] || echo ' tailscale | default' ;;
    add) touch "$FAKE_OPENRC_STATE/enabled" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/rc-service" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'rc-service\t%s\n' "$*" >> "$FAKE_SERVICE_LOG"
case ${2:-} in
    status) [[ -f $FAKE_OPENRC_STATE/active ]] ;;
    start) touch "$FAKE_OPENRC_STATE/active" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/sv" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'sv\t%s\n' "$*" >> "$FAKE_SERVICE_LOG"
case ${1:-} in
    status) [[ -f $FAKE_RUNIT_STATE/active ]] ;;
    up) touch "$FAKE_RUNIT_STATE/active" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/sysrc" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'sysrc\t%s\n' "$*" >> "$FAKE_SERVICE_LOG"
case $* in
    '-n tailscaled_enable') [[ ! -f $FAKE_FREEBSD_STATE/enabled ]] || echo YES ;;
    '-q tailscaled_enable=YES') touch "$FAKE_FREEBSD_STATE/enabled" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/service" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'service\t%s\n' "$*" >> "$FAKE_SERVICE_LOG"
case ${2:-} in
    onestatus) [[ -f $FAKE_FREEBSD_STATE/active ]] ;;
    start) touch "$FAKE_FREEBSD_STATE/active" ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/brew" <<'EOF'
#!/bin/bash
set -euo pipefail
printf 'brew\t%s\n' "$*" >> "$FAKE_PACKAGE_LOG"
case ${1:-} in
    list)
        [[ ${HOMEBREW_NO_AUTO_UPDATE:-} == 1 && $2 == tailscale ]]
        ;;
    services)
        [[ ${2:-} == start && ${3:-} == tailscale ]]
        touch "$FAKE_MAC_STATE/active"
        ;;
    *) exit 2 ;;
esac
EOF

cat > "$FAKE_BIN/pgrep" <<'EOF'
#!/bin/bash
set -euo pipefail
[[ $* == '-x tailscaled' ]]
[[ -f $FAKE_MAC_STATE/active ]]
EOF
chmod 0755 "$FAKE_BIN"/* "$TEST_ROOT/tailscale-template"

AUTH_FILE=$TEST_ROOT/auth.key
printf '%s\n' 'tskey-auth-fixture' > "$AUTH_FILE"
chmod 0600 "$AUTH_FILE"

cp "$TEST_ROOT/tailscale-template" "$FAKE_BIN/tailscale"
export FAKE_QUERY_LOG="$TEST_ROOT/query.log"
export FAKE_APT_LOG="$APT_LOG"
: > "$APT_LOG"
: > "$CURL_LOG"
export FAKE_BIN
export FAKE_CURL_LOG="$CURL_LOG"
export FAKE_EXPECTED_AUTH_KEY=tskey-auth-fixture
export FAKE_SYSTEMD_STATE="$SYSTEMD_STATE"
export FAKE_SYSTEMCTL_LOG="$SYSTEMCTL_LOG"
export FAKE_TAILSCALE_STATE="$STATE"
export FAKE_TAILSCALE_TEMPLATE="$TEST_ROOT/tailscale-template"
export FAKE_UP_LOG="$UP_LOG"

PATH="$FAKE_BIN:/usr/bin:/bin" \
SCRIPTORIUM_TAILSCALE_FAMILY=debian \
SCRIPTORIUM_TAILSCALE_FORCE_INSTALL=1 \
SCRIPTORIUM_TAILSCALE_INIT=systemd \
SCRIPTORIUM_TAILSCALE_OS_RELEASE="$TEST_ROOT/os-release" \
SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$SYSTEM_ROOT" \
SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
TAILSCALE_AUTH_KEY_FILE="$AUTH_FILE" \
    "$SOURCE_ROOT/scripts/setup-tailscale.sh" > "$TEST_ROOT/first.out"

[[ $(wc -l < "$FAKE_QUERY_LOG") -eq 1 ]]
[[ ! -s $APT_LOG && ! -s $CURL_LOG ]]
grep -q '^up --accept-dns=false --timeout=10s --auth-key=file:' "$UP_LOG"
if grep -q 'tskey-auth-fixture' "$UP_LOG" "$TEST_ROOT/first.out"; then
    printf 'tailscale-bootstrap-check: auth key leaked into output or argv log\n' >&2
    exit 1
fi
grep -q 'Tailscale connected at 100.100.10.20' "$TEST_ROOT/first.out"
test -f "$SYSTEMD_STATE/enabled"
test -f "$SYSTEMD_STATE/active"
[[ ! -e $SYSTEM_ROOT/usr/share/keyrings/tailscale-archive-keyring.gpg ]]
[[ ! -e $SYSTEM_ROOT/etc/apt/sources.list.d/tailscale.list ]]

up_lines=$(wc -l < "$UP_LOG")
service_mutations=$(grep -Ec '^(enable|start) ' "$SYSTEMCTL_LOG")
PATH="$FAKE_BIN:/usr/bin:/bin" \
SCRIPTORIUM_TAILSCALE_FAMILY=debian \
SCRIPTORIUM_TAILSCALE_INIT=systemd \
SCRIPTORIUM_TAILSCALE_OS_RELEASE="$TEST_ROOT/os-release" \
SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$SYSTEM_ROOT" \
SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
TAILSCALE_AUTH_KEY_FILE="$AUTH_FILE" \
    "$SOURCE_ROOT/scripts/setup-tailscale.sh" > "$TEST_ROOT/second.out"
[[ $(wc -l < "$FAKE_QUERY_LOG") -eq 1 ]]
[[ ! -s $APT_LOG && ! -s $CURL_LOG ]]
test "$(wc -l < "$UP_LOG")" -eq "$up_lines"
test "$(grep -Ec '^(enable|start) ' "$SYSTEMCTL_LOG")" -eq "$service_mutations"
grep -q 'preserving its identity and preferences' "$TEST_ROOT/second.out"

rm -f "$STATE"
export FAKE_EXPECTED_AUTH_KEY=tskey-environment-fixture
PATH="$FAKE_BIN:/usr/bin:/bin" \
SCRIPTORIUM_TAILSCALE_FAMILY=debian \
SCRIPTORIUM_TAILSCALE_INIT=systemd \
SCRIPTORIUM_TAILSCALE_OS_RELEASE="$TEST_ROOT/os-release" \
SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$SYSTEM_ROOT" \
SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
TAILSCALE_AUTH_KEY=tskey-environment-fixture \
    "$SOURCE_ROOT/scripts/setup-tailscale.sh" > "$TEST_ROOT/environment.out"
if grep -q 'tskey-environment-fixture' "$UP_LOG" "$TEST_ROOT/environment.out"; then
    printf 'tailscale-bootstrap-check: environment auth key leaked into output or argv log\n' >&2
    exit 1
fi

rm -f "$STATE"
export FAKE_EXPECTED_AUTH_KEY=
up_lines=$(wc -l < "$UP_LOG")
PATH="$FAKE_BIN:/usr/bin:/bin" \
SCRIPTORIUM_TAILSCALE_FAMILY=debian \
SCRIPTORIUM_TAILSCALE_INIT=systemd \
SCRIPTORIUM_TAILSCALE_OS_RELEASE="$TEST_ROOT/os-release" \
SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$SYSTEM_ROOT" \
SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
    "$SOURCE_ROOT/scripts/setup-tailscale.sh" > "$TEST_ROOT/browser-login.out"
test "$(wc -l < "$UP_LOG")" -eq "$((up_lines + 1))"
test "$(tail -n 1 "$UP_LOG")" = 'up --accept-dns=false --timeout=10s'
grep -q 'Open the login URL printed below' "$TEST_ROOT/browser-login.out"
grep -q 'Tailscale connected at 100.100.10.20' "$TEST_ROOT/browser-login.out"

run_platform_case() {
    local family=$1 init=$2 host_os=$3 release_contents=$4
    local package_pattern=$5 service_pattern=$6
    local case_root=$TEST_ROOT/matrix-$family
    local case_system=$case_root/system case_output=$case_root/output

    mkdir -p "$case_system/etc" "$case_root/systemd" "$case_root/openrc" \
        "$case_root/runit" "$case_root/freebsd" "$case_root/mac"
    printf '%b\n' "$release_contents" > "$case_root/os-release"
    if [[ $init == runit ]]; then
        mkdir -p "$case_system/etc/sv/tailscaled"
    fi
    rm -f "$case_root/tailscale-active"
    : > "$case_root/package.log"
    : > "$case_root/service.log"
    : > "$case_root/up.log"
    : > "$case_root/curl.log"

    export FAKE_CURL_LOG="$case_root/curl.log"
    export FAKE_EXPECTED_AUTH_KEY=tskey-auth-fixture
    export FAKE_FREEBSD_STATE="$case_root/freebsd"
    export FAKE_MAC_STATE="$case_root/mac"
    export FAKE_OPENRC_STATE="$case_root/openrc"
    export FAKE_PACKAGE_LOG="$case_root/package.log"
    export FAKE_RUNIT_STATE="$case_root/runit"
    export FAKE_SERVICE_LOG="$case_root/service.log"
    export FAKE_SYSTEMD_STATE="$case_root/systemd"
    export FAKE_SYSTEMCTL_LOG="$case_root/service.log"
    export FAKE_TAILSCALE_STATE="$case_root/tailscale-active"
    export FAKE_UP_LOG="$case_root/up.log"

    PATH="$FAKE_BIN:/usr/bin:/bin" \
    SCRIPTORIUM_TAILSCALE_FAMILY="$family" \
    SCRIPTORIUM_TAILSCALE_FORCE_INSTALL=1 \
    SCRIPTORIUM_TAILSCALE_HOST_OS="$host_os" \
    SCRIPTORIUM_TAILSCALE_INIT="$init" \
    SCRIPTORIUM_TAILSCALE_OS_RELEASE="$case_root/os-release" \
    SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$case_system" \
    SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
    TAILSCALE_AUTH_KEY_FILE="$AUTH_FILE" \
        "$SOURCE_ROOT/scripts/setup-tailscale.sh" > "$case_output"

    [[ ! -s $case_root/curl.log ]]
    grep -Eq "$package_pattern" "$case_root/package.log"
    if [[ -n $service_pattern ]]; then
        grep -Eq "$service_pattern" "$case_root/service.log"
    fi
    grep -q '^up --accept-dns=false --timeout=10s --auth-key=file:' "$case_root/up.log"
    grep -q 'Tailscale connected at 100.100.10.20' "$case_output"
}

run_platform_case fedora systemd Linux 'ID=fedora' \
    '^rpm[[:space:]]+-q --whatprovides tailscale$' '^start tailscaled.service$'
run_platform_case arch systemd Linux 'ID=arch' \
    '^pacman[[:space:]]+-Q tailscale$' '^start tailscaled.service$'
run_platform_case alpine openrc Linux 'ID=alpine' \
    '^apk[[:space:]]+info -e tailscale$' '^rc-service[[:space:]]+tailscale start$'
run_platform_case void runit Linux 'ID=void' \
    '^xbps-query[[:space:]]+tailscale$' '^sv[[:space:]]+up tailscaled$'
run_platform_case suse systemd Linux 'ID=opensuse-tumbleweed' \
    '^rpm[[:space:]]+-q --whatprovides tailscale$' '^start tailscaled.service$'
run_platform_case freebsd freebsd FreeBSD 'ID=freebsd' \
    '^pkg[[:space:]]+info -e tailscale$' '^service[[:space:]]+tailscaled start$'
run_platform_case macos macbrew Darwin 'ID=macos' \
    '^brew[[:space:]]+list tailscale$' ''
grep -q '^brew[[:space:]]\+services start tailscale$' \
    "$TEST_ROOT/matrix-macos/package.log"

grep -q 'choose_tailscale_component' "$SOURCE_ROOT/install.sh"
grep -q 'scripts/setup-tailscale.sh' "$SOURCE_ROOT/install.sh"
! grep -q 'SimpleServe LAN and Tailscale transports are active' "$SOURCE_ROOT/install.sh"

# An enrolled node can be offline or its local daemon can stop responding.
# Neither situation should reset identity/preferences or fail installation.
cat > "$FAKE_BIN/tailscale" <<'EOF'
#!/bin/sh
if [ "$1" = up ]; then
    printf unexpected-up >>"$FAKE_UP_LOG"
    exit 1
fi
if [ "${FAKE_TAILSCALE_HANG:-0}" = 1 ]; then
    exec sleep 30
fi
printf '%s\n' '{"BackendState":"Stopped"}'
EOF
chmod 755 "$FAKE_BIN/tailscale"
for hanging in 0 1; do
    before_up=$(wc -l < "$FAKE_UP_LOG")
    PATH="$FAKE_BIN:/usr/bin:/bin" FAKE_TAILSCALE_HANG=$hanging \
    SCRIPTORIUM_TAILSCALE_FAMILY=debian SCRIPTORIUM_TAILSCALE_HOST_OS=Linux \
    SCRIPTORIUM_TAILSCALE_INIT=systemd SCRIPTORIUM_TAILSCALE_TEST_MODE=1 \
    SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT="$SYSTEM_ROOT" \
        "$SOURCE_ROOT/scripts/setup-tailscale.sh" >"$TEST_ROOT/offline-$hanging.out"
    grep -q 'preserving enrollment and deferring connection' "$TEST_ROOT/offline-$hanging.out"
    test "$(wc -l < "$FAKE_UP_LOG")" -eq "$before_up"
done

printf 'OK Tailscale reuses installed packages, enrolls, and preserves active nodes across every Trident platform\n'
