#!/bin/sh
sh "$(dirname -- "$0")/require-platform.sh" "$(dirname -- "$0")" scriptorium || exit $?
# shellcheck shell=bash

# Alpine and FreeBSD base installations do not include Bash. Keep this bootstrap in
# POSIX sh so ./install.sh can install Bash before the Bash implementation
# below is parsed.
# The marker also forces macOS /bin/sh (Bash in POSIX mode) to re-exec as Bash.
if [ "${SCRIPTORIUM_BASH_BOOTSTRAPPED_PID:-}" != "$$" ] ||
   [ -z "${BASH_VERSION:-}" ]; then
    if ! command -v bash >/dev/null 2>&1; then
        bootstrap_root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
        case $(uname -s 2>/dev/null || true) in
            FreeBSD) bootstrap_family=freebsd ;;
            *)
                if command -v apk >/dev/null 2>&1; then
                    bootstrap_family=alpine
                else
                    printf 'Bash is required; provision it separately, then rerun ./install.sh.\n' >&2
                    exit 1
                fi
                ;;
        esac
        /bin/sh "$bootstrap_root/scripts/install-missing-packages.sh" "$bootstrap_family" bash || exit $?
    fi
    if ! command -v bash >/dev/null 2>&1; then
        printf 'Bash installation completed, but bash is still unavailable on PATH.\n' >&2
        exit 1
    fi
    hash -r 2>/dev/null || true
    SCRIPTORIUM_BASH_BOOTSTRAPPED_PID=$$
    export SCRIPTORIUM_BASH_BOOTSTRAPPED_PID
    exec bash "$0" "$@"
fi
unset SCRIPTORIUM_BASH_BOOTSTRAPPED_PID

set -euo pipefail

SCRIPTORIUM_NONINTERACTIVE=${SCRIPTORIUM_NONINTERACTIVE:-0}
case $SCRIPTORIUM_NONINTERACTIVE in
    0 | 1) ;;
    *)
        printf 'SCRIPTORIUM_NONINTERACTIVE must be 0 or 1.\n' >&2
        exit 2
        ;;
esac
export SCRIPTORIUM_NONINTERACTIVE
if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
    # Never let Git turn a supposedly unattended install into a credential
    # prompt. Public repositories still clone normally, and configured
    # credential helpers continue to work.
    export GIT_TERMINAL_PROMPT=0
fi

TAILSCALE_AUTH_KEY_VALUE=${TAILSCALE_AUTH_KEY:-}
unset TAILSCALE_AUTH_KEY

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
. "$ROOT/scripts/bounded-command.sh"
. "$ROOT/scripts/refresh-scriptorium.sh"
# Update the installation instructions before selecting packages or programs.
# A changed installer re-execs here, before any machine state is modified.
refresh_scriptorium "$@"
HOST_OS="$(uname -s 2>/dev/null || true)"
SIMPLESUITE_SYSTEM_BIN_DIR=${SIMPLESUITE_SYSTEM_BIN_DIR:-/usr/local/bin}
SIMPLESUITE_SYSTEM_DATA_DIR=${SIMPLESUITE_SYSTEM_DATA_DIR:-/usr/local/share/simplesuite}
for destination in "$SIMPLESUITE_SYSTEM_BIN_DIR" "$SIMPLESUITE_SYSTEM_DATA_DIR"; do
    case "$destination" in
        "$HOME/.local"|"$HOME/.local/"*)
            printf 'SimpleSuite belongs in /usr/local; refusing a user-local installation.\n' >&2
            exit 2
            ;;
    esac
done
export SIMPLESUITE_SYSTEM_DATA_DIR
SIMPLESERVE_DAEMON_BINARY=${SIMPLESERVE_DAEMON_BINARY:-/usr/local/sbin/simpleserved}
export SIMPLESUITE_SYSTEM_BIN_DIR SIMPLESERVE_DAEMON_BINARY
. "$ROOT/scripts/simple-programs.sh"
. "$ROOT/scripts/bounded-command.sh"

declare -a SHELL_RC_FILES=("$HOME/.bashrc")
ACTIVE_SHELL_RC_NAME=.bashrc
ACTIVE_SHELL_COMMAND=bash
if [[ ${SHELL:-} == */zsh || ${SHELL:-} == zsh ]]; then
    SHELL_RC_FILES+=("$HOME/.zshrc")
    ACTIVE_SHELL_RC_NAME=.zshrc
    ACTIVE_SHELL_COMMAND="${SHELL:-zsh}"
elif [[ ${SHELL:-} == */fish || ${SHELL:-} == fish ]]; then
    SHELL_RC_FILES+=("$HOME/.config/fish/conf.d/scriptorium.fish")
    ACTIVE_SHELL_RC_NAME=.config/fish/conf.d/scriptorium.fish
    ACTIVE_SHELL_COMMAND="${SHELL:-fish}"
fi

say() { printf '\n==> %s\n' "$*"; }
warn() { printf '\n!! %s\n' "$*" >&2; }

