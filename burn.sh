#!/usr/bin/env bash
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
SIMPLESUITE_DEST="${SIMPLESUITE_DIR:-$HOME/simplesuite}"
SYSTEM_BIN_DIR="${SIMPLESUITE_SYSTEM_BIN_DIR:-/usr/local/bin}"
SYSTEM_DATA_DIR="${SIMPLESUITE_SYSTEM_DATA_DIR:-/usr/local/share/simplesuite}"
HOST_OS="$(uname -s 2>/dev/null || true)"
FREEBSD_UNMOUNT_HELPER_PATH="${FREEBSD_UNMOUNT_HELPER:-/usr/local/libexec/simplefiles-freebsd-unmount}"
SIMPLESERVE_SYSTEM_DAEMON_PATH="${SIMPLESERVE_SYSTEM_DAEMON:-/usr/local/sbin/simpleserved}"
SIMPLESERVE_SYSTEM_UNINSTALLER_PATH="${SIMPLESERVE_SYSTEM_UNINSTALLER:-/usr/local/sbin/simpleserve-system-uninstall}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

if [ -d "$SIMPLESUITE_DEST" ]; then
    SIMPLESUITE_DEST="$(CDPATH='' cd -- "$SIMPLESUITE_DEST" && pwd -P)"
fi
while [ "$SIMPLESUITE_DEST" != / ] && [ "${SIMPLESUITE_DEST%/}" != "$SIMPLESUITE_DEST" ]; do
    SIMPLESUITE_DEST=${SIMPLESUITE_DEST%/}
done

HOME_REAL="$(CDPATH='' cd -- "$HOME" && pwd -P)"
ROOT_REAL="$(CDPATH='' cd -- "$ROOT" && pwd -P)"
case "$HOME_REAL/" in
    "$SIMPLESUITE_DEST/"*) unsafe_simplesuite_dest=1 ;;
    *) unsafe_simplesuite_dest=0 ;;
esac
case "$ROOT_REAL/" in
    "$SIMPLESUITE_DEST/"*) unsafe_simplesuite_dest=1 ;;
esac
if [ "$SIMPLESUITE_DEST" = / ] || [ "$unsafe_simplesuite_dest" -eq 1 ]; then
    printf 'Refusing unsafe SIMPLESUITE_DIR destination: %s\n' "$SIMPLESUITE_DEST" >&2
    exit 2
fi

run_as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        printf 'Root privileges are required to remove system packages.\n' >&2
        return 127
    fi
}

remove_freebsd_unmount_helper() {
    helper_path="$FREEBSD_UNMOUNT_HELPER_PATH"
    helper_parent="$(dirname -- "$helper_path")"

    [ "$HOST_OS" = FreeBSD ] || return 0
    [ -e "$helper_path" ] || [ -L "$helper_path" ] || return 0

    if [ -w "$helper_path" ] || [ -w "$helper_parent" ]; then
        /bin/rm -f -- "$helper_path"
    elif [ "$helper_path" = /usr/local/libexec/simplefiles-freebsd-unmount ]; then
        run_as_root /bin/rm -f -- "$helper_path"
    else
        printf 'Refusing privileged removal of unexpected helper path: %s\n' \
            "$helper_path" >&2
        return 1
    fi

    if [ -e "$helper_path" ] || [ -L "$helper_path" ]; then
        printf 'FreeBSD SimpleFiles helper remains installed: %s\n' \
            "$helper_path" >&2
        return 1
    fi
}

remove_simpleserve_system_service() {
    system_uninstaller=$SIMPLESERVE_SYSTEM_UNINSTALLER_PATH
    system_uninstaller_parent="$(dirname -- "$system_uninstaller")"

    case "$HOST_OS" in
        FreeBSD|Linux) ;;
        *) return 0 ;;
    esac
    if [ ! -e "$SIMPLESERVE_SYSTEM_DAEMON_PATH" ] &&
       [ ! -e "$system_uninstaller" ]; then
        return 0
    fi
    if [ ! -x "$system_uninstaller" ] &&
       [ -x "$SIMPLESUITE_DEST/uninstall-simpleserve-system.sh" ]; then
        system_uninstaller=$SIMPLESUITE_DEST/uninstall-simpleserve-system.sh
        system_uninstaller_parent="$(dirname -- "$system_uninstaller")"
    fi
    [ -x "$system_uninstaller" ] || {
        printf 'SimpleServe system uninstaller is missing: %s\n' \
            "$system_uninstaller" >&2
        return 1
    }

    if [ -w "$system_uninstaller" ] || [ -w "$system_uninstaller_parent" ] ||
       [ "${SIMPLESERVE_SYSTEM_TEST_MODE:-0}" = 1 ]; then
        "$system_uninstaller" --purge
    else
        case "$system_uninstaller" in
            /usr/local/sbin/simpleserve-system-uninstall|"$SIMPLESUITE_DEST/uninstall-simpleserve-system.sh")
                run_as_root "$system_uninstaller" --purge
                ;;
            *)
                printf 'Refusing privileged execution of unexpected system uninstaller: %s\n' \
                    "$system_uninstaller" >&2
                return 1
                ;;
        esac
    fi
}

