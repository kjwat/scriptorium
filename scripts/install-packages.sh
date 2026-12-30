#!/bin/sh
set -eu

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
family="$("$ROOT/scripts/detect-platform.sh")"
package_scope=${SCRIPTORIUM_PACKAGES_SCOPE:-all}
noninteractive=${SCRIPTORIUM_NONINTERACTIVE:-0}

case "$noninteractive" in
    0) ;;
    1) ;;
    *)
        echo "SCRIPTORIUM_NONINTERACTIVE must be 0 or 1." >&2
        exit 2
        ;;
esac

case "$package_scope" in
    all | network | existing-build) ;;
    *)
        echo "SCRIPTORIUM_PACKAGES_SCOPE must be all, network, or existing-build." >&2
        exit 2
        ;;
esac

. "$ROOT/scripts/resolve-simpleserve-role.sh"
network_role=$(scriptorium_resolve_simpleserve_role) || exit $?
if [ "$network_role" = none ]; then
    install_simpleserve=0
else
    install_simpleserve=1
fi

platform_id() {
    if [ "$(uname -s 2>/dev/null || echo unknown)" = Darwin ]; then
        printf '%s\n' macos
        return
    fi
    if [ "$(uname -s 2>/dev/null || echo unknown)" = FreeBSD ]; then
        printf '%s\n' freebsd
        return
    fi

    [ -r /etc/os-release ] || {
        printf '%s\n' unknown
        return
    }

    awk -F= '
        $1 == "ID" {
            value = substr($0, index($0, "=") + 1)
            gsub(/^[\047"]|[\047"]$/, "", value)
            if (value ~ /^[A-Za-z0-9._-]+$/)
                print tolower(value)
            else
                print "unknown"
            found=1
            exit
        }
        END { if (!found) print "unknown" }
    ' /etc/os-release
}

distro_id="$(platform_id)"

case "$install_simpleserve" in
    0 | 1) ;;
    *)
        echo "SIMPLESUITE_INSTALL_SIMPLESERVE must be 0 or 1." >&2
        exit 2
        ;;
esac
export SIMPLESUITE_INSTALL_SIMPLESERVE="$install_simpleserve"
export SIMPLESUITE_NETWORK_ROLE="$network_role"

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

have_calibre() {
    if have_cmd ebook-convert && have_cmd calibre-debug; then
        if [ "$family" != alpine ] || calibre-debug -c 'from calibre_extensions import podofo' >/dev/null 2>&1; then
            return 0
        fi
    fi
    for calibre_dir in /opt/calibre /Applications/calibre.app/Contents/MacOS; do
        if [ -x "$calibre_dir/ebook-convert" ] && [ -x "$calibre_dir/calibre-debug" ]; then
            if [ "$family" != alpine ] || "$calibre_dir/calibre-debug" -c 'from calibre_extensions import podofo' >/dev/null 2>&1; then
                return 0
            fi
        fi
    done
    return 1
}

have_libreoffice() {
    have_cmd soffice || have_cmd libreoffice ||
        [ -x /Applications/LibreOffice.app/Contents/MacOS/soffice ]
}

as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif have_cmd sudo; then
        if [ "$noninteractive" -eq 1 ]; then
            sudo -n "$@"
        else
            sudo "$@"
        fi
    else
        printf 'Root privileges are required, but sudo is not installed.\n' >&2
        printf 'Run the installer as root or install/configure sudo first.\n' >&2
        return 127
    fi
}

have_pkgconfig() {
    pkg-config --exists "$1" >/dev/null 2>&1
}

have_any_editor() {
    have_cmd nano || have_cmd vim || have_cmd nvim || have_cmd emacs || have_cmd micro
}

have_gnu_make() {
    (have_cmd make && make --version 2>/dev/null | grep -q 'GNU Make') ||
        (have_cmd gmake && gmake --version 2>/dev/null | grep -q 'GNU Make')
}