detect_existing_network_role() {
    local role_file=${SCRIPTORIUM_SIMPLESERVE_ROLE_FILE:-/etc/simpleserve-role}
    local legacy_daemon=${SCRIPTORIUM_LEGACY_SIMPLESERVE_DAEMON:-/usr/local/sbin/simpleserved}
    local existing status cli

    if [[ -e $role_file ]]; then
        if [[ ! -r $role_file ]]; then
            warn "Cannot read the existing SimpleServe role: $role_file"
            return 2
        fi
        existing=$(tr -d '[:space:]' <"$role_file")
        case $existing in
            client | server)
                printf '%s\n' "$existing"
                return 0
                ;;
            *)
                warn "$role_file must contain exactly client or server."
                return 2
                ;;
        esac
    fi

    for cli in "$HOME/.local/bin/simpleserve" "$(command -v simpleserve 2>/dev/null || true)"; do
        [[ -n $cli && -x $cli ]] || continue
        status=$(scriptorium_bounded 3 "$cli" status 2>/dev/null || true)
        case $status in
            *'Role: client (mount only)'* | *'Roles: client'*)
                printf '%s\n' client
                return 0
                ;;
            *'Role: server (publish + mount)'* | *'Roles: server'*)
                printf '%s\n' server
                return 0
                ;;
        esac
    done

    # Before explicit roles existed, every installed daemon was publisher-capable.
    if [[ -x $legacy_daemon ]]; then
        printf '%s\n' server
        return 0
    fi
    return 1
}

choose_network_role() {
    local requested answer existing_status platform_family platform_supported=0

    case "$HOST_OS" in
        Darwin | FreeBSD | Linux) ;;
        *)
            SCRIPTORIUM_NETWORK_ROLE=none
            SIMPLESUITE_NETWORK_ROLE=none
            SIMPLESUITE_INSTALL_SIMPLESERVE=0
            export SCRIPTORIUM_NETWORK_ROLE SIMPLESUITE_NETWORK_ROLE \
                SIMPLESUITE_INSTALL_SIMPLESERVE
            return
            ;;
    esac

    platform_family=$($ROOT/scripts/detect-platform.sh)
    case $platform_family in
        debian | arch | fedora | alpine | void | suse | freebsd | macos)
            platform_supported=1
            ;;
    esac
    [[ $platform_supported -eq 1 ]] || {
        warn "Keelan's Networking Trident does not support this platform."
        exit 2
    }

    if [[ -n ${SCRIPTORIUM_NETWORK_ROLE+x} ]]; then
        requested=$SCRIPTORIUM_NETWORK_ROLE
    elif [[ -n ${SIMPLESUITE_NETWORK_ROLE+x} ]]; then
        requested=$SIMPLESUITE_NETWORK_ROLE
    elif [[ -n ${SIMPLESUITE_INSTALL_SIMPLESERVE+x} ]]; then
        case $SIMPLESUITE_INSTALL_SIMPLESERVE in
            0) requested=none ;;
            1)
                set +e
                requested=$(detect_existing_network_role)
                existing_status=$?
                set -e
                case $existing_status in
                    0) ;;
                    1) requested=client ;;
                    *) exit "$existing_status" ;;
                esac
                ;;
            *)
                warn "SIMPLESUITE_INSTALL_SIMPLESERVE must be 0 or 1."
                exit 2
                ;;
        esac
    else
        set +e
        requested=$(detect_existing_network_role)
        existing_status=$?
        set -e
        case $existing_status in
            0)
                printf '\nPreserving existing Trident role: %s.\n' "$requested"
                ;;
            1)
                if [[ ${SCRIPTORIUM_NONINTERACTIVE:-0} == 1 ]]; then
                    warn "An unattended install needs SCRIPTORIUM_NETWORK_ROLE=client, server, or none."
                    exit 2
                fi
                printf "\nJoin Keelan's Networking Trident? [Y/n] "
                IFS= read -r answer || answer=
                case $answer in
                    '' | y | Y | yes | YES) requested=client ;;
                    n | N | no | NO) requested=none ;;
                    *)
                        warn "Trident selection must be yes or no."
                        exit 2
                        ;;
                esac
                ;;
            *) exit "$existing_status" ;;
        esac
    fi
    case "$requested" in
        client)
            SIMPLESUITE_INSTALL_SIMPLESERVE=1
            printf 'Trident client selected: this machine can discover and mount shares, but cannot publish them.\n'
            ;;
        server)
            SIMPLESUITE_INSTALL_SIMPLESERVE=1
            printf 'Trident server selected: this machine can publish and mount shares.\n'
            ;;
        none)
            SIMPLESUITE_INSTALL_SIMPLESERVE=0
            printf 'Trident skipped; any existing installation will be left unchanged.\n'
            ;;
        *)
            warn "SCRIPTORIUM_NETWORK_ROLE must be none, client, or server."
            exit 2
            ;;
    esac
    SCRIPTORIUM_NETWORK_ROLE=$requested
    SIMPLESUITE_NETWORK_ROLE=$requested
    export SCRIPTORIUM_NETWORK_ROLE SIMPLESUITE_NETWORK_ROLE \
        SIMPLESUITE_INSTALL_SIMPLESERVE
}

choose_tailscale_component() {
    local requested platform_family platform_supported=0

    platform_family=$("$ROOT/scripts/detect-platform.sh")
    case $platform_family in
        debian | arch | fedora | alpine | void | suse | freebsd | macos)
            platform_supported=1
            ;;
    esac
    if [[ -n ${SCRIPTORIUM_INSTALL_TAILSCALE+x} ]]; then
        requested=$SCRIPTORIUM_INSTALL_TAILSCALE
    elif [[ $platform_supported -eq 1 &&
            $SCRIPTORIUM_NETWORK_ROLE != none ]]; then
        requested=1
    else
        requested=0
    fi

    case $requested in
        '' | y | Y | yes | YES | true | 1)
            [[ $platform_supported -eq 1 ]] || {
                warn "Automatic Tailscale setup does not support this platform."
                exit 2
            }
            SCRIPTORIUM_INSTALL_TAILSCALE=1
            printf 'Tailscale selected automatically for the Trident. Existing connected nodes will be preserved.\n'
            ;;
        n | N | no | NO | false | 0)
            SCRIPTORIUM_INSTALL_TAILSCALE=0
            printf 'Tailscale skipped; any existing installation and tailnet identity will be left unchanged.\n'
            ;;
        *)
            warn "Tailscale selection must be yes or no."
            exit 2
            ;;
    esac
    export SCRIPTORIUM_INSTALL_TAILSCALE
}

