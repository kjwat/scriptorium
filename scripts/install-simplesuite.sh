#!/bin/sh
set -eu

SCRIPTORIUM_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
case $(uname -s) in
    FreeBSD) default_suite_repository=https://github.com/kjwat/simplesuite-freebsd.git ;;
    *) default_suite_repository=https://github.com/kjwat/simplesuite.git ;;
esac
REPO_URL="${SIMPLESUITE_REPO_URL:-$default_suite_repository}"
DEST="${SIMPLESUITE_DIR:-$HOME/simplesuite}"
SIMPLESUITE_SCRIPTS="${SIMPLESUITE_SCRIPTS:-simplebrowse-webkitd simplebrowse-jsdump simplemail-fetch simplesuite-uninstall}"
SIMPLESUITE_INSTALL_REMINDERS="${SIMPLESUITE_INSTALL_REMINDERS:-1}"
SIMPLESUITE_INSTALL_PACKAGES="${SIMPLESUITE_INSTALL_PACKAGES:-auto}"
SIMPLESUITE_PROGRAM_FILTER="${SIMPLESUITE_PROGRAM_FILTER:-}"
SYSTEM_BIN_DIR="${SIMPLESUITE_SYSTEM_BIN_DIR:-/usr/local/bin}"
SYSTEM_DATA_DIR="${SIMPLESUITE_SYSTEM_DATA_DIR:-/usr/local/share/simplesuite}"
for destination in "$SYSTEM_BIN_DIR" "$SYSTEM_DATA_DIR"; do
    case "$destination" in
        "$HOME/.local"|"$HOME/.local/"*)
            echo 'SimpleSuite belongs in /usr/local; refusing a user-local installation.' >&2
            exit 2
            ;;
    esac
done
SYSTEM_DAEMON="${SIMPLESERVE_DAEMON_BINARY:-/usr/local/sbin/simpleserved}"
SIMPLESUITE_HOST_OS="$(uname -s 2>/dev/null || echo unknown)"
. "$SCRIPTORIUM_ROOT/scripts/resolve-simpleserve-role.sh"
. "$SCRIPTORIUM_ROOT/scripts/bounded-command.sh"
SIMPLESUITE_NETWORK_ROLE=$(scriptorium_resolve_simpleserve_role) || exit $?
case "$SIMPLESUITE_NETWORK_ROLE" in
    none) SIMPLESUITE_INSTALL_SIMPLESERVE=0 ;;
    client | server) SIMPLESUITE_INSTALL_SIMPLESERVE=1 ;;
esac
SIMPLESUITE_INSTALL_FREEBSD_HELPER="${SIMPLESUITE_INSTALL_FREEBSD_HELPER:-auto}"
ubuntu=0
os_release=${SCRIPTORIUM_OS_RELEASE_FILE:-/etc/os-release}
if [ "$SIMPLESUITE_HOST_OS" = Linux ] && [ -r "$os_release" ] &&
   grep -Eq '^ID=(ubuntu|"ubuntu")$' "$os_release"; then
    ubuntu=1
fi
if [ "$SIMPLESUITE_INSTALL_SIMPLESERVE" -eq 0 ]; then
    default_service_mode=skip
elif [ "$ubuntu" -eq 1 ] || { [ ! -e "$SYSTEM_DAEMON" ] && [ ! -L "$SYSTEM_DAEMON" ]; }; then
    default_service_mode=require
else
    default_service_mode=preserve
fi
SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM="${SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM:-$default_service_mode}"
FREEBSD_UNMOUNT_HELPER="${FREEBSD_UNMOUNT_HELPER:-/usr/local/libexec/simplefiles-freebsd-unmount}"
export SIMPLESUITE_INSTALL_SIMPLESERVE SIMPLESUITE_NETWORK_ROLE \
    SIMPLESUITE_INSTALL_FREEBSD_HELPER \
    SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM FREEBSD_UNMOUNT_HELPER
