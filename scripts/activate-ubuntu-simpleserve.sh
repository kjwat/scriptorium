#!/bin/sh
# Reconcile the running Ubuntu service and the desktop hints for remembered mounts.
set -eu

daemon=$1
desktop_options=x-gvfs-hide,x-gvfs-notrash

running_installed_daemon() {
    pid=$(timeout 2 systemctl show simpleserved.service --property=MainPID --value) ||
        return 1
    case $pid in ''|0|*[!0-9]*) return 1 ;; esac
    [ "/proc/$pid/exe" -ef "$daemon" ]
}

if ! running_installed_daemon; then
    timeout 4 systemctl --no-block restart simpleserved.service
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        running_installed_daemon && break
        sleep 0.5
    done
fi
if ! running_installed_daemon; then
    echo "SimpleServe was installed, but systemd has not activated the new daemon." >&2
    exit 1
fi

state=$2
[ -f "$state" ] || exit 0

# A remembered mount belongs to SimpleServe only when its target and its last
# recorded NFS source both match. Older state without source metadata is left
# to the daemon's normal reconnect path.
mounts=$(LC_ALL=C awk '
    function emit() {
        if (uid ~ /^[0-9]+$/ &&
            peer ~ /^[[:alnum:]_-][[:alnum:]_.-]*$/ &&
            share ~ /^[[:alnum:]_-][[:alnum:]_.-]*$/ &&
            address ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ &&
            path ~ /^\// && path !~ /[[:cntrl:]]/)
            printf "%s\t%s\t%s\t%s:%s\n", uid, peer, share, address, path
    }
    /^\[/ {
        if (record) emit()
        record = ($0 == "[mount]")
        uid = peer = share = address = path = ""
        next
    }
    record && /^uid=/          { uid = substr($0, 5) }
    record && /^server=/       { peer = substr($0, 8) }
    record && /^share=/        { share = substr($0, 7) }
    record && /^last_address=/ { address = substr($0, 14) }
    record && /^export_path=/  { path = substr($0, 13) }
    END { if (record) emit() }
' "$state")
tab=$(printf '\t')
while IFS="$tab" read -r uid peer share source; do
    [ -n "$uid" ] || continue
    account=$(timeout 2 getent passwd "$uid") || continue
    home=$(printf '%s\n' "$account" | cut -d: -f6)
    case $home in /*) ;; *) continue ;; esac
    # SimpleServe uses a canonical home path for the mount target. Only
    # resolve the home directory; resolving an offline NFS target can hang.
    home=$(timeout 2 realpath -e -- "$home") || continue
    target=${home%/}/SimpleServe/$peer/$share
    options=$(findmnt --mtab --nocanonicalize --noheadings --raw \
        --source "$source" --mountpoint "$target" --types nfs \
        --output OPTIONS) || continue
    case $options in ''|*'
'*) continue ;; esac
    case ",$options," in
        *,x-gvfs-hide,*)
            case ",$options," in *,x-gvfs-notrash,*) continue ;; esac
            ;;
    esac

    # A fake remount updates the userspace table without changing the kernel
    # mount. Use the NFS helper so its filesystem attributes are retained.
    # The helper can still stat the mountpoint, so bound that work.
    if timeout -k 1 4 mount.nfs "$source" "$target" -f \
        -o "remount,$options,$desktop_options" &&
       findmnt --mtab --nocanonicalize --noheadings \
        --source "$source" --mountpoint "$target" --types nfs \
        --options "$desktop_options" --output TARGET >/dev/null; then
        continue
    fi
    # An offline share may have been removed by the daemon during setup.
    if findmnt --kernel --nocanonicalize --noheadings \
        --source "$source" --mountpoint "$target" --types nfs \
        --output TARGET >/dev/null; then
        echo "SimpleServe could not update the GNOME hints for $target; it will apply them when the share reconnects." >&2
    fi
done <<EOF
$mounts
EOF