have_reminder_scheduler() {
    if [ "$family" = macos ]; then
        have_cmd launchctl
        return
    fi
    have_cmd crontab ||
        (have_cmd systemctl && systemctl --user show-environment >/dev/null 2>&1)
}

network_dependencies_already_present() {
    [ "$network_role" != none ] || return 0

    have_cmd ssh || return 1
    have_cmd sshd || return 1

    case "$family" in
        macos)
            have_cmd dns-sd || return 1
            have_cmd launchctl || return 1
            have_cmd mount_nfs || return 1
            if [ "$network_role" = server ]; then
                have_cmd nfsd || return 1
                have_cmd sharing || return 1
            fi
            ;;
        freebsd)
            have_pkgconfig avahi-client || return 1
            have_cmd avahi-daemon || return 1
            have_cmd avahi-browse || return 1
            have_cmd mount_nfs || return 1
            if [ "$network_role" = server ]; then
                have_cmd blkid || return 1
                have_cmd avahi-publish-service || return 1
                have_cmd nfsd || return 1
            fi
            ;;
        *)
            have_pkgconfig avahi-client || return 1
            have_cmd avahi-daemon || return 1
            have_cmd avahi-browse || return 1
            have_cmd mount.nfs || return 1
            have_cmd mount.cifs || return 1
            if [ "$network_role" = server ]; then
                have_cmd blkid || return 1
                have_cmd avahi-publish-service || return 1
                have_cmd exportfs || return 1
                have_cmd smbd || return 1
                have_cmd testparm || return 1
            fi
            ;;
    esac
    return 0
}

version_at_least_14_2() (
    IFS=.
    set -- $1
    major=${1:-0}
    minor=${2:-0}
    case "$major:$minor" in
        *[!0-9:]*) return 1 ;;
    esac
    [ "$major" -gt 14 ] ||
        { [ "$major" -eq 14 ] && [ "$minor" -ge 2 ]; }
)

prepare_homebrew_path() {
    [ "$family" = macos ] || return 0
    have_cmd brew && return 0

    for brew_candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        [ -x "$brew_candidate" ] || continue
        PATH="${brew_candidate%/*}:$PATH"
        export PATH
        return 0
    done
}

validate_macos_host() {
    [ "$family" = macos ] || return 0

    macos_version=$(sw_vers -productVersion 2>/dev/null || true)
    if ! version_at_least_14_2 "$macos_version"; then
        echo "SimpleSuite requires macOS 14.2 or newer (found ${macos_version:-unknown})." >&2
        exit 1
    fi

    if ! have_cmd xcode-select || ! xcode-select -p >/dev/null 2>&1 ||
       ! have_cmd xcrun || ! xcrun --find clang >/dev/null 2>&1; then
        echo "Apple Command Line Tools are required. Run: xcode-select --install" >&2
        exit 1
    fi

    sdk_version=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || true)
    if ! version_at_least_14_2 "$sdk_version"; then
        echo "The selected Xcode SDK must be 14.2 or newer (found ${sdk_version:-unknown})." >&2
        exit 1
    fi
}

configure_homebrew_pkgconfig() {
    [ "$family" = macos ] || return 0
    have_cmd brew || return 0

    for formula in ncurses glib gdk-pixbuf curl openssl@3 gtk+3 vte3 pcre2 cairo ffmpeg sdl2 libass fluid-synth libsidplayfp json-glib; do
        formula_prefix=$(brew --prefix "$formula" 2>/dev/null) || continue
        for pkgconfig_dir in "$formula_prefix/lib/pkgconfig" \
                             "$formula_prefix/share/pkgconfig"; do
            [ -d "$pkgconfig_dir" ] || continue
            case ":${PKG_CONFIG_PATH:-}:" in
                *":$pkgconfig_dir:"*) ;;
                *) PKG_CONFIG_PATH="$pkgconfig_dir${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" ;;
            esac
        done
    done
    export PKG_CONFIG_PATH
}

have_simplebrowse_js() {
    have_cmd python3 || return 1

    python3 - <<'PY' >/dev/null 2>&1
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gtk, WebKit2
PY
}