SIMPLESUITE_BUILD_INSTALL_PACKAGES=0
SIMPLESUITE_ASSETS="
simplecal-alarm.mp3
simplewords-typewriter.wav
simplewords-typewriter-alt.wav
simplewords-typewriter-space.wav
simplewords-typewriter-enter.wav
simplewords-typewriter-delete.wav
simplewords-typewriter-NOTICE.md
install-source
install-manifest
command-abbreviations
program-manifest.sh
"
SIMPLESUITE_PROGRAMS=
SIMPLESUITE_COMMAND_ALIASES=
if [ "$SIMPLESUITE_HOST_OS" = Darwin ]; then
    SIMPLESUITE_SCRIPTS="$SIMPLESUITE_SCRIPTS simplefiles-macos-helper simplevis-macos-capture"
fi
if [ "$SIMPLESUITE_HOST_OS" = Linux ]; then
    SIMPLESUITE_SCRIPTS="$SIMPLESUITE_SCRIPTS simplevol-audio"
    SIMPLESUITE_ASSETS="$SIMPLESUITE_ASSETS simplevol-meter.so SIMPLEVOL.md"
fi

case "$SIMPLESUITE_INSTALL_SIMPLESERVE" in
    0 | 1) ;;
    *)
        echo "SIMPLESUITE_INSTALL_SIMPLESERVE must be 0 or 1." >&2
        exit 2
        ;;
esac


case "$SIMPLESUITE_INSTALL_REMINDERS" in
    0 | 1) ;;
    *)
        echo "SIMPLESUITE_INSTALL_REMINDERS must be 0 or 1." >&2
        exit 2
        ;;
esac

case "$SIMPLESUITE_INSTALL_PACKAGES" in
    0 | 1 | auto) ;;
    *)
        echo "SIMPLESUITE_INSTALL_PACKAGES must be 0, 1, or auto." >&2
        exit 2
        ;;
esac

case "$SIMPLESUITE_INSTALL_FREEBSD_HELPER" in
    auto | yes | true | 1 | require | skip | no | false | 0) ;;
    *)
        echo "SIMPLESUITE_INSTALL_FREEBSD_HELPER must be auto, require, or skip." >&2
        exit 2
        ;;
esac

case "$SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM" in
    preserve | auto | yes | true | 1 | require | skip | no | false | 0) ;;
    *)
        echo "SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM must be preserve, auto, require, or skip." >&2
        exit 2
        ;;
esac

service_install=0
case "$SIMPLESUITE_HOST_OS:$SIMPLESUITE_INSTALL_SIMPLESERVE:$SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM" in
    Darwin:1:*|FreeBSD:1:*|Linux:1:*)
        case "$SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM" in
            preserve|skip|no|false|0) ;;
            *)
                if [ "$ubuntu" -eq 1 ] || { [ ! -e "$SYSTEM_DAEMON" ] && [ ! -L "$SYSTEM_DAEMON" ]; }; then
                    service_install=1
                fi
                ;;
        esac
        ;;
esac

trap 'exit 130' INT
trap 'exit 143' TERM

prepend_pkgconfig_dir() {
    pkgconfig_dir=$1
    [ -d "$pkgconfig_dir" ] || return 0

    case ":${PKG_CONFIG_PATH:-}:" in
        *":$pkgconfig_dir:"*) ;;
        *) PKG_CONFIG_PATH="$pkgconfig_dir${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" ;;
    esac
}

configure_homebrew_build_environment() {
    [ "$(uname -s 2>/dev/null || echo unknown)" = Darwin ] || return 0

    if ! command -v brew >/dev/null 2>&1; then
        for brew_candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            [ -x "$brew_candidate" ] || continue
            PATH="${brew_candidate%/*}:$PATH"
            export PATH
            break
        done
    fi
    if ! command -v brew >/dev/null 2>&1; then
        echo "Homebrew is required to build SimpleSuite on macOS." >&2
        exit 1
    fi

    # Keg-only formula metadata is not necessarily on the default search path.
    for formula in ncurses glib curl openssl@3; do
        formula_prefix=$(brew --prefix "$formula" 2>/dev/null) || {
            echo "Required Homebrew formula is not installed: $formula" >&2
            exit 1
        }
        for pkgconfig_dir in "$formula_prefix/lib/pkgconfig" \
                             "$formula_prefix/share/pkgconfig"; do
            prepend_pkgconfig_dir "$pkgconfig_dir"
        done
    done
    export PKG_CONFIG_PATH
}

