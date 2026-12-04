#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$ROOT/bounded-command.sh"
FAMILY=${SCRIPTORIUM_TAILSCALE_FAMILY:-$("$ROOT/detect-platform.sh")}
HOST_OS=${SCRIPTORIUM_TAILSCALE_HOST_OS:-$(uname -s 2>/dev/null || true)}
TEST_MODE=${SCRIPTORIUM_TAILSCALE_TEST_MODE:-0}
FORCE_INSTALL=${SCRIPTORIUM_TAILSCALE_FORCE_INSTALL:-0}
SYSTEM_ROOT=${SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT:-}
INIT_OVERRIDE=${SCRIPTORIUM_TAILSCALE_INIT:-}
ACCEPT_DNS=${TAILSCALE_ACCEPT_DNS:-0}
AUTH_KEY=${TAILSCALE_AUTH_KEY:-}
AUTH_KEY_FILE=${TAILSCALE_AUTH_KEY_FILE:-}
HOSTNAME_OVERRIDE=${TAILSCALE_HOSTNAME:-}
NONINTERACTIVE=${SCRIPTORIUM_NONINTERACTIVE:-0}
unset TAILSCALE_AUTH_KEY

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-tailscale.XXXXXX")
chmod 0700 "$WORK_DIR"
cleanup() {
    rm -rf -- "$WORK_DIR"
}
trap cleanup EXIT INT TERM

die() {
    printf 'Tailscale setup: %s\n' "$*" >&2
    exit 1
}

run_as_root() {
    if [[ $TEST_MODE == 1 || $(id -u) -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        if [[ $NONINTERACTIVE == 1 ]]; then
            sudo -n "$@"
        else
            sudo "$@"
        fi
    else
        die "root privileges are required, but sudo is unavailable"
    fi
}

bounded_root() {
    local seconds=$1
    shift
    run_as_root bash -c '. "$1"; shift; scriptorium_bounded "$@"' \
        bash "$ROOT/bounded-command.sh" "$seconds" "$@"
}

root_path() {
    printf '%s%s\n' "$SYSTEM_ROOT" "$1"
}

find_brew() {
    local candidate

    if command -v brew >/dev/null 2>&1; then
        command -v brew
        return
    fi
    for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        [[ -x $candidate ]] || continue
        printf '%s\n' "$candidate"
        return
    done
    return 1
}

install_tailscale() {
    # Use only repositories the administrator already configured. Installing a
    # VPN client must not rewrite APT/RPM sources or refresh a rolling system.
    "$ROOT/install-missing-packages.sh" "$FAMILY" tailscale
    hash -r
}

find_tailscale() {
    local candidate

    if command -v tailscale >/dev/null 2>&1; then
        command -v tailscale
        return
    fi
    for candidate in \
        /usr/bin/tailscale /usr/local/bin/tailscale \
        /opt/homebrew/bin/tailscale /usr/local/sbin/tailscale \
        /Applications/Tailscale.app/Contents/MacOS/Tailscale; do
        [[ -x $candidate ]] || continue
        printf '%s\n' "$candidate"
        return
    done
    return 1
}

tailscale_cli() {
    scriptorium_bounded 3 env TAILSCALE_BE_CLI=1 "$TAILSCALE_BIN" "$@"
}

tailscale_ipv4() {
    local address status

    status=$(tailscale_cli status --json 2>/dev/null || true)
    grep -Eq '"BackendState"[[:space:]]*:[[:space:]]*"Running"' <<<"$status" ||
        return 1
    address=$(tailscale_cli ip -4 2>/dev/null | sed -n '1p')
    case $address in
        100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*)
            printf '%s\n' "$address"
            ;;
        *) return 1 ;;
    esac
}