have_simplemp3_system_tools() {
    python3 -c 'import curses, ssl, sys; sys.exit(sys.version_info < (3, 10))' || return 1
    have_cmd ffprobe || return 1
    ffmpeg -hide_banner -encoders 2>/dev/null | grep -q ' libmp3lame ' || return 1
    case "$family" in
        alpine | void)
            node -e 'process.exit(Number(process.versions.node.split(".")[0]) < 22 ? 1 : 0)'
            ;;
    esac
}

astro_packages='python3 python3-gi python3-gi-cairo python3-cairo gir1.2-gtk-3.0 libswe2.0 swe-basic-data tzdata'

dependencies_already_present() {
    for dependency_command in \
        cc pkg-config git python3 pdftotext pdfinfo pdftohtml pdftoppm pandoc \
        c44 djvm djvused djvutxt ddjvu \
        zip unzip tar file less fzf links \
        mbsync msmtp calcurse curl rsync; do
        have_cmd "$dependency_command" || return 1
    done
    have_calibre || return 1
    have_libreoffice || return 1
    if [ "$family" = debian ]; then
        for package in $astro_packages; do
            [ "$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null)" = installed ] || return 1
        done
        python3 - >/dev/null 2>&1 <<'PY' || return 1
import subprocess
import ebooklib, fitz, gi, lxml
from PIL import Image
gi.require_version("Gtk", "4.0")
gi.require_version("Secret", "1")
from gi.repository import Gtk, Secret
packs = subprocess.check_output(["tesseract", "--list-langs"], text=True).splitlines()
if not set("eng deu fra ita lat grc rus spa".split()).issubset(packs):
    raise SystemExit(1)
PY
    fi
    case "$(uname -s 2>/dev/null || true)" in
        Linux | Darwin) have_simplemp3_system_tools || return 1 ;;
    esac

    case "$family" in
        macos | freebsd)
            have_gnu_make || return 1
            ;;
        *)
            have_cmd make || return 1
            ;;
    esac

    case "$(uname -s 2>/dev/null || echo unknown)" in
        Linux)
            have_cmd sudo || return 1
            have_cmd lsblk || return 1
            ;;
        FreeBSD) have_cmd sudo || return 1 ;;
    esac

    have_any_editor || return 1
    have_pkgconfig ncursesw || return 1
    have_pkgconfig libcurl || return 1
    have_pkgconfig openssl || return 1
    have_pkgconfig gio-2.0 || return 1
    have_pkgconfig gdk-pixbuf-2.0 || return 1
    have_cmd glib-compile-resources || return 1
    have_cmd fc-match || return 1
    have_pkgconfig 'gtk+-3.0 >= 3.24' || return 1
    have_pkgconfig 'vte-2.91 >= 0.60' || return 1
    have_pkgconfig libpcre2-8 || return 1
    case "$(uname -s 2>/dev/null || true)" in
        Linux | FreeBSD)
            have_pkgconfig evince-view-3.0 || return 1
            have_pkgconfig evince-document-3.0 || return 1
            ;;
    esac
    case "$(uname -s 2>/dev/null || true)" in
        Linux | FreeBSD | Darwin)
            have_cmd c++ || return 1
            if [ "$family" != macos ]; then have_cmd update-desktop-database || return 1; fi
            for media_library in 'glib-2.0 >= 2.66' 'libavcodec >= 59' \
                'libavformat >= 59' libavutil libavfilter libswscale libswresample \
                sdl2 cairo libass fluidsynth libsidplayfp json-glib-1.0; do
                have_pkgconfig "$media_library" || return 1
            done
            ;;
    esac
    if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ] &&
       [ "${SIMPLENET_WITH_NM:-1}" != 0 ]; then
        have_pkgconfig 'libnm >= 1.24' || return 1
    fi
    # Reminder setup chooses the available user backend at activation time.

    case "$family" in
        macos | msys2) ;;
        freebsd)
            have_cmd python3 || return 1
            have_simplebrowse_js || return 1
            ;;
        *)
            have_cmd python3 || return 1
            have_simplebrowse_js || return 1
            ;;
    esac

    case "$family" in
        macos)
            have_cmd open || return 1
            ;;
        msys2)
            ;;
        freebsd)
            have_cmd xdg-open || return 1
            have_cmd gio || return 1
            have_cmd umount || return 1
            have_cmd bsdisks || return 1
            pkg info -e gvfs >/dev/null 2>&1 || return 1
            have_cmd e2fsck || return 1
            have_cmd exfatfsck || return 1
            have_cmd mount.exfat || return 1
            have_cmd ntfsfix || return 1
            have_cmd ifconfig || return 1
            have_cmd route || return 1
            have_cmd wpa_cli || return 1
            (have_cmd xclip || have_cmd xsel) || return 1
            have_cmd pactl || return 1
            have_cmd parec || return 1
            ;;
        *)
            for dependency_command in \
                xdg-open gio findmnt udisksctl e2fsck fsck.fat fsck.exfat \
                ntfsfix wl-copy wl-paste pactl parec; do
                have_cmd "$dependency_command" || return 1
            done
            (have_cmd xclip || have_cmd xsel) || return 1
            ;;
    esac

    network_dependencies_already_present || return 1

    if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ]; then
        have_pkgconfig x11 || return 1
        have_pkgconfig xrandr || return 1
        have_pkgconfig wayland-client || return 1
        have_cmd brightnessctl || return 1
        have_cmd ddcutil || return 1
    fi

    return 0
}