directory_has_entries() {
    [ -d "$1" ] || return 1

    for entry in "$1"/.[!.]* "$1"/..?* "$1"/*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        return 0
    done

    return 1
}

install_packages_if_needed() {
    case "$SIMPLESUITE_INSTALL_PACKAGES" in
        0)
            return 0
            ;;
        auto)
            case "$(uname -s 2>/dev/null || true)" in
                Darwin|FreeBSD) ;;
                *) return 0 ;;
            esac
            ;;
    esac

    if [ ! -x "$SCRIPTORIUM_ROOT/scripts/install-packages.sh" ]; then
        if [ "$SIMPLESUITE_INSTALL_PACKAGES" = 1 ]; then
            echo "SIMPLESUITE_INSTALL_PACKAGES=1, but scripts/install-packages.sh was not found." >&2
            exit 1
        fi
        return 0
    fi

    "$SCRIPTORIUM_ROOT/scripts/install-packages.sh"
    SIMPLESUITE_BUILD_INSTALL_PACKAGES=0
}

install_packages_if_needed

if ! command -v git >/dev/null 2>&1; then
    echo "git is required to install SimpleSuite." >&2
    exit 1
fi

mkdir -p "$(dirname "$DEST")"

if [ -e "$DEST/.git" ]; then
    echo "SimpleSuite already cloned at $DEST"
    case ${SCRIPTORIUM_OFFLINE:-0} in
    1) echo 'Offline installation requested; building the existing local checkout.' ;;
    0)
    if scriptorium_bounded 30 env GIT_TERMINAL_PROMPT=0 \
        GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=5 -o ConnectionAttempts=1}" \
        git -C "$DEST" -c http.lowSpeedLimit=1 -c http.lowSpeedTime=5 fetch; then
        if ! git -C "$DEST" merge --ff-only '@{upstream}'; then
            echo "Cannot fast-forward SimpleSuite at $DEST; resolve the checkout state." >&2
            exit 1
        fi
        if [ "$(git -C "$DEST" rev-parse HEAD)" != "$(git -C "$DEST" rev-parse '@{upstream}')" ]; then
            echo 'SimpleSuite has unpublished local commits; refusing to call this an upstream installation.' >&2
            exit 1
        fi
    else
        echo 'Cannot refresh SimpleSuite; the installed programs have not been replaced.' >&2
        echo 'For an intentional cached installation, set SCRIPTORIUM_OFFLINE=1.' >&2
        exit 1
    fi
    ;;
    *) echo 'SCRIPTORIUM_OFFLINE must be 0 or 1.' >&2; exit 2 ;;
    esac
else
    [ "${SCRIPTORIUM_OFFLINE:-0}" != 1 ] || {
        echo "Offline installation needs an existing checkout at $DEST." >&2
        exit 1
    }
    if [ -d "$DEST" ] && directory_has_entries "$DEST"; then
        echo "SimpleSuite destination exists and is not a Git checkout: $DEST" >&2
        echo "Move it aside or set SIMPLESUITE_DIR to a different path." >&2
        exit 1
    fi
    scriptorium_bounded 60 env GIT_TERMINAL_PROMPT=0 \
        GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=5 -o ConnectionAttempts=1}" \
        git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=5 clone "$REPO_URL" "$DEST" || {
        echo "Unable to clone SimpleSuite into $DEST. Check connectivity and Git read access to the private repository." >&2
        exit 1
    }
fi

SIMPLESUITE_RESOLVED_SHA=$(git -C "$DEST" rev-parse --verify HEAD^{commit}) || {
    echo "Could not resolve the fetched SimpleSuite commit." >&2
    exit 1
}
if [ -n "$(git -C "$DEST" status --porcelain --untracked-files=normal)" ]; then
    echo "SimpleSuite release checkout is dirty after update: $DEST" >&2
    echo "Review or remove local changes before building an installable image." >&2
    exit 1
fi
if [ -f "$DEST/SIMPLEOS-PLATFORM" ]; then
    sh "$DEST/require-platform.sh" "$DEST" simplesuite
elif [ "$SIMPLESUITE_HOST_OS" = FreeBSD ] && [ -z "${SIMPLESUITE_REPO_URL+x}" ]; then
    echo 'FreeBSD requires the separate kjwat/simplesuite-freebsd source tree.' >&2
    exit 1
fi
if [ ! -r "$DEST/program-manifest.sh" ]; then
    echo "SimpleSuite checkout has no program manifest: $DEST/program-manifest.sh" >&2
    exit 1
fi
. "$DEST/program-manifest.sh"
SIMPLESUITE_PROGRAMS=$(simplesuite_programs "$SIMPLESUITE_HOST_OS" \
    "$SIMPLESUITE_INSTALL_SIMPLESERVE")
SIMPLESUITE_COMMAND_ALIASES=$(simplesuite_program_aliases \
    "$SIMPLESUITE_HOST_OS" "$SIMPLESUITE_INSTALL_SIMPLESERVE")
# Stage standalone desktop applications for full and filtered builds.
if [ "$SIMPLESUITE_HOST_OS" = Linux ] && command -v simplesuite_desktop_aliases >/dev/null; then
    for mapping in $(simplesuite_desktop_aliases Linux); do
        case "$mapping" in
            astro:simpleastro|translate:simpletranslate)
                SIMPLESUITE_PROGRAMS="$SIMPLESUITE_PROGRAMS ${mapping#*:}"
                SIMPLESUITE_COMMAND_ALIASES="$SIMPLESUITE_COMMAND_ALIASES
$mapping"
                ;;
        esac
    done
fi
for suite_program in $SIMPLESUITE_PROGRAMS; do
    if [ "$suite_program" = simplebright ]; then
        SIMPLESUITE_ASSETS="$SIMPLESUITE_ASSETS SIMPLEBRIGHT.md wlr-gamma-control-NOTICE"
    fi
    if [ "$suite_program" = simplechange ]; then
        case " $SIMPLESUITE_SCRIPTS " in
            *' simplechange-engine '*) ;;
            *) SIMPLESUITE_SCRIPTS="$SIMPLESUITE_SCRIPTS simplechange-engine" ;;
        esac
        SIMPLESUITE_ASSETS="$SIMPLESUITE_ASSETS SIMPLECHANGE.md screenshots/simplechange.png screenshots/simplechange-document.png screenshots/simplechange-ebook.png"
    fi
done
export SIMPLESUITE_RESOLVED_SHA

configure_homebrew_build_environment

case "$SIMPLESUITE_HOST_OS" in
    Darwin|FreeBSD)
        MAKE=${MAKE:-gmake}
        export MAKE
        ;;
esac

if [ -n "$SIMPLESUITE_PROGRAM_FILTER" ]; then
    if [ "$ubuntu" -eq 1 ] && [ "$service_install" -eq 1 ]; then
        case " $SIMPLESUITE_PROGRAM_FILTER " in
            *' simpleserve '*|*' simpleserved '*)
                case " $SIMPLESUITE_PROGRAM_FILTER " in
                    *' simpleserve '*) ;;
                    *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simpleserve" ;;
                esac
                case " $SIMPLESUITE_PROGRAM_FILTER " in
                    *' simpleserved '*) ;;
                    *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simpleserved" ;;
                esac
                ;;
            *) service_install=0 ;;
        esac
    else
        service_install=0
    fi
    # Partial installs must also teach the installed uninstaller about new apps.
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplesuite-uninstall '*) ;;
        *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simplesuite-uninstall" ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplemail '*)
            case " $SIMPLESUITE_PROGRAM_FILTER " in
                *' simplemail-fetch '*) ;;
                *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simplemail-fetch" ;;
            esac
            ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplevol '*)
            case " $SIMPLESUITE_PROGRAM_FILTER " in
                *' simplevol-audio '*) ;;
                *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simplevol-audio" ;;
            esac
            ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplechange '*)
            case " $SIMPLESUITE_PROGRAM_FILTER " in
                *' simplechange-engine '*) ;;
                *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simplechange-engine" ;;
            esac
            ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplebook '* | *' simplechange '*)
            case " $SIMPLESUITE_PROGRAM_FILTER " in
                *' simplebook-mobi '*) ;;
                *) SIMPLESUITE_PROGRAM_FILTER="$SIMPLESUITE_PROGRAM_FILTER simplebook-mobi" ;;
            esac
            ;;
    esac
    make_cmd=${MAKE:-make}
    for program in $SIMPLESUITE_PROGRAM_FILTER; do
        listed=0
        for allowed_program in $SIMPLESUITE_PROGRAMS $SIMPLESUITE_SCRIPTS; do
            if [ "$allowed_program" = "$program" ]; then
                listed=1
                break
            fi
        done
        if [ "$listed" -ne 1 ]; then
            echo "Refusing program outside the SimpleSuite master list: $program" >&2
            exit 2
        fi
        case $program in
            simplesuite-uninstall | simplebrowse-jsdump | simplemail-fetch | simplevol-audio | simplechange-engine | simpleastro | simpletranslate)
                ;;
            simplebrowse-webkitd)
                if [ "$SIMPLESUITE_HOST_OS" = Darwin ]; then
                    (cd "$DEST" && "$make_cmd" "$program")
                fi
                ;;
            simpleserved)
                if [ "$service_install" -eq 1 ]; then
                    (cd "$DEST" && "$make_cmd" simpleserved)
                fi
                ;;
            *)
                (cd "$DEST" && "$make_cmd" \
                    SIMPLESUITE_SOURCE_SHA="$SIMPLESUITE_RESOLVED_SHA" \
                    "$program")
                ;;
        esac
    done
elif [ -x "$DEST/build.sh" ] || [ -f "$DEST/Makefile" ]; then
    # Stage executables and shared assets before publishing the system install.
    # A failed build must not leave ~/.local/bin copies shadowing SimpleOS.
    # User configuration is still created as the invoking user.
    install_stage=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-suite-install.XXXXXX")
    trap 'rm -rf -- "$install_stage"' EXIT
    if [ -x "$DEST/build.sh" ]; then
        (cd "$DEST" && \
            SIMPLESUITE_INSTALL_PACKAGES="$SIMPLESUITE_BUILD_INSTALL_PACKAGES" \
            SIMPLESUITE_INSTALL_SIMPLESERVE="$SIMPLESUITE_INSTALL_SIMPLESERVE" \
            SIMPLESUITE_NETWORK_ROLE="$SIMPLESUITE_NETWORK_ROLE" \
            SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=skip \
            SIMPLESUITE_SOURCE_SHA="$SIMPLESUITE_RESOLVED_SHA" \
            SIMPLESUITE_REQUIRE_CLEAN=1 \
            ./build.sh "BINDIR=$install_stage/bin" \
                "SIMPLESUITE_DATADIR=$install_stage/share/simplesuite")
    else
        make_cmd=${MAKE:-make}
        (cd "$DEST" && "$make_cmd" \
            SIMPLESUITE_SOURCE_SHA="$SIMPLESUITE_RESOLVED_SHA" \
            SIMPLESUITE_REQUIRE_CLEAN=1 release-simplewords && \
            "$make_cmd" \
            SIMPLESUITE_SOURCE_SHA="$SIMPLESUITE_RESOLVED_SHA" \
            SIMPLESUITE_REQUIRE_CLEAN=1 "BINDIR=$install_stage/bin" \
            "SIMPLESUITE_DATADIR=$install_stage/share/simplesuite" install)
    fi
else
    echo "No build.sh or Makefile found in $DEST" >&2
    exit 1
fi

run_as_root() {
    if [ "$(id -u)" -eq 0 ] ||
       { [ -w "$SYSTEM_BIN_DIR" ] && [ -w "$SYSTEM_DATA_DIR" ]; }; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    elif command -v doas >/dev/null 2>&1; then
        doas "$@"
    else
        echo "Root privileges are required to install SimpleSuite in $SYSTEM_BIN_DIR." >&2
        exit 1
    fi
}

simplesuite_program_source() {
    case "$1" in
        simpleastro|simpletranslate)
            printf '%s\n' "$desktop_stage/usr/local/bin/$1"
            return ;;
    esac
    if [ -n "${install_stage:-}" ]; then
        printf '%s\n' "$install_stage/bin/$1"
        return
    fi
    case $1 in
        simplesuite-uninstall)
            printf '%s\n' "$DEST/uninstall.sh"
            ;;
        simplebrowse-webkitd)
            if [ "$SIMPLESUITE_HOST_OS" = Darwin ]; then
                printf '%s\n' "$DEST/build/$1"
            else
                printf '%s\n' "$DEST/$1"
            fi
            ;;
        simplebrowse-jsdump | simplemail-fetch | simplevol-audio | simplechange-engine)
            printf '%s\n' "$DEST/$1"
            ;;
        *)
            printf '%s\n' "$DEST/build/$1"
            ;;
    esac
}

install_definitive_program() {
    program=$1

    # Install the privileged daemon and its service together below.
    if [ "$program" = simpleserved ]; then
        return 0
    fi

    source_path=$(simplesuite_program_source "$program")
    if [ ! -f "$source_path" ] || [ ! -r "$source_path" ] ||
       { [ "$program" != simplevol-audio ] && [ ! -x "$source_path" ]; }; then
        echo "Missing SimpleSuite build/install source: $source_path" >&2
        exit 1
    fi

    target_path=$SYSTEM_BIN_DIR/$program
    target_tmp=$SYSTEM_BIN_DIR/.$program.scriptorium.$$

    # Stage first, then atomically replace the bundled SimpleOS copy.  This
    # gives us the intended wipe-and-replace semantics without leaving a
    # missing command if the copy itself fails.
    run_as_root mkdir -p "$SYSTEM_BIN_DIR"
    run_as_root rm -f "$target_tmp"
    run_as_root install -m 0755 "$source_path" "$target_tmp"
    run_as_root mv -f "$target_tmp" "$target_path"
    cmp "$source_path" "$target_path" || {
        echo "Installed program differs from the verified build: $target_path" >&2
        exit 1
    }

    # Older Scriptorium installs shadowed /usr/local/bin from ~/.local/bin.
    # Remove that second copy so the systemwide install is definitive.
    rm -f "$HOME/.local/bin/$program"
    printf '  replaced: %s\n' "$target_path"
}

install_simpleserve_service() {
    [ -x "$DEST/install-simpleserve-system.sh" ] || {
        echo "Missing SimpleServe service installer: $DEST/install-simpleserve-system.sh" >&2
        exit 1
    }
    echo "Installing the SimpleServe $SIMPLESUITE_NETWORK_ROLE service."
    run_as_root env SIMPLESUITE_NETWORK_ROLE="$SIMPLESUITE_NETWORK_ROLE" \
        SIMPLESERVE_CLIENT_BINARY="$SYSTEM_BIN_DIR/simpleserve" \
        SIMPLESERVE_SYSTEM_TEST_MODE="${SIMPLESERVE_SYSTEM_TEST_MODE:-0}" \
        SIMPLESERVE_SYSTEM_ROOT="${SIMPLESERVE_SYSTEM_ROOT:-}" \
        SIMPLESERVE_SYSTEM_INIT="${SIMPLESERVE_SYSTEM_INIT:-}" \
        "$DEST/install-simpleserve-system.sh" "$DEST/build/simpleserved"
    if ! cmp -s "$DEST/build/simpleserved" "$SYSTEM_DAEMON"; then
        echo "Installed SimpleServe daemon differs from the verified build: $SYSTEM_DAEMON" >&2
        exit 1
    fi
    if [ "$ubuntu" -eq 1 ] && [ "${SIMPLESERVE_SYSTEM_TEST_MODE:-0}" = 0 ]; then
        run_as_root sh "$SCRIPTORIUM_ROOT/scripts/activate-ubuntu-simpleserve.sh" \
            "$SYSTEM_DAEMON" /var/lib/simpleserve/mounts.conf
    fi
}

install_shared_asset() {
    source_path=$1
    target_path=${3:-$SYSTEM_DATA_DIR}/$2
    asset_dir=${target_path%/*}
    target_tmp=$asset_dir/.${target_path##*/}.scriptorium.$$
    run_as_root mkdir -p "$asset_dir"
    run_as_root install -m 0644 "$source_path" "$target_tmp"
    run_as_root mv -f "$target_tmp" "$target_path"
    cmp "$source_path" "$target_path" || {
        echo "Installed asset differs from its source: $target_path" >&2
        exit 1
    }
}