clean_scriptorium_credentials() {
    credential_user=kjwat
    credential_marker="$HOME/.config/scriptorium/github-credential-user"

    if [ -s "$credential_marker" ]; then
        IFS= read -r credential_user < "$credential_marker" || credential_user=kjwat
    fi

    if [ -n "$credential_user" ] && [ -f "$HOME/.git-credentials" ] &&
       command -v git >/dev/null 2>&1; then
        printf 'protocol=https\nhost=github.com\nusername=%s\n\n' "$credential_user" |
            git credential-store --file "$HOME/.git-credentials" erase || true
        if [ ! -s "$HOME/.git-credentials" ]; then
            rm -f "$HOME/.git-credentials"
        else
            chmod 600 "$HOME/.git-credentials"
        fi
    fi

    rm -f "$credential_marker"
    rmdir "$HOME/.config/scriptorium" 2>/dev/null || true
}

run_simplesuite_burn() {
    suite_uninstaller=

    if [ -x "$SYSTEM_BIN_DIR/simplesuite-uninstall" ]; then
        suite_uninstaller=$SYSTEM_BIN_DIR/simplesuite-uninstall
    elif [ -x "$SIMPLESUITE_DEST/uninstall.sh" ]; then
        suite_uninstaller=$SIMPLESUITE_DEST/uninstall.sh
    elif [ -x "$HOME/.local/bin/simplesuite-uninstall" ]; then
        suite_uninstaller=$HOME/.local/bin/simplesuite-uninstall
    fi

    [ -n "$suite_uninstaller" ] || return 0

    echo "Burning the installed SimpleSuite payload and data"
    if ! (
        # Native burn handles this user's data and any legacy user payload.
        # System commands are removed separately without running user cleanup
        # with root's HOME or deleting the bundled SimpleOS source snapshot.
        unset BINDIR DATADIR SIMPLESUITE_DATADIR DESTDIR
        PREFIX="$HOME/.local"
        FREEBSD_UNMOUNT_HELPER="$FREEBSD_UNMOUNT_HELPER_PATH"
        export PREFIX FREEBSD_UNMOUNT_HELPER
        "$suite_uninstaller" --burn --yes
    ); then
        printf 'SimpleSuite native burn failed; continuing with Scriptorium fallback cleanup.\n' >&2
    fi
}

remove_system_file() {
    command_path=$1
    [ -e "$command_path" ] || [ -L "$command_path" ] || return 0
    if [ -w "$(dirname -- "$command_path")" ]; then
        rm -f -- "$command_path"
    else
        run_as_root rm -f -- "$command_path"
    fi
}

echo
echo "BURN MODE"
echo
printf "Type BURN to continue: "
read -r ans

[ "$ans" = "BURN" ] || exit 1

if [ -x "$ROOT/burn-writing.sh" ]; then
    WRITING_DIR="${WRITING_DIR:-$HOME/writing}" "$ROOT/burn-writing.sh" <<'BURNINPUT' || true
BURN-WRITING
BURNINPUT
else
    rm -rf "$HOME/writing"
fi

run_simplesuite_burn
remove_simpleserve_system_service
remove_freebsd_unmount_helper

rm -rf "$SIMPLESUITE_DEST" "$HOME/src/simplesuite"
rm -rf "$HOME/.writing-clone-tmp"

for bin in simplewords simplenote simplecheck simpletrident simplefiles simplebrowse simpleburn simplechange simplechange-engine simplebrowse-webkitd simplebrowse-jsdump simplemail-fetch simplefiles-macos-helper simplevis-macos-capture simplesuite-uninstall simpleflac simpleradio simplepod simplevis simplebright simplevol simplevol-audio simplepdf simpleastro simpletranslate simplebook simplebook-mobi simpleclock simplecal simplestats simplever simplesave simplesearch simplegame simplenews simplemail simplenet simpleblue simpleserve simpleserved setup-server; do
    rm -f "$HOME/.local/bin/$bin"
    remove_system_file "$SYSTEM_BIN_DIR/$bin"
done