detect_init_system() {
    if [[ -n $INIT_OVERRIDE ]]; then
        printf '%s\n' "$INIT_OVERRIDE"
        return
    fi
    case $HOST_OS in
        Darwin)
            if [[ $TAILSCALE_BIN == /Applications/Tailscale.app/* ]]; then
                printf '%s\n' macapp
            else
                printf '%s\n' macbrew
            fi
            ;;
        FreeBSD) printf '%s\n' freebsd ;;
        Linux)
            if command -v systemctl >/dev/null 2>&1 &&
               [[ -d $(root_path /run/systemd/system) ]]; then
                printf '%s\n' systemd
            elif command -v rc-service >/dev/null 2>&1 &&
                 command -v rc-update >/dev/null 2>&1; then
                printf '%s\n' openrc
            elif command -v sv >/dev/null 2>&1 &&
                 [[ -d $(root_path /etc/sv) ]]; then
                printf '%s\n' runit
            else
                die "no supported service manager was found (systemd, OpenRC, or runit)"
            fi
            ;;
        *) die "no Tailscale service integration is available for $HOST_OS" ;;
    esac
}

ensure_runit_link() {
    local link source current

    source=/etc/sv/tailscaled
    link=$(root_path /var/service/tailscaled)
    [[ -d $(root_path "$source") ]] ||
        die "the Void Tailscale package did not install $source"
    run_as_root install -d -m 0755 "$(root_path /var/service)"
    if run_as_root test -L "$link"; then
        current=$(run_as_root readlink "$link")
        [[ $current == "$source" ]] ||
            die "$link points to $current instead of $source"
    elif run_as_root test -e "$link"; then
        die "$link exists and is not the managed Tailscale service link"
    else
        run_as_root ln -s "$source" "$link"
    fi
}

ensure_tailscale_service() {
    local brew_bin enabled

    case $INIT_SYSTEM in
        systemd)
            if ! bounded_root 10 systemctl is-enabled --quiet tailscaled.service 2>/dev/null; then
                bounded_root 10 systemctl enable tailscaled.service
            fi
            if ! bounded_root 10 systemctl is-active --quiet tailscaled.service; then
                bounded_root 10 systemctl --no-block start tailscaled.service
            fi
            bounded_root 10 systemctl is-active --quiet tailscaled.service ||
                die "tailscaled.service did not become active"
            ;;
        openrc)
            if ! rc-update show default 2>/dev/null |
                grep -Eq '(^|[[:space:]])tailscale([[:space:]]|$)'; then
                bounded_root 10 rc-update add tailscale default >/dev/null
            fi
            if ! bounded_root 10 rc-service tailscale status >/dev/null 2>&1; then
                bounded_root 10 rc-service tailscale start
            fi
            bounded_root 10 rc-service tailscale status >/dev/null 2>&1 ||
                die "the Tailscale OpenRC service did not become active"
            ;;
        runit)
            ensure_runit_link
            if ! bounded_root 10 sv status tailscaled >/dev/null 2>&1; then
                bounded_root 10 sv up tailscaled
            fi
            bounded_root 10 sv status tailscaled >/dev/null 2>&1 ||
                die "the Tailscale runit service did not become active"
            ;;
        freebsd)
            enabled=$(bounded_root 10 sysrc -n tailscaled_enable 2>/dev/null || true)
            [[ $enabled == YES ]] || bounded_root 10 sysrc -q tailscaled_enable=YES
            if ! bounded_root 10 service tailscaled onestatus >/dev/null 2>&1; then
                bounded_root 10 service tailscaled start
            fi
            bounded_root 10 service tailscaled onestatus >/dev/null 2>&1 ||
                die "the Tailscale FreeBSD service did not become active"
            ;;
        macbrew)
            brew_bin=$(find_brew || true)
            [[ -n $brew_bin ]] || die "Homebrew disappeared after installing Tailscale"
            if ! pgrep -x tailscaled >/dev/null 2>&1; then
                if [[ $TEST_MODE == 1 || $(id -u) -eq 0 ]]; then
                    env HOME="$HOME" "$brew_bin" services start tailscale
                elif command -v sudo >/dev/null 2>&1; then
                    if [[ $NONINTERACTIVE == 1 ]]; then
                        sudo -n --preserve-env=HOME "$brew_bin" services start tailscale
                    else
                        sudo --preserve-env=HOME "$brew_bin" services start tailscale
                    fi
                else
                    die "sudo is required to start the Homebrew Tailscale daemon"
                fi
            fi
            ;;
        macapp)
            open -a Tailscale
            ;;
        *) die "unsupported Tailscale service manager: $INIT_SYSTEM" ;;
    esac
}

run_tailscale_up() {
    if [[ $INIT_SYSTEM == macapp ]]; then
        scriptorium_bounded 15 env TAILSCALE_BE_CLI=1 "$TAILSCALE_BIN" "$@"
    else
        bounded_root 15 env TAILSCALE_BE_CLI=1 "$TAILSCALE_BIN" "$@"
    fi
}

case $TEST_MODE in
    0 | 1) ;;
    *) die "SCRIPTORIUM_TAILSCALE_TEST_MODE must be 0 or 1" ;;
esac
case $NONINTERACTIVE in
    0 | 1) ;;
    *) die "SCRIPTORIUM_NONINTERACTIVE must be 0 or 1" ;;
esac
case $FORCE_INSTALL in
    0) ;;
    1)
        [[ $TEST_MODE == 1 ]] ||
            die "SCRIPTORIUM_TAILSCALE_FORCE_INSTALL is only available in test mode"
        ;;
    *) die "SCRIPTORIUM_TAILSCALE_FORCE_INSTALL must be 0 or 1" ;;
esac
case $ACCEPT_DNS in
    0 | false | no) ACCEPT_DNS=false ;;
    1 | true | yes) ACCEPT_DNS=true ;;
    *) die "TAILSCALE_ACCEPT_DNS must be 0 or 1" ;;
esac
[[ -z $SYSTEM_ROOT || $TEST_MODE == 1 ]] ||
    die "SCRIPTORIUM_TAILSCALE_SYSTEM_ROOT is only available in test mode"
[[ -z $AUTH_KEY || -z $AUTH_KEY_FILE ]] ||
    die "use only one of TAILSCALE_AUTH_KEY and TAILSCALE_AUTH_KEY_FILE"
if [[ -n $HOSTNAME_OVERRIDE ]]; then
    [[ ${#HOSTNAME_OVERRIDE} -le 63 &&
       $HOSTNAME_OVERRIDE =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$ ]] ||
        die "TAILSCALE_HOSTNAME must be a valid hostname label"
fi
case $INIT_OVERRIDE in
    '' | systemd | openrc | runit | freebsd | macbrew | macapp) ;;
    *) die "unsupported SCRIPTORIUM_TAILSCALE_INIT value: $INIT_OVERRIDE" ;;
esac

TAILSCALE_BIN=$(find_tailscale || true)
if [[ $FORCE_INSTALL == 1 || -z $TAILSCALE_BIN ]]; then
    printf 'Installing Tailscale for %s from its native trusted package source...\n' "$FAMILY"
    install_tailscale
    TAILSCALE_BIN=$(find_tailscale || true)
fi
[[ -n $TAILSCALE_BIN ]] || die "the tailscale command is unavailable after installation"

# This is the strict no-churn path: do not touch the package database, service,
# identity, or preferences when an already-running node is connected.
connected_ip=$(tailscale_ipv4 || true)
if [[ -n $connected_ip ]]; then
    printf 'Tailscale already connected at %s; preserving its identity and preferences.\n' \
        "$connected_ip"
    exit 0
fi

INIT_SYSTEM=$(detect_init_system)
ensure_tailscale_service

# A previously enrolled but stopped node becomes connected once its daemon starts.
connected_ip=$(tailscale_ipv4 || true)
if [[ -n $connected_ip ]]; then
    printf 'Tailscale reconnected at %s; preserving its identity and preferences.\n' \
        "$connected_ip"
    exit 0
fi

# A remembered identity that is stopped/offline must not be re-enrolled or
# have its preferences reset just to complete an application installation.
status=$(tailscale_cli status --json 2>/dev/null || true)
if ! grep -Eq '"BackendState"[[:space:]]*:[[:space:]]*"NeedsLogin"' <<<"$status" &&
   [[ -z $AUTH_KEY && -z $AUTH_KEY_FILE ]]; then
    printf '%s\n' 'Tailscale is currently unavailable; preserving enrollment and deferring connection.'
    exit 0
fi

up_args=(up "--accept-dns=$ACCEPT_DNS" --timeout=10s)
if [[ -n $HOSTNAME_OVERRIDE ]]; then
    up_args+=("--hostname=$HOSTNAME_OVERRIDE")
fi
if [[ -n $AUTH_KEY ]]; then
    [[ $AUTH_KEY != *[[:space:]]* ]] || die "TAILSCALE_AUTH_KEY contains whitespace"
    printf '%s\n' "$AUTH_KEY" > "$WORK_DIR/auth.key"
    chmod 0600 "$WORK_DIR/auth.key"
    up_args+=("--auth-key=file:$WORK_DIR/auth.key")
elif [[ -n $AUTH_KEY_FILE ]]; then
    [[ $AUTH_KEY_FILE == /* ]] || die "TAILSCALE_AUTH_KEY_FILE must be an absolute path"
    run_as_root test -r "$AUTH_KEY_FILE" ||
        die "cannot read Tailscale auth-key file: $AUTH_KEY_FILE"
    up_args+=("--auth-key=file:$AUTH_KEY_FILE")
elif [[ $TEST_MODE != 1 && ! -t 0 && ! -t 1 ]]; then
    printf '%s\n' 'Tailscale login deferred; run tailscale up when connectivity returns.'
    exit 0
else
    printf '%s\n' \
        'Tailscale needs to join your tailnet.' \
        'Open the login URL printed below on any device and approve this machine.'
fi

if ! run_tailscale_up "${up_args[@]}"; then
    printf '%s\n' 'Tailscale connection deferred; retry tailscale up when connectivity returns.'
    exit 0
fi
connected_ip=$(tailscale_ipv4 || true)
if [[ -z $connected_ip ]]; then
    printf '%s\n' 'Tailscale is configured; connection is pending. Installation can continue.'
    exit 0
fi
printf 'Tailscale connected at %s; SimpleServe remote transport is available.\n' \
    "$connected_ip"