if [ -n "$SIMPLESUITE_PROGRAM_FILTER" ]; then
    definitive_programs=$SIMPLESUITE_PROGRAM_FILTER
else
    definitive_programs="$SIMPLESUITE_PROGRAMS $SIMPLESUITE_SCRIPTS"
fi

desktop_stage=
for program in $definitive_programs; do
    case "$program" in simpleastro|simpletranslate) ;; *) continue ;; esac
    if [ -n "${install_stage:-}" ]; then
        desktop_stage="$install_stage/desktop"
        printf '%s %s\n' "${program#simple}" "$program" >>"$install_stage/share/simplesuite/command-abbreviations"
    elif [ -z "$desktop_stage" ]; then
        desktop_stage=$(mktemp -d "${TMPDIR:-/tmp}/scriptorium-desktop.XXXXXX")
        trap 'rm -rf -- "$desktop_stage"' EXIT
    fi
    DESTDIR="$desktop_stage" "$DEST/install-$program.sh" --no-deps
done

for program in $definitive_programs; do
    [ "$program" = simplemp3 ] || continue
    echo "Preparing SimpleMP3 dependencies"
    simplemp3_source=$(simplesuite_program_source "$program")
    if [ "${SCRIPTORIUM_OFFLINE:-0}" = 1 ]; then
        if ! "$simplemp3_source" --prepare --no-update; then
            echo "SimpleMP3 will recheck dependencies at launch." >&2
        fi
    else
        "$simplemp3_source" --prepare
    fi
    break