offer_server_promotion() {
    local answer

    [[ $SCRIPTORIUM_NETWORK_ROLE == client ]] || return 0
    if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
        printf 'Trident client mode is installed. Run setup-server to perform the full server promotion later.\n'
        return 0
    fi

    printf '\nClient mode is ready for LAN and Tailscale NFS mounts.\n'
    printf 'Website setup hosts keelanwatlington.com and watlingtonediting.com, including www.\n'
    printf 'Promote this machine to the full Trident server now (NFS/SMB publishing, website, store mail, and tunnel)? [y/N] '
    IFS= read -r answer || answer=
    case $answer in
        y | Y | yes | YES)
            "$SIMPLESUITE_SYSTEM_BIN_DIR/setup-server"
            SCRIPTORIUM_NETWORK_ROLE=server
            SIMPLESUITE_NETWORK_ROLE=server
            export SCRIPTORIUM_NETWORK_ROLE SIMPLESUITE_NETWORK_ROLE
            printf 'Full Trident server promotion completed.\n'
            ;;
        *)
            printf 'Keeping this machine in Trident client mode. Run setup-server whenever you want to promote it.\n'
            ;;
    esac
}

run_as_root() {
    if [[ $(id -u) -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
            sudo -n "$@"
        else
            sudo "$@"
        fi
    else
        warn "Root privileges are required, but sudo is not installed."
        warn "Run the installer as root or install/configure sudo first."
        return 127
    fi
}


# Repository configuration and AppArmor policy belong to the administrator.
# Missing or incompatible packages produce a diagnostic through the shared guard.

config_has_key() {
    local file="$1" key="$2"
    [[ -f "$file" ]] || return 1
    awk -F= -v key="$key" '
        /^[[:space:]]*#/ { next }
        NF >= 2 {
            k = $1
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
            if (k == key) found = 1
        }
        END { exit found ? 0 : 1 }
    ' "$file"
}

set_config_key() {
    local file="$1" key="$2" value="$3" tmp

    mkdir -p "$(dirname "$file")"
    if [[ ! -e "$file" ]]; then
        : > "$file"
        CHANGES_MADE=1
    fi

    tmp="$(mktemp "${file}.tmp.XXXXXX")"
    awk -F= -v key="$key" -v value="$value" '
        BEGIN { found = 0 }
        /^[[:space:]]*#/ { print; next }
        NF >= 2 {
            k = $1
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
            if (k == key) {
                if (!found) print key "=" value
                found = 1
                next
            }
        }
        { print }
        END {
            if (!found) print key "=" value
        }
    ' "$file" > "$tmp"

    if cmp -s "$file" "$tmp"; then
        rm -f "$tmp"
    else
        mv "$tmp" "$file"
        CHANGES_MADE=1
    fi
}

ensure_config_key() {
    local file="$1" key="$2" value="$3"

    config_has_key "$file" "$key" || set_config_key "$file" "$key" "$value"
}

ensure_simplesuite_aliases_in_file() {
    local shell_rc="$1"
    local alias_line tmp insert_line short full marker before
    local aliases=()

    # Retire the old reader shortcut without removing a personal read alias.
    if [[ -f $shell_rc ]]; then
        tmp="$(mktemp "${shell_rc}.tmp.XXXXXX")"
        awk '
            $1 == "alias" && NF == 2 {
                split($2, pair, "=")
                value = pair[2]
                gsub(/[\047\042]/, "", value)
                if (pair[1] == "read" && value ~ /^(\/usr\/local\/bin\/)?simpleread$/) next
            }
            { print }
        ' "$shell_rc" > "$tmp"
        if ! cmp -s "$shell_rc" "$tmp"; then
            cat "$tmp" > "$shell_rc"
            CHANGES_MADE=1
        fi
        rm -f "$tmp"
    fi

    while IFS=: read -r short full; do
        [[ -n $short && -n $full ]] || continue
        command -v "$full" >/dev/null 2>&1 || continue
        aliases+=("alias $short='$full'")
    done < <(scriptorium_program_aliases "$HOST_OS" \
        "$SIMPLESUITE_INSTALL_SIMPLESERVE")

    [[ ${#aliases[@]} -gt 0 ]] || return 0

    mkdir -p "$(dirname "$shell_rc")"
    touch "$shell_rc"

    insert_line=
    for alias_line in "${aliases[@]}"; do
        if ! grep -qxF "$alias_line" "$shell_rc" 2>/dev/null; then
            insert_line+="${alias_line}"$'\n'
        fi
    done

    [[ -n "$insert_line" ]] || return 0

    before=0
    if grep -qxF "# END SimpleOS application aliases" "$shell_rc"; then
        marker="# END SimpleOS application aliases"
        before=1
    elif grep -qxF "# SimpleSuite aliases" "$shell_rc"; then
        marker="# SimpleSuite aliases"
    else
        printf '\n# SimpleSuite aliases\n%s' "$insert_line" >> "$shell_rc"
        CHANGES_MADE=1
        return
    fi

    tmp="$(mktemp "${shell_rc}.tmp.XXXXXX")"
    awk -v insert="$insert_line" -v marker="$marker" -v before="$before" '
        {
            if ($0 == marker && before && !inserted) {
                printf "%s", insert
                inserted = 1
            }
            print
            if ($0 == marker && !inserted) {
                printf "%s", insert
                inserted = 1
            }
        }
    ' "$shell_rc" > "$tmp"
    cat "$tmp" > "$shell_rc"
    rm -f "$tmp"
    CHANGES_MADE=1
}

ensure_simplesuite_aliases() {
    local shell_rc

    for shell_rc in "${SHELL_RC_FILES[@]}"; do
        ensure_simplesuite_aliases_in_file "$shell_rc"
    done
}

remove_legacy_program_symlinks() {
    local short full alias_path

    while IFS=: read -r short full; do
        [[ -n $short && -n $full ]] || continue
        alias_path=$HOME/.local/bin/$short
        if [[ -L $alias_path && $(readlink "$alias_path") == "$full" ]]; then
            rm -f "$alias_path"
            CHANGES_MADE=1
        fi
    done < <(scriptorium_program_aliases "$HOST_OS" \
        "$SIMPLESUITE_INSTALL_SIMPLESERVE")
}

ROLLBACK_DIR=
ROLLBACK_ACTIVE=0
CHANGES_MADE=0
LINK_BACKUP_RECORD=
KEEP_ROLLBACK_BACKUP=0
declare -a ROLLBACK_PATHS=()
declare -a ROLLBACK_EXISTED=()
declare -a CREATED_DIRS=()
EXPECTED_SIMPLESUITE_COMMANDS=()
while IFS= read -r expected_program; do
    EXPECTED_SIMPLESUITE_COMMANDS+=("$expected_program")
done < <(scriptorium_suite_programs "$HOST_OS" 0)
EXPECTED_SIMPLESUITE_COMMANDS+=(simplecheck simpletrident)
if [[ $HOST_OS == Linux ]]; then
    EXPECTED_SIMPLESUITE_COMMANDS+=(simpleastro simpletranslate)
fi
case "$HOST_OS" in
    Linux | FreeBSD) EXPECTED_SIMPLESUITE_COMMANDS+=(simpleplay simpleterm simplepdf) ;;
    Darwin) EXPECTED_SIMPLESUITE_COMMANDS+=(simpleterm) ;;
esac
declare -a EXPECTED_SIMPLESUITE_HELPERS=(
    simplesuite-uninstall
    simplemail-fetch
)
case "$HOST_OS" in
    Linux | FreeBSD | Darwin) EXPECTED_SIMPLESUITE_HELPERS+=(simpleplay-core) ;;
esac
if [[ $HOST_OS == Linux ]]; then
    EXPECTED_SIMPLESUITE_HELPERS+=(simplevol-audio)
fi
track_path() {
    local path="$1"
    local index=${#ROLLBACK_PATHS[@]}

    ROLLBACK_PATHS+=("$path")
    printf '%s\t%s\n' "$index" "$path" >> "$ROLLBACK_DIR/manifest"
    if [[ -e "$path" || -L "$path" ]]; then
        cp -a "$path" "$ROLLBACK_DIR/$index"
        ROLLBACK_EXISTED+=(1)
    else
        ROLLBACK_EXISTED+=(0)
    fi
}

track_created_dir() {
    local path="$1"
    [[ -d "$path" ]] || CREATED_DIRS+=("$path")
}

prepare_rollback() {
    local git_config_path suite_dir path program shell_rc home_real root_real

    ROLLBACK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-rollback.XXXXXX")"
    chmod 700 "$ROLLBACK_DIR"
    LINK_BACKUP_RECORD="$ROLLBACK_DIR/link-backup"

    git_config_path=${GIT_CONFIG_GLOBAL:-$HOME/.gitconfig}
    suite_dir=${SIMPLESUITE_DIR:-$HOME/simplesuite}
    if [[ "$suite_dir" != /* ]]; then
        suite_dir="$PWD/$suite_dir"
    fi
    if [[ -d "$suite_dir" ]]; then
        suite_dir="$(CDPATH='' cd -- "$suite_dir" && pwd -P)"
    fi
    while [[ "$suite_dir" != / && "$suite_dir" == */ ]]; do
        suite_dir=${suite_dir%/}
    done

    home_real="$(CDPATH='' cd -- "$HOME" && pwd -P)"
    root_real="$(CDPATH='' cd -- "$ROOT" && pwd -P)"
    if [[ "$suite_dir" == / ||
          "$home_real" == "$suite_dir" || "$home_real" == "$suite_dir/"* ||
          "$root_real" == "$suite_dir" || "$root_real" == "$suite_dir/"* ]]; then
        warn "Unsafe SIMPLESUITE_DIR destination: $suite_dir"
        warn "Choose a dedicated SimpleSuite directory, not /, HOME, Scriptorium, or one of their parents."
        return 2
    fi

    track_path "$git_config_path"
    track_path "$ROOT/dotfiles/simplecal/config"
    track_path "$HOME/.git-credentials"
    track_path "$HOME/.config/scriptorium/github-credential-user"
    track_path "$suite_dir"
    for shell_rc in "${SHELL_RC_FILES[@]}"; do
        track_path "$shell_rc"
    done
    track_path "$HOME/.config/simplemail/config"
    track_path "$HOME/.config/simplewords/config"
    track_path "$HOME/.config/simplecal"
    track_path "$HOME/.local/share/simplecal"
    track_path "$HOME/.local/state/simplecal"
    track_path "$HOME/.local/share/simplesuite"
    track_path "$HOME/.config/systemd/user/simplecal-reminders.service"
    track_path "$HOME/.config/systemd/user/simplecal-reminders.timer"
    track_path "$HOME/.msmtprc"
    track_path "$HOME/.mbsyncrc"
    track_path "$HOME/.config/isyncrc"
    track_path "$HOME/.config/calcurse"
    track_path "$HOME/.links"
    track_path "$HOME/.config/simplefiles/config"
    track_path "$HOME/.config/simplenews/config"
    track_path "$HOME/.config/simplenews/urls"
    track_path "$HOME/.config/simplenews/config.example"
    track_path "$HOME/.config/simplenews/urls.example"
    track_path "$HOME/.config/simplesuite/family"
    track_path "$HOME/.local/bin/setup-server"

    for program in "${EXPECTED_SIMPLESUITE_COMMANDS[@]}" \
                   "${EXPECTED_SIMPLESUITE_HELPERS[@]}"; do
        track_path "$HOME/.local/bin/$program"
    done
    while IFS=: read -r short full; do
        [[ -n $short && -n $full ]] || continue
        track_path "$HOME/.local/bin/$short"
    done < <(scriptorium_program_aliases "$HOST_OS" \
        "$SIMPLESUITE_INSTALL_SIMPLESERVE")

    for path in \
        "$HOME/.local" \
        "$HOME/.local/bin" \
        "$HOME/.local/share" \
        "$HOME/.local/share/simplecal" \
        "$HOME/.local/share/simplemail" \
        "$HOME/.local/share/simplemail/mail" \
        "$HOME/.local/share/simplemail/mail/Inbox" \
        "$HOME/.local/share/simplemail/mail/Inbox/cur" \
        "$HOME/.local/share/simplemail/mail/Inbox/new" \
        "$HOME/.local/share/simplemail/mail/Inbox/tmp" \
        "$HOME/.local/share/simplemail/mail/Sent" \
        "$HOME/.local/share/simplemail/mail/Sent/cur" \
        "$HOME/.local/share/simplemail/mail/Sent/new" \
        "$HOME/.local/share/simplemail/mail/Sent/tmp" \
        "$HOME/.local/share/simplemail/mail/Drafts" \
        "$HOME/.local/share/simplemail/mail/Drafts/cur" \
        "$HOME/.local/share/simplemail/mail/Drafts/new" \
        "$HOME/.local/share/simplemail/mail/Drafts/tmp" \
        "$HOME/.local/share/simplemail/mail/Archive" \
        "$HOME/.local/share/simplemail/mail/Archive/cur" \
        "$HOME/.local/share/simplemail/mail/Archive/new" \
        "$HOME/.local/share/simplemail/mail/Archive/tmp" \
        "$HOME/.local/share/simplemail/mail/Trash" \
        "$HOME/.local/share/simplemail/mail/Trash/cur" \
        "$HOME/.local/share/simplemail/mail/Trash/new" \
        "$HOME/.local/share/simplemail/mail/Trash/tmp" \
        "$HOME/.local/share/simplesuite" \
        "$HOME/.local/state" \
        "$HOME/.local/state/simplecal" \
        "$HOME/.config" \
        "$HOME/.config/scriptorium" \
        "$HOME/.config/simplesuite" \
        "$HOME/.config/simplefiles" \
        "$HOME/.config/simplenews" \
        "$HOME/.config/simplemail" \
        "$HOME/.config/simplewords" \
        "$HOME/Downloads" \
        "$HOME/Music" \
        "$HOME/Podcasts"; do
        track_created_dir "$path"
    done

    ROLLBACK_ACTIVE=1
}

restore_tracked_changes() {
    local index path backup_path link_backup restore_failed=0

    set +e
    for ((index = ${#ROLLBACK_PATHS[@]} - 1; index >= 0; index--)); do
        path=${ROLLBACK_PATHS[index]}
        backup_path="$ROLLBACK_DIR/$index"

        if [[ -e "$path" || -L "$path" ]]; then
            rm -rf "$path" || restore_failed=1
        fi
        if [[ ${ROLLBACK_EXISTED[index]} -eq 1 ]]; then
            mkdir -p "$(dirname "$path")" || restore_failed=1
            cp -a "$backup_path" "$path" || restore_failed=1
        fi
    done

    if [[ -s "$LINK_BACKUP_RECORD" ]]; then
        IFS= read -r link_backup < "$LINK_BACKUP_RECORD"
        case "$link_backup" in
            "$HOME/.scriptorium-backups/"*)
                rm -rf "$link_backup" || restore_failed=1
                ;;
        esac
    fi

    for ((index = ${#CREATED_DIRS[@]} - 1; index >= 0; index--)); do
        rmdir "${CREATED_DIRS[index]}" 2>/dev/null || true
    done
    set -e
    return "$restore_failed"
}

cleanup_rollback() {
    if [[ -n "$ROLLBACK_DIR" && -d "$ROLLBACK_DIR" ]]; then
        rm -rf "$ROLLBACK_DIR"
    fi
    ROLLBACK_DIR=
    ROLLBACK_ACTIVE=0
}

prompt_for_rollback() {
    local answer=

    printf '\n!! Installation failed.\n' >&2
    printf 'Roll back Git configuration, Scriptorium user files, symlinks, and dotfiles? [y/N] ' >&2

    if [[ -r /dev/tty ]] && IFS= read -r answer 2>/dev/null < /dev/tty; then
        :
    else
        IFS= read -r answer || answer=
    fi

    case "$answer" in
        y | Y | yes | YES)
            if restore_tracked_changes; then
                printf 'Rolled back Git and Scriptorium user-file changes.\n' >&2
                printf 'System and package-manager changes, if any, were not rolled back.\n' >&2
            else
                KEEP_ROLLBACK_BACKUP=1
                printf 'Rollback was incomplete. Recovery copies remain in: %s\n' \
                    "$ROLLBACK_DIR" >&2
            fi
            ;;
        *)
            printf 'Rollback skipped.\n' >&2
            ;;
    esac
}

ubuntu_sdk=
original_pkgconfig_path=${PKG_CONFIG_PATH-}
had_pkgconfig_path=${PKG_CONFIG_PATH+x}
using_existing_ubuntu_packages=0
cleanup_ubuntu_sdk() {
    if [[ -n $ubuntu_sdk ]]; then
        rm -rf -- "$ubuntu_sdk"
        ubuntu_sdk=
    fi
    if [[ $using_existing_ubuntu_packages == 1 ]]; then
        if [[ -n $had_pkgconfig_path ]]; then
            export PKG_CONFIG_PATH="$original_pkgconfig_path"
        else
            unset PKG_CONFIG_PATH
        fi
    fi
}

installer_exit() {
    local status=$?

    trap - EXIT INT TERM
    stty echo 2>/dev/null || true
    set +e

    if [[ $status -ne 0 && $ROLLBACK_ACTIVE -eq 1 && $CHANGES_MADE -eq 1 ]]; then
        prompt_for_rollback
    fi
    cleanup_ubuntu_sdk
    if [[ $KEEP_ROLLBACK_BACKUP -eq 0 ]]; then
        cleanup_rollback
    fi
    exit "$status"
}

trap installer_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

say "Scriptorium installer"
printf "%s\n" "Keelan's Networking Trident provides SimpleServe, Tailscale, OpenSSH, and the website bootstrap."
choose_network_role
choose_tailscale_component
if [[ $SIMPLESUITE_INSTALL_SIMPLESERVE -eq 1 ]]; then
    EXPECTED_SIMPLESUITE_COMMANDS+=(simpleserve simpleserved)
fi

prepare_rollback

say "Installing package dependencies"
if [[ $HOST_OS == Linux ]]; then
    ubuntu_sdk=$(mktemp -d /tmp/scriptorium-sdk.XXXXXXXXXX)
    if sdk_pkgconfig=$("$ROOT/scripts/prepare-ubuntu-sdk.sh" "$ubuntu_sdk") &&
        PKG_CONFIG_PATH="$sdk_pkgconfig" SCRIPTORIUM_PACKAGES_SCOPE=existing-build \
            "$ROOT/scripts/install-packages.sh" >/dev/null; then
        export PKG_CONFIG_PATH="$sdk_pkgconfig"
        using_existing_ubuntu_packages=1
        printf 'Building with the installed Ubuntu runtimes and matching development files.\n'
    else
        cleanup_ubuntu_sdk
    fi
fi
if [[ $using_existing_ubuntu_packages == 0 ]]; then
    "$ROOT/scripts/install-packages.sh"
else
    # The Ubuntu SDK check covers compilers and headers only.
    "$ROOT/scripts/install-missing-packages.sh" debian python3 python3-gi python3-gi-cairo \
        python3-cairo gir1.2-gtk-3.0 libswe2.0 swe-basic-data tzdata
fi
# Fresh hosts may only acquire Git during the package bootstrap.
refresh_scriptorium "$@"


for required_command in git curl; do
    if ! command -v "$required_command" >/dev/null 2>&1; then
        warn "$required_command is still unavailable after dependency installation."
        exit 1
    fi
done

if [[ $SCRIPTORIUM_INSTALL_TAILSCALE -eq 1 ]]; then
    say "Setting up Tailscale"
    if [[ -n $TAILSCALE_AUTH_KEY_VALUE ]]; then
        TAILSCALE_AUTH_KEY=$TAILSCALE_AUTH_KEY_VALUE \
            "$ROOT/scripts/setup-tailscale.sh" || warn "Tailscale setup deferred; application installation will continue."
    else
        "$ROOT/scripts/setup-tailscale.sh" || warn "Tailscale setup deferred; application installation will continue."
    fi
fi
unset TAILSCALE_AUTH_KEY_VALUE

git_name="${SCRIPTORIUM_GIT_NAME:-$(git config --global --get user.name 2>/dev/null || true)}"
git_email="${SCRIPTORIUM_GIT_EMAIL:-$(git config --global --get user.email 2>/dev/null || true)}"

while [[ -z "${git_name//[[:space:]]/}" ]]; do
    if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
        warn "An unattended install needs SCRIPTORIUM_GIT_NAME or an existing global Git name."
        exit 2
    fi
    IFS= read -r -p "Enter your Git name: " git_name
    if [[ -z "${git_name//[[:space:]]/}" ]]; then
        warn "Git name cannot be blank."
    fi
done

while :; do
    if [[ -z "${git_email//[[:space:]]/}" ]]; then
        if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
            warn "An unattended install needs SCRIPTORIUM_GIT_EMAIL or an existing global Git email."
            exit 2
        fi
        IFS= read -r -p "Enter your Git email: " git_email
    fi
    if [[ -z "${git_email//[[:space:]]/}" ]]; then
        warn "Git email cannot be blank."
    elif [[ ! "$git_email" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]]; then
        if [[ $SCRIPTORIUM_NONINTERACTIVE == 1 ]]; then
            warn "SCRIPTORIUM_GIT_EMAIL is not a complete email address."
            exit 2
        fi
        warn "That does not look like a complete email address."
        git_email=
    else
        break
    fi
done

git config --global user.name "$git_name"
git config --global user.email "$git_email"
CHANGES_MADE=1

saved_git_name="$(git config --global --get user.name 2>/dev/null || true)"
saved_git_email="$(git config --global --get user.email 2>/dev/null || true)"
if [[ -z "${saved_git_name//[[:space:]]/}" || -z "${saved_git_email//[[:space:]]/}" ]]; then
    warn "Git identity was not saved correctly. Installation cannot continue."
    exit 1
fi

printf 'Git identity: %s <%s>\n' "$saved_git_name" "$saved_git_email"

say "Configuring Git"
CHANGES_MADE=1
git config --global pull.rebase true
git config --global rebase.autoStash true
printf 'Git pull mode: rebase with autostash\n'

say "Configuring GitHub credentials"

github_user=
github_user_pattern='^[A-Za-z0-9]([A-Za-z0-9-]{0,37}[A-Za-z0-9])?$'
if [[ $SCRIPTORIUM_NONINTERACTIVE == 0 ]]; then
    if [[ -z ${SIMPLESUITE_REPO_URL:-} && ${SCRIPTORIUM_OFFLINE:-0} != 1 ]]; then
        printf 'SimpleSuite is private. Use a GitHub account with repository read access, or skip if Git is already authenticated.\n'
    fi
    while :; do
        IFS= read -r -p "Enter your GitHub username (leave blank to skip): " github_user || github_user=
        github_user="${github_user#"${github_user%%[![:space:]]*}"}"
        github_user="${github_user%"${github_user##*[![:space:]]}"}"

        if [[ -z "$github_user" ]]; then
            break
        fi

        if [[ ! "$github_user" =~ $github_user_pattern ]]; then
            warn "That is not a valid GitHub username."
            continue
        fi

        break
    done
fi

if [[ -z "$github_user" ]]; then
    printf 'GitHub credential setup skipped; existing credentials and authentication settings are unchanged.\n'
else
    github_pat=
    IFS= read -r -s -p "Paste your GitHub PAT (leave blank to keep existing credentials): " github_pat || github_pat=
    printf '\n'
    github_pat="$(printf '%s' "$github_pat" | tr -d '\r\n')"

    if [[ -z "${github_pat//[[:space:]]/}" ]]; then
        printf 'GitHub credential setup skipped; existing credentials and authentication settings are unchanged.\n'
    else

        github_response="$(mktemp "${TMPDIR:-/tmp}/scriptorium-github.XXXXXX")"
        github_http_code="$(
            curl --connect-timeout 5 --max-time 10 -sS -o "$github_response" -w '%{http_code}' \
                -H "Authorization: Bearer $github_pat" \
                -H "Accept: application/vnd.github+json" \
                https://api.github.com/user 2>/dev/null || true
        )"
        github_login="$(
            sed -n 's/^[[:space:]]*"login":[[:space:]]*"\([^"]*\)".*/\1/p' "$github_response" |
            head -n 1
        )"
        rm -f "$github_response"

        case "$github_http_code" in
            200)
                if [[ -z "$github_login" ]]; then
                    unset github_pat
                    warn "GitHub returned an unexpected authentication response."
                    exit 1
                fi
                if [[ "$github_login" != "$github_user" ]]; then
                    unset github_pat
                    warn "That PAT belongs to '$github_login', not '$github_user'."
                    exit 1
                fi
                printf 'Authenticated with GitHub as %s.\n' "$github_login"
                ;;
            401 | 403)
                unset github_pat
                warn "GitHub rejected that PAT (HTTP $github_http_code)."
                exit 1
                ;;
            *)
                warn "GitHub credential validation was unavailable (HTTP ${github_http_code:-000})."
                warn "Storing the credential as entered; Git will verify it on first use."
                ;;
        esac

        git config --global credential.helper store
        printf 'protocol=https\nhost=github.com\nusername=%s\npassword=%s\n\n' \
            "$github_user" "$github_pat" |
        git credential-store --file "$HOME/.git-credentials" store
        chmod 600 "$HOME/.git-credentials" 2>/dev/null || true
        mkdir -p "$HOME/.config/scriptorium"
        printf '%s\n' "$github_user" > "$HOME/.config/scriptorium/github-credential-user"
        chmod 600 "$HOME/.config/scriptorium/github-credential-user"
    fi
    unset github_pat
fi
setup_gmail=n
if [[ $SCRIPTORIUM_NONINTERACTIVE == 0 ]]; then
    printf "\nDo you want to configure SimpleMail for Gmail IMAP/SMTP? [y/N] "
    read -r setup_gmail
else
    printf 'SimpleMail Gmail setup skipped during unattended installation.\n'
fi

case "$setup_gmail" in
    y|Y|yes|YES)
        "$ROOT/scripts/setup-simplemail-gmail.sh"
        CHANGES_MADE=1
        ;;
esac




say "Preparing user PATH"
mkdir -p "$HOME/.local/bin"

for shell_rc in "${SHELL_RC_FILES[@]}"; do
    mkdir -p "$(dirname "$shell_rc")"
    if [[ $shell_rc == *.fish ]]; then
        path_line='fish_add_path --path "$HOME/.local/bin"'
    else
        path_line='export PATH="$HOME/.local/bin:$PATH"'
    fi
    grep -qxF "$path_line" "$shell_rc" 2>/dev/null || {
        printf '\n# Scriptorium user binaries\n%s\n' "$path_line" >> "$shell_rc"
        CHANGES_MADE=1
    }
done

export PATH="$SIMPLESUITE_SYSTEM_BIN_DIR:${SIMPLESERVE_DAEMON_BINARY%/*}:$HOME/.local/bin:$PATH"
hash -r

say "Installing SimpleSuite"
simplesuite_helper_mode="${SIMPLESUITE_INSTALL_FREEBSD_HELPER:-auto}"
if [[ "$HOST_OS" == FreeBSD &&
      -z "${SIMPLESUITE_INSTALL_FREEBSD_HELPER+x}" ]]; then
    # A full interactive Scriptorium install should not silently leave the
    # root-owned mount/recovery helper missing or stale.
    simplesuite_helper_mode=require
fi
SIMPLESUITE_INSTALL_PACKAGES=0 SIMPLESUITE_INSTALL_REMINDERS=0 \
    SIMPLESUITE_INSTALL_SIMPLESERVE="$SIMPLESUITE_INSTALL_SIMPLESERVE" \
    SIMPLESUITE_NETWORK_ROLE="$SIMPLESUITE_NETWORK_ROLE" \
    SIMPLESUITE_INSTALL_FREEBSD_HELPER="$simplesuite_helper_mode" \
    SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM="${SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM:-}" \
        "$ROOT/scripts/install-simplesuite.sh"

if [[ $HOST_OS == Linux ]]; then
    say "Checking SimpleAstro and its offline catalogue"
    "$SIMPLESUITE_SYSTEM_BIN_DIR/simpleastro" --check
    say "Checking the installed SimpleTranslate reader"
    "$SIMPLESUITE_SYSTEM_BIN_DIR/simpletranslate" --check
fi

say "Installing SimplePlay and SimpleTerm"
suite_source=${SIMPLESUITE_DIR:-$HOME/simplesuite}
desktop_programs=(simpleterm)
case "$HOST_OS" in
    Linux | FreeBSD)
        SIMPLEPLAY_NONINTERACTIVE="$SCRIPTORIUM_NONINTERACTIVE" \
            SIMPLEPLAY_HEADLESS_ONLY=0 \
            "$suite_source/install-simpleplay.sh" --no-deps --system-ffmpeg
        desktop_programs+=(simpleplay simpleplay-core simplepdf)
        SIMPLEPDF_NONINTERACTIVE="$SCRIPTORIUM_NONINTERACTIVE" \
            "$suite_source/install-simplepdf.sh" --no-deps
        ;;
    Darwin)
        SIMPLEPLAY_NONINTERACTIVE="$SCRIPTORIUM_NONINTERACTIVE" \
            "$suite_source/install-simpleplay.sh" --no-deps --system-ffmpeg --headless-only
        desktop_programs+=(simpleplay-core)
        ;;
