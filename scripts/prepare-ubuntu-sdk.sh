#!/bin/sh
# Reuse installed Ubuntu 24.04 media runtimes without installing their SDKs
# system-wide. SDL2's package dependencies include the host graphics stack.
set -eu

release=${SCRIPTORIUM_OS_RELEASE_FILE:-/etc/os-release}
if ! awk -F= '
    $1 == "ID" { gsub(/"/, "", $2); id = $2 }
    $1 == "VERSION_ID" { gsub(/"/, "", $2); version = $2 }
    END { exit !(id == "ubuntu" && version == "24.04") }
' "$release"; then
    exit 1
fi

sdk=$1
arch=$(dpkg --print-architecture)
mkdir -p "$sdk/downloads"

while read -r module development runtime; do
    pkg-config --exists "$module" && continue
    version=$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$runtime:$arch" 2>/dev/null) || exit 1
    case "$version" in 'installed '*) version=${version#installed } ;; *) exit 1 ;; esac

    # APT escapes the epoch separator in archive filenames.
    filename_version=$(printf '%s\n' "$version" | sed 's/:/%3a/g')
    archive=/var/cache/apt/archives/${development}_${filename_version}_${arch}.deb
    if [ ! -r "$archive" ]; then
        [ "${SCRIPTORIUM_OFFLINE:-0}" != 1 ] || exit 1
        (cd "$sdk/downloads" && apt-get download "$development:$arch=$version" >&2)
        archive=$sdk/downloads/${development}_${filename_version}_${arch}.deb
    fi
    [ "$(dpkg-deb -f "$archive" Package)" = "$development" ] &&
        [ "$(dpkg-deb -f "$archive" Version)" = "$version" ] &&
        [ "$(dpkg-deb -f "$archive" Architecture)" = "$arch" ] || exit 1
    dpkg-deb -x "$archive" "$sdk"
done <<'PACKAGES'
evince-view-3.0 libevince-dev libevview3-3t64
libavformat libavformat-dev libavformat60
libavcodec libavcodec-dev libavcodec60
libavutil libavutil-dev libavutil58
libavfilter libavfilter-dev libavfilter9
libswscale libswscale-dev libswscale7
libswresample libswresample-dev libswresample4
sdl2 libsdl2-dev libsdl2-2.0-0
libass libass-dev libass9
fluidsynth libfluidsynth-dev libfluidsynth3
libsidplayfp libsidplayfp-dev libsidplayfp6
json-glib-1.0 libjson-glib-dev libjson-glib-1.0-0
PACKAGES

# Relocate pkg-config metadata and point development symlinks at the
# existing shared objects. Nothing from the SDK is needed at runtime.
for libdir in "$sdk"/usr/lib/*; do
    [ -d "$libdir/pkgconfig" ] || continue
    for metadata in "$libdir/pkgconfig/"*.pc; do
        SDK_ROOT=$sdk awk '
            # The suite links dynamically. These entries describe SDKs for
            # static linking (e.g. JACK and PipeWire), which it never links.
            /^(Requires|Libs)\.private:/ { next }
            /^(prefix|libdir|includedir|exec_prefix)=\/usr(\/|$)/ {
                sub(/=/, "=" ENVIRON["SDK_ROOT"])
            }
            { print }
        ' "$metadata" > "$metadata.tmp"
        mv "$metadata.tmp" "$metadata"
    done
    for linker_name in "$libdir/"*.so; do
        [ -L "$linker_name" ] || continue
        soname=$(readlink "$linker_name")
        case "$soname" in */*|*.so) exit 1 ;; esac
        installed_library=${libdir#"$sdk"}/$soname
        [ -f "$installed_library" ] || exit 1
        ln -sfn "$installed_library" "$linker_name"
    done
    PKG_CONFIG_PATH=$libdir/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}
done
printf '%s\n' "${PKG_CONFIG_PATH:-}"