done

echo "Installing definitive SimpleSuite in $SYSTEM_BIN_DIR"
for program in $definitive_programs; do
    install_definitive_program "$program"
    case "$program" in
        simpleastro) desktop=org.simplesuite.Simpleastro.desktop; extra=appraisals.sqlite3 ;;
        simpletranslate) desktop=org.simplesuite.Simpletranslate.desktop; extra= ;;
        *) continue ;;
    esac
    for file in "$program.svg" README.md ubuntu-packages.txt $extra; do
        install_shared_asset "$desktop_stage/usr/local/share/simplesuite/$program/$file" "$program/$file"
    done
    install_shared_asset "$desktop_stage/usr/local/share/applications/$desktop" "$desktop" \
        "${SYSTEM_DATA_DIR%/*}/applications"
done

# A previous installer may have left this symlink pointing straight into the
# newly rebuilt tree. Remove it even when simpleserved was not selected, so
# commands resolve to the system service binary.
rm -f "$HOME/.local/bin/simpleserved"

echo "Removing legacy SimpleSuite short-command symlinks"
for alias_mapping in $SIMPLESUITE_COMMAND_ALIASES; do
    short_command=${alias_mapping%%:*}
    full_command=${alias_mapping#*:}
    for alias_dir in "$HOME/.local/bin" "$SYSTEM_BIN_DIR"; do
        alias_path=$alias_dir/$short_command
        [ -L "$alias_path" ] || continue
        case $(readlink "$alias_path") in
            "$full_command"|"$alias_dir/$full_command")
                if [ "$alias_dir" = "$SYSTEM_BIN_DIR" ]; then
                    run_as_root rm -f "$alias_path"
                else
                    rm -f "$alias_path"
                fi
                printf '  removed: %s (shell alias targets %s)\n' \
                    "$alias_path" "$full_command"
                ;;
        esac
    done