esac
SIMPLETERM_NONINTERACTIVE="$SCRIPTORIUM_NONINTERACTIVE" \
    "$suite_source/install-simpleterm.sh" --no-deps
for program in "${desktop_programs[@]}"; do
    [[ -x "$SIMPLESUITE_SYSTEM_BIN_DIR/$program" ]] || {
        warn "Missing installed program: $SIMPLESUITE_SYSTEM_BIN_DIR/$program"
        exit 1
    }
    rm -f "$HOME/.local/bin/$program"
done

say "Installing SimpleCheck"
"$ROOT/scripts/install-simplecheck.sh"

# SimpleWM installs a system source snapshot, not a user Git checkout. Create
# its optional editable source so SimpleCheck/SimpleSave do not silently skip it.
python3 "$ROOT/scripts/ensure-simplewm-source.py" ||
    warn "SimpleWM source checkout setup is incomplete; other applications remain installed."

say "Installing SimpleTrident"
"$ROOT/scripts/install-simpletrident.sh"

say "Installing shell aliases for canonical programs"
remove_legacy_program_symlinks
ensure_simplesuite_aliases

say "Installing website server bootstrap"
setup_server_tmp="$SIMPLESUITE_SYSTEM_BIN_DIR/.setup-server.scriptorium.$$"
run_as_root install -m 0755 "$ROOT/setup-server.sh" "$setup_server_tmp"
run_as_root mv -f "$setup_server_tmp" "$SIMPLESUITE_SYSTEM_BIN_DIR/setup-server"
rm -f "$HOME/.local/bin/setup-server"