# Remove installed runtime assets, retaining packaged source and unrelated files.
for asset in simplecal-alarm.mp3 simplewords-typewriter.wav simplewords-typewriter-alt.wav \
    simplewords-typewriter-space.wav simplewords-typewriter-enter.wav \
    simplewords-typewriter-delete.wav simplewords-typewriter-NOTICE.md \
    simplevol-meter.so SIMPLEVOL.md SIMPLEBRIGHT.md wlr-gamma-control-NOTICE SIMPLECHANGE.md screenshots/simplechange.png \
    screenshots/simplechange-document.png screenshots/simplechange-ebook.png install-source install-manifest \
    simpleastro/appraisals.sqlite3 simpleastro/simpleastro.svg simpleastro/README.md simpleastro/ubuntu-packages.txt \
    simpletranslate/simpletranslate.svg simpletranslate/README.md simpletranslate/ubuntu-packages.txt \
    command-abbreviations program-manifest.sh; do
    remove_system_file "$SYSTEM_DATA_DIR/$asset"
done

remove_system_file "${SYSTEM_DATA_DIR%/*}/applications/org.simplesuite.Simpleastro.desktop"
remove_system_file "${SYSTEM_DATA_DIR%/*}/applications/org.simplesuite.Simpletranslate.desktop"

for alias_mapping in \
    blue:simpleblue bright:simplebright browse:simplebrowse burn:simpleburn cal:simplecal check:simplecheck \
    change:simplechange clock:simpleclock files:simplefiles flac:simpleflac game:simplegame \
    mail:simplemail net:simplenet news:simplenews note:simplenote book:simplebook pdf:simplepdf astro:simpleastro translate:simpletranslate \
    pod:simplepod radio:simpleradio save:simplesave search:simplesearch serve:simpleserve stats:simplestats \
    suite-uninstall:simplesuite-uninstall trident:simpletrident \
    ver:simplever vis:simplevis vol:simplevol words:simplewords; do
    alias_name=${alias_mapping%%:*}
    alias_target=${alias_mapping#*:}
    for alias_dir in "$HOME/.local/bin" "$SYSTEM_BIN_DIR"; do
        alias_path=$alias_dir/$alias_name
        [ -L "$alias_path" ] || continue
        case $(readlink "$alias_path" 2>/dev/null || true) in
        "$alias_target"|"$alias_dir/$alias_target")
            if [ "$alias_dir" = "$SYSTEM_BIN_DIR" ]; then
                remove_system_file "$SYSTEM_BIN_DIR/$alias_name"
            else
                rm -f "$alias_path"
            fi
            ;;
        esac
    done
done

# Dependencies and Snap data are shared host state. Leave them to the owner,
# including legacy installations carrying a snapd-installed marker.

rm -rf "$HOME/.config/calcurse"
for config_base in "$HOME/.config" "$CONFIG_HOME"; do
    for app_name in \
        simplebrowse simplecal simplefiles simplemail simplenews simplepod \
        simplebright simplevol simplewords; do
        rm -rf "${config_base:?}/$app_name"
    done
done
for data_base in "$HOME/.local/share" "$DATA_HOME"; do
    rm -rf "$data_base/simplecal" "$data_base/simplefiles" \
        "$data_base/simplemail"
done
for state_base in "$HOME/.local/state" "$STATE_HOME"; do
    for app_name in \
        simplecal simpleclock simplefiles simplemail simplepod simplever \
        simplewords; do
        rm -rf "${state_base:?}/$app_name"
    done
done
rm -rf "$HOME/.local/share/simplesuite"
if command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now \
        simplecal-reminders.timer simplecal-reminders.service \
        simpleclock-reminders.timer simpleclock-reminders.service \
        simplevol.service \
        >/dev/null 2>&1 || true
    systemctl --user daemon-reload >/dev/null 2>&1 || true
fi
rm -f "$HOME/.config/systemd/user/simplecal-reminders.service"
rm -f "$HOME/.config/systemd/user/simplecal-reminders.timer"
rm -f "$HOME/.config/systemd/user/simpleclock-reminders.service"
rm -f "$HOME/.config/systemd/user/simpleclock-reminders.timer"
rm -f "$CONFIG_HOME/systemd/user/simplevol.service"
if command -v crontab >/dev/null 2>&1; then
    tmp_cron="$(mktemp)"
    crontab -l 2>/dev/null | \
        grep -v -e "simplecal --check-reminders" \
                -e "simpleclock --check-reminders" > "$tmp_cron" || true
    crontab "$tmp_cron" 2>/dev/null || true
    rm -f "$tmp_cron"