done

if [ -n "$SIMPLESUITE_PROGRAM_FILTER" ]; then
    # Keep command discovery current without claiming a new full-suite build.
    mkdir -p "$DEST/build"
    printf '%s\n' "$SIMPLESUITE_COMMAND_ALIASES" | tr ':' ' ' >"$DEST/build/command-abbreviations"
    filtered_assets='program-manifest.sh command-abbreviations'
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplebright '*) filtered_assets="$filtered_assets SIMPLEBRIGHT.md wlr-gamma-control-NOTICE" ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplechange '*)
            filtered_assets="$filtered_assets SIMPLECHANGE.md screenshots/simplechange.png screenshots/simplechange-document.png screenshots/simplechange-ebook.png"
            ;;
    esac
    case " $SIMPLESUITE_PROGRAM_FILTER " in
        *' simplevol '*)
            filtered_assets="$filtered_assets simplevol-meter.so SIMPLEVOL.md"
            ;;
    esac
    run_as_root mkdir -p "$SYSTEM_DATA_DIR"
    for asset in $filtered_assets; do
        case $asset in
            *.so | command-abbreviations) source_path=$DEST/build/$asset ;;
            wlr-gamma-control-NOTICE) source_path=$DEST/protocols/$asset ;;
            *) source_path=$DEST/$asset ;;
        esac
        install_shared_asset "$source_path" "$asset"
    done
    if [ "$service_install" -eq 1 ]; then
        install_simpleserve_service
    fi
    exit 0