if [ "$package_scope" = existing-build ]; then
    for tool in git curl python3 update-desktop-database; do
        have_cmd "$tool" || exit 1
    done
    have_simplemp3_system_tools || exit 1
    network_dependencies_already_present || exit 1
    "$ROOT/scripts/checkdeps.sh" --build-only
    exit $?
fi

if [ "$family" = unknown ]; then
    family_file=$HOME/.config/simplesuite/family

    if [ -f "$family_file" ]; then
        saved_family=
        IFS= read -r saved_family < "$family_file" || true

        case "$saved_family" in
            debian | arch | fedora | alpine | void | suse | freebsd)
                family=$saved_family
                ;;
            *)
                printf 'Invalid saved package family in %s\n' "$family_file" >&2
                exit 1
                ;;
        esac
    else
        printf '\nUnknown system detected.\n\n'
        while :; do
            printf '%s\n' \
                'Select package family:' \
                '1) debian (apt)' \
                '2) arch (pacman)' \
                '3) fedora (dnf)' \
                '4) alpine (apk)' \
                '5) void (xbps)' \
                '6) suse (zypper)' \
                '7) freebsd (pkg)'
            printf '\nEnter choice: '

            if ! IFS= read -r choice; then
                printf '\nUnable to read package family selection.\n' >&2
                exit 1
            fi

            case "$choice" in
                1) family=debian ;;
                2) family=arch ;;
                3) family=fedora ;;
                4) family=alpine ;;
                5) family=void ;;
                6) family=suse ;;
                7) family=freebsd ;;
                *)
                    printf '\nInvalid choice. Enter a number from 1 to 7.\n\n' >&2
                    continue
                    ;;
            esac
            break
        done

        mkdir -p "$HOME/.config/simplesuite"
        printf '%s\n' "$family" > "$family_file"
        chmod 600 "$family_file"
    fi
fi

prepare_homebrew_path
validate_macos_host
configure_homebrew_pkgconfig

if [ "$package_scope" = network ]; then
    if [ "$network_role" = none ]; then
        printf 'Trident networking is disabled; no network packages requested.\n'
        exit 0
    fi
    if network_dependencies_already_present; then
        printf 'Trident %s dependencies already present; skipping package manager install.\n' \
            "$network_role"
        exit 0
    fi
elif dependencies_already_present; then
    printf 'Package dependencies already present; skipping package manager install.\n'
    exit 0
fi