fi
remove_scriptorium_mail_block() {
    file=$1
    begin=$2
    end=$3

    [ -f "$file" ] || return 0
    tmp="$(mktemp)"
    awk -v b="$begin" -v e="$end" '
        $0 == b { skip=1; next }
        $0 == e { skip=0; next }
        !skip { print }
    ' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
    if [ ! -s "$file" ]; then
        rm -f "$file"
    fi
}

remove_scriptorium_mail_block "$HOME/.mbsyncrc" "# BEGIN SCRIPTORIUM SIMPLEMAIL GMAIL" "# END SCRIPTORIUM SIMPLEMAIL GMAIL"
remove_scriptorium_mail_block "$HOME/.msmtprc" "# BEGIN SCRIPTORIUM SIMPLEMAIL GMAIL" "# END SCRIPTORIUM SIMPLEMAIL GMAIL"
rm -f "$HOME/.config/isyncrc"
rm -rf "$HOME/.links"
for cache_base in "$HOME/.cache" "$CACHE_HOME"; do
    for app_name in \
        simplebrowse simplechange simplefiles simplemail simplenews simplebook simplepod \
        simplewords; do
        rm -rf "${cache_base:?}/$app_name"
    done
done
rm -f "$HOME/.cache/simplever.log"
rm -rf "$HOME/.local/share/simplebrowse"
rm -rf "$HOME/.config/simplecheck"
rm -rf "$HOME/.cache/simplecheck"
rm -rf "$HOME/.local/state/simplecheck"
rm -f "$HOME/.simplewords-session"
rm -f "$HOME/.simpleclock-alarm"
rm -f "$HOME/.simpleclock-alarm-worker"
rm -f "$HOME/.simpleclock-alarm.tmp"

if command -v git >/dev/null 2>&1; then
    git_name="$(git config --global user.name 2>/dev/null || true)"
    git_email="$(git config --global user.email 2>/dev/null || true)"

    case "$git_name" in
        "kjwat"|"Keelan Watlington")
            git config --global --unset user.name || true
            ;;
    esac

    case "$git_email" in
        *kjwat*)
            git config --global --unset user.email || true
            ;;
    esac
fi

clean_shell_rc() {
    file=$1
    [ -f "$file" ] || return 0

    tmp="$(mktemp)"
    awk '
        BEGIN {
            aliases["blue"] = "simpleblue"
            aliases["bright"] = "simplebright"
            aliases["words"] = "simplewords"
            aliases["note"] = "simplenote"
            aliases["files"] = "simplefiles"
            aliases["browse"] = "simplebrowse"
            aliases["burn"] = "simpleburn"
            aliases["change"] = "simplechange"
            aliases["flac"] = "simpleflac"
            aliases["radio"] = "simpleradio"
            aliases["pod"] = "simplepod"
            aliases["vis"] = "simplevis"
            aliases["vol"] = "simplevol"
            aliases["clock"] = "simpleclock"
            aliases["check"] = "simplecheck"
            aliases["trident"] = "simpletrident"
            aliases["cal"] = "simplecal"
            aliases["stats"] = "simplestats"
            aliases["ver"] = "simplever"
            aliases["save"] = "simplesave"
            aliases["search"] = "simplesearch"
            aliases["game"] = "simplegame"
            aliases["read"] = "simpleread"
            aliases["book"] = "simplebook"
            aliases["pdf"] = "simplepdf"
            aliases["astro"] = "simpleastro"
            aliases["translate"] = "simpletranslate"
            aliases["news"] = "simplenews"
            aliases["mail"] = "simplemail"
            aliases["net"] = "simplenet"
            aliases["serve"] = "simpleserve"
            aliases["suite-uninstall"] = "simplesuite-uninstall"
            quote = sprintf("%c", 39)
        }
        $0 == "# Scriptorium user binaries" { next }
        $0 == "export PATH=\"$HOME/.local/bin:$PATH\"" { next }
        $0 == "fish_add_path --path \"$HOME/.local/bin\"" { next }
        $0 == "# SimpleSuite aliases" { next }
        $1 == "alias" {
            split($2, pair, "=")
            value = pair[2]
            gsub(quote, "", value)
            if (pair[1] in aliases && value == aliases[pair[1]]) next
        }
        { print }
    ' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

clean_shell_rc "$HOME/.bashrc"
clean_shell_rc "$HOME/.zshrc"
clean_shell_rc "$HOME/.config/fish/conf.d/scriptorium.fish"

# Remove only the GitHub credential recorded by this Scriptorium install.
clean_scriptorium_credentials
rm -rf "$HOME/.config/scriptorium"
rm -rf "$HOME/.config/simplesuite"
rm -rf "$HOME/.scriptorium-backups"

cd "$HOME"
rm -rf "$ROOT"

echo
echo "Burn complete."