say "Configuring SimpleCal"
mkdir -p "$ROOT/dotfiles/simplecal/data"
set_config_key "$ROOT/dotfiles/simplecal/config" "data_dir" "data"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "default_reminder_lead_times" "10,30,60"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "theme" "default"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "today_color" "yellow"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "first_day_of_week" "sunday"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "clock" "24h"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "reminders_auto_install_attempted" "0"
ensure_config_key "$ROOT/dotfiles/simplecal/config" "legacy_migration_warned" "0"

say "Linking dotfiles"
SCRIPTORIUM_LINK_BACKUP_RECORD="$LINK_BACKUP_RECORD" \
    "$ROOT/scripts/link-dotfiles.sh"



say "Creating standard directories"
mkdir -p "$HOME/Downloads" "$HOME/Music" "$HOME/Podcasts"


say "Installing SimpleCal reminder backend"
if ! "$SIMPLESUITE_SYSTEM_BIN_DIR/simplecal" --install-reminders; then
    warn "SimpleCal reminder setup failed; run 'simplecal --install-reminders' later."
fi

offer_server_promotion

say "Installed SimpleSuite tools"
for cmd in "${EXPECTED_SIMPLESUITE_COMMANDS[@]}"; do
    printf '  %s\n' "$cmd"
done

if [[ $using_existing_ubuntu_packages == 1 ]]; then
    missing_features=$({ "$ROOT/scripts/checkdeps.sh" || true; } | awk '/^MISSING:/')
    if [[ -n $missing_features ]]; then
        say "Unavailable features and external tools"
        printf '%s\n' "$missing_features"
    fi
fi

say "Done. The Scriptorium is installed."
cleanup_ubuntu_sdk
cleanup_rollback
trap - EXIT INT TERM

if [[ $SCRIPTORIUM_NONINTERACTIVE == 0 && -t 0 ]]; then
    printf 'Starting a configured shell; words and simplewords are ready to use.\n'
    exec "$ACTIVE_SHELL_COMMAND" -i
fi

# shellcheck disable=SC2016
printf 'Open a new terminal or run: source "$HOME/%s"\n' "$ACTIVE_SHELL_RC_NAME"