case "$distro_id" in
    rhel | centos | rocky | almalinux | ol | amzn)
        printf '%s\n' \
            'This RHEL-family release does not provide the complete Scriptorium' \
            'dependency set in its default official repositories.' \
            'Fedora is the supported DNF target. On this system, provision the' \
            'dependencies reported by scripts/checkdeps.sh (for example through' \
            'approved EPEL or vendor repositories), then rerun ./install.sh.' >&2
        exit 2
        ;;
    opensuse-leap | sles)
        printf '%s\n' \
            'This SUSE release does not provide the complete Scriptorium dependency' \
            'set in its default official repositories.' \
            'openSUSE Tumbleweed is the supported Zypper target. Provision every' \
            'dependency reported by scripts/checkdeps.sh, then rerun ./install.sh.' >&2
        exit 2
        ;;
esac

case "$family" in
    debian) package_manager=apt-get ;;
    arch) package_manager=pacman ;;
    fedora) package_manager=dnf ;;
    alpine) package_manager=apk ;;
    void) package_manager=xbps-install ;;
    suse) package_manager=zypper ;;
    macos) package_manager=brew ;;
    freebsd) package_manager=pkg ;;
    *) package_manager= ;;
esac

if [ -n "$package_manager" ] && ! have_cmd "$package_manager"; then
    printf 'Detected package family %s, but %s is not available on PATH.\n' \
        "$family" "$package_manager" >&2
    exit 1
fi

if [ "$family" != macos ] && [ "$(id -u)" -ne 0 ] && ! have_cmd sudo; then
    printf 'Package installation needs root privileges, but sudo is unavailable.\n' >&2
    printf 'Run ./install.sh as root or install/configure sudo first.\n' >&2
    exit 1
fi

simpleserve_packages=
if [ "$install_simpleserve" -eq 1 ]; then
    case "$family" in
        debian) simpleserve_packages="libavahi-client-dev nfs-common avahi-daemon avahi-utils cifs-utils openssh-client openssh-server" ;;
        void) simpleserve_packages="avahi-libs-devel nfs-utils avahi avahi-utils cifs-utils openssh" ;;
        arch) simpleserve_packages="nfs-utils avahi cifs-utils openssh" ;;
        alpine) simpleserve_packages="avahi-dev nfs-utils avahi avahi-openrc avahi-tools cifs-utils openssh" ;;
        fedora) simpleserve_packages="avahi-devel nfs-utils avahi avahi-tools cifs-utils openssh-clients openssh-server" ;;
        suse) simpleserve_packages="libavahi-devel nfs-client avahi avahi-utils cifs-utils openssh openssh-server" ;;
        freebsd) simpleserve_packages="avahi-app" ;;
    esac
    if [ "$network_role" = server ]; then
        case "$family" in
            debian | suse) simpleserve_packages="$simpleserve_packages nfs-kernel-server samba" ;;
            void | arch | fedora) simpleserve_packages="$simpleserve_packages samba" ;;
            alpine) simpleserve_packages="$simpleserve_packages nfs-utils-openrc samba samba-server-openrc" ;;
            freebsd) simpleserve_packages="$simpleserve_packages e2fsprogs" ;;
        esac
    fi
fi

if [ "$package_scope" = network ]; then
    # shellcheck disable=SC2086
    "$ROOT/scripts/install-missing-packages.sh" "$family" $simpleserve_packages
    if ! network_dependencies_already_present; then
        printf 'Trident %s dependencies remain unavailable; review the commands reported below.\n' "$network_role" >&2
        "$ROOT/scripts/checkdeps.sh" || true
        exit 1
    fi
    printf 'Trident %s package installation verified.\n' "$network_role"
    exit 0
fi

simplenet_packages=
if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ] &&
   [ "${SIMPLENET_WITH_NM:-1}" != 0 ]; then
    case "$family" in
        debian) simplenet_packages=libnm-dev ;;
        void | suse) simplenet_packages=NetworkManager-devel ;;
        arch) simplenet_packages=libnm ;;
        alpine) simplenet_packages=networkmanager-dev ;;
        fedora) simplenet_packages=NetworkManager-libnm-devel ;;
    esac