fi

run_as_root mkdir -p "$SYSTEM_DATA_DIR"
for asset in $SIMPLESUITE_ASSETS; do
    source_path=$install_stage/share/simplesuite/$asset
    install_shared_asset "$source_path" "$asset"
done

case "$SIMPLESUITE_HOST_OS:$SIMPLESUITE_INSTALL_SIMPLESERVE:$SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM" in
    Darwin:0:*|FreeBSD:0:*|Linux:0:*) ;;
    Darwin:1:skip|Darwin:1:no|Darwin:1:false|Darwin:1:0|FreeBSD:1:skip|FreeBSD:1:no|FreeBSD:1:false|FreeBSD:1:0|Linux:1:skip|Linux:1:no|Linux:1:false|Linux:1:0) ;;
    Darwin:1:preserve|FreeBSD:1:preserve|Linux:1:preserve)
        [ -x "$SYSTEM_DAEMON" ] || {
            echo "Preserved SimpleServe daemon is missing or not executable: $SYSTEM_DAEMON" >&2
            exit 1
        }
        printf '  preserved: %s\n' "$SYSTEM_DAEMON"
        ;;
    Darwin:1:*|FreeBSD:1:*|Linux:1:*)
        if [ "$service_install" -eq 1 ]; then
            install_simpleserve_service
        fi
        ;;
esac

if [ "$SIMPLESUITE_INSTALL_REMINDERS" -eq 1 ]; then
    if [ -x "$SYSTEM_BIN_DIR/simplecal" ]; then
        "$SYSTEM_BIN_DIR/simplecal" --install-reminders || echo "Warning: SimpleCal reminder setup failed; run simplecal --install-reminders later." >&2
    elif command -v simplecal >/dev/null 2>&1; then
        simplecal --install-reminders || echo "Warning: SimpleCal reminder setup failed; run simplecal --install-reminders later." >&2
    fi
fi