fi

# Shared player, PDF reader and terminal build/runtime dependencies.
desktop_packages=
case "$family" in
    debian)
        ubuntu_media_packages=$("$ROOT/scripts/ubuntu-media-packages.sh" "${SCRIPTORIUM_OS_RELEASE_FILE:-/etc/os-release}")
        translate_packages='gir1.2-gtk-4.0 gir1.2-secret-1 python3-pil python3-ebooklib python3-lxml python3-fitz xdg-desktop-portal
            tesseract-ocr tesseract-ocr-eng tesseract-ocr-deu tesseract-ocr-fra tesseract-ocr-ita
            tesseract-ocr-lat tesseract-ocr-grc tesseract-ocr-rus tesseract-ocr-spa'
        desktop_packages="libgdk-pixbuf-2.0-dev libgtk-3-dev $ubuntu_media_packages poppler-data libvte-2.91-dev libpcre2-dev desktop-file-utils ffmpeg libcairo2-dev libavformat-dev libavcodec-dev libavutil-dev libavfilter-dev libswscale-dev libswresample-dev libsdl2-dev libass-dev libfluidsynth-dev libsidplayfp-dev libjson-glib-dev timgm6mb-soundfont"
        # FluidSynth accepts either JACK development provider. Keep an existing
        # JACK 2 runtime instead of letting APT replace it with JACK 1.
        if command -v dpkg-query >/dev/null 2>&1 &&
           [ "$(dpkg-query -W -f='${db:Status-Status}' libjack-jackd2-0 2>/dev/null || true)" = installed ]; then
            desktop_packages="$desktop_packages libjack-jackd2-dev"
        fi
        ;;
    arch)
        desktop_packages='gdk-pixbuf2 gtk3 evince vte3 pcre2 desktop-file-utils ffmpeg cairo sdl2 libass fluidsynth libsidplayfp json-glib soundfont-fluid'
        ;;
    void)
        desktop_packages='gdk-pixbuf-devel gtk+3-devel evince-devel vte3-devel pcre2-devel desktop-file-utils ffmpeg6 ffmpeg6-devel nodejs cairo-devel SDL2-devel libass-devel fluidsynth-devel libsidplayfp-devel json-glib-devel soundfont-fluid'
        ;;
    alpine)
        # Provision unavailable stable dependencies separately; never enable testing.
        desktop_packages='gdk-pixbuf-dev gtk+3.0-dev evince-dev vte3-dev pcre2-dev desktop-file-utils ffmpeg ffmpeg-dev nodejs cairo-dev sdl2-dev libass-dev fluidsynth-dev libsidplayfp-dev json-glib-dev soundfont-timgm'
        ;;
    fedora)
        fedora_ffmpeg_devel=ffmpeg-free-devel
        # Respect a complete FFmpeg provider already installed from RPM Fusion.
        if command -v rpm >/dev/null 2>&1 &&
           { rpm -q ffmpeg >/dev/null 2>&1 || rpm -q ffmpeg-devel >/dev/null 2>&1; }; then
            fedora_ffmpeg_devel=ffmpeg-devel
        fi
        desktop_packages="gdk-pixbuf2-devel gcc-c++ gtk3-devel evince-devel vte291-devel pcre2-devel desktop-file-utils ${fedora_ffmpeg_devel%-devel} $fedora_ffmpeg_devel cairo-devel SDL2-devel libass-devel fluidsynth-devel libsidplayfp-devel json-glib-devel fluid-soundfont-gm"
        ;;
    suse)
        desktop_packages='gdk-pixbuf2-devel gcc-c++ gtk3-devel evince-devel vte-devel pcre2-devel desktop-file-utils ffmpeg ffmpeg-devel cairo-devel pkgconfig(sdl2) libass-devel fluidsynth-devel libsidplayfp-devel json-glib-devel fluid-soundfont-gm'
        ;;
    freebsd)
        desktop_packages='gdk-pixbuf2 gtk3 evince vte3 pcre2 desktop-file-utils ffmpeg sdl2 libass fluidsynth libsidplayfp json-glib fluid-soundfont'
        ;;
    macos)
        desktop_packages='gdk-pixbuf gtk+3 vte3 pcre2 cairo ffmpeg sdl2 libass fluid-synth libsidplayfp json-glib'
        ;;
esac

# Simplebright: portable display libraries and optional hardware-access tools.
simplebright_packages=
if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ]; then
    case "$family" in
        debian) simplebright_packages="libx11-dev libxrandr-dev libwayland-dev brightnessctl ddcutil" ;;
        arch) simplebright_packages="libx11 libxrandr wayland brightnessctl ddcutil" ;;
        void) simplebright_packages="libX11-devel libXrandr-devel wayland-devel brightnessctl ddcutil" ;;
        alpine) simplebright_packages="libx11-dev libxrandr-dev wayland-dev brightnessctl ddcutil" ;;
        fedora) simplebright_packages="libX11-devel libXrandr-devel wayland-devel brightnessctl ddcutil" ;;
        suse) simplebright_packages="libX11-devel libXrandr-devel wayland-devel brightnessctl ddcutil" ;;
    esac
fi

# Effects plugins do not select, replace or enable an audio server.
simplevol_packages=
if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ]; then
    case "$family" in
        debian|arch|void|alpine|fedora) simplevol_packages=lsp-plugins-lv2 ;;
        suse) simplevol_packages=lsp-plugins ;;
    esac
fi

# Reuse an existing editor and reminder backend instead of adding another one.
editor_package=
have_any_editor || editor_package=nano
reminder_package=
if ! have_cmd crontab && ! have_cmd systemctl && [ "$family" != macos ] && [ "$family" != freebsd ]; then
    case "$family" in
        debian|suse) reminder_package=cron ;;
        arch|void|fedora) reminder_package=cronie ;;
        alpine) reminder_package=dcron ;;
    esac
fi

# Each list is application build/runtime input; the guard filters installed packages.
case "$family" in
    debian)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc g++ make libc6-dev pkg-config libncurses-dev libcurl4-openssl-dev libssl-dev libglib2.0-dev \
            $simplenet_packages sudo git poppler-utils pandoc calibre libreoffice-writer libreoffice-calc \
            djvulibre-bin $editor_package zip unzip tar xdg-utils file less fzf pulseaudio-utils libglib2.0-bin \
            util-linux udisks2 gvfs-backends e2fsprogs dosfstools exfatprogs ntfs-3g wl-clipboard xclip \
            gir1.2-webkit2-4.1 isync msmtp calcurse links curl ca-certificates rsync \
            $reminder_package $desktop_packages $astro_packages $translate_packages $simplevol_packages $simplebright_packages $simpleserve_packages
        ;;
    void)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc gcc-c++ make pkg-config ncurses-devel glib-devel libcurl-devel openssl-devel $simplenet_packages \
            sudo git poppler-utils pandoc calibre libreoffice-writer libreoffice-calc djvulibre $editor_package zip \
            unzip tar xdg-utils file less fzf pulseaudio-utils glib util-linux udisks2 gvfs e2fsprogs dosfstools \
            exfatprogs ntfs-3g wl-clipboard xclip python3 python3-gobject libwebkit2gtk41 isync msmtp calcurse \
            links curl ca-certificates rsync $reminder_package $desktop_packages $simplevol_packages \
            $simplebright_packages $simpleserve_packages
        ;;
    arch)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc make pkgconf ncurses curl openssl $simplenet_packages sudo git poppler pandoc-cli calibre \
            libreoffice-fresh djvulibre $editor_package zip unzip tar xdg-utils file less fzf libpulse glib2 \
            glib2-devel util-linux udisks2 gvfs e2fsprogs dosfstools exfatprogs ntfs-3g ntfsprogs wl-clipboard \
            xclip python python-gobject webkit2gtk-4.1 isync msmtp calcurse links ca-certificates rsync \
            $reminder_package $desktop_packages $simplevol_packages $simplebright_packages $simpleserve_packages
        ;;
    alpine)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc g++ make musl-dev bash pkgconf ncurses-dev curl-dev openssl-dev $simplenet_packages sudo git \
            poppler-utils pandoc calibre libreoffice-writer libreoffice-calc djvulibre $editor_package zip unzip \
            tar xdg-utils file less fzf pulseaudio-utils glib glib-dev util-linux udisks2 gvfs e2fsprogs dosfstools \
            exfatprogs ntfs-3g ntfs-3g-progs wl-clipboard xclip python3 py3-gobject3 webkit2gtk-4.1 isync msmtp \
            calcurse links curl ca-certificates rsync $reminder_package $desktop_packages $simplevol_packages \
            $simplebright_packages $simpleserve_packages
        ;;
    fedora)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc make pkgconf-pkg-config ncurses-devel libcurl-devel openssl-devel $simplenet_packages sudo git \
            poppler-utils pandoc calibre libreoffice-writer libreoffice-calc djvulibre $editor_package zip unzip \
            tar xdg-utils file less fzf pulseaudio-utils glib2-devel util-linux udisks2 gvfs e2fsprogs dosfstools \
            exfatprogs ntfs-3g ntfsprogs wl-clipboard xclip python3 python3-gobject webkit2gtk4.1 isync msmtp \
            calcurse links curl ca-certificates rsync $reminder_package $desktop_packages $simplevol_packages \
            $simplebright_packages $simpleserve_packages
        ;;
    suse)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            gcc make gawk pkg-config ncurses-devel libcurl-devel libopenssl-devel $simplenet_packages sudo git \
            poppler-tools pandoc calibre libreoffice-writer libreoffice-calc djvulibre $editor_package zip unzip \
            tar xdg-utils file less fzf pulseaudio-utils glib2-tools glib2-devel util-linux udisks2 gvfs-backends \
            e2fsprogs dosfstools exfatprogs ntfs-3g ntfsprogs wl-clipboard xclip python3 python3-gobject \
            typelib-1_0-Gtk-3_0 typelib-1_0-WebKit2-4_1 isync msmtp calcurse links curl ca-certificates rsync \
            $reminder_package $desktop_packages $simplevol_packages $simplebright_packages $simpleserve_packages
        ;;
    freebsd)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            bash gmake pkgconf ncurses glib curl openssl sudo git poppler-utils hs-pandoc calibre libreoffice \
            djvulibre $editor_package zip unzip gtar xdg-utils file less fzf pulseaudio bsdisks gvfs e2fsprogs \
            exfat-utils fusefs-exfat fusefs-ntfs wl-clipboard xclip xsel-conrad python3 devel/py-pygobject \
            webkit2-gtk_41 isync msmtp calcurse links ca_root_nss rsync $desktop_packages $simpleserve_packages
        ;;
    macos)
        # shellcheck disable=SC2086
        "$ROOT/scripts/install-missing-packages.sh" "$family" \
            pkgconf ncurses curl make openssl@3 glib git poppler pandoc python djvulibre $editor_package zip unzip \
            libmagic less fzf isync msmtp calcurse links rsync $desktop_packages
        if ! have_calibre; then "$ROOT/scripts/install-missing-packages.sh" macos calibre; fi
        if ! have_libreoffice; then "$ROOT/scripts/install-missing-packages.sh" macos libreoffice; fi
        ;;
    *) echo "Unknown platform family: $family" >&2; exit 1 ;;
esac

configure_homebrew_pkgconfig
if ! dependencies_already_present; then
    printf '\nPackage installation completed, but one or more expected dependencies are still unavailable.\n' >&2
    printf 'Dependency details follow; fix the reported package or PATH issue, then rerun ./install.sh.\n\n' >&2
    "$ROOT/scripts/checkdeps.sh" || true
    exit 1
fi

printf 'Package dependency installation verified.\n'
