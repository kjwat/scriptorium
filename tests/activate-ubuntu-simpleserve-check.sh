#!/bin/sh
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export TEST_FIXTURE=$tmp TEST_RUNNING_PID=$$
mkdir "$tmp/bin" "$tmp/test home"

cat >"$tmp/mounts.conf" <<'EOF'
[mounts]
version=1

[mount]
uid=1000
server=watnet
share=T7
export_path=/media/old T7
last_route=lan
last_address=192.0.2.10

[mount]
uid=1000
server=watnet
share=Nonmatching
export_path=/media/another
last_route=lan
last_address=192.0.2.11

[mount]
uid=1000
server=watnet
share=Unresolved
EOF

cat >"$tmp/bin/systemctl" <<'EOF'
#!/bin/sh
case "$1" in
    show)
        if [ -f "$TEST_FIXTURE/restarted" ]; then
            printf '%s\n' "$TEST_RUNNING_PID"
        else
            printf '0\n'
        fi
        ;;
    --no-block)
        [ "$2 $3" = 'restart simpleserved.service' ] || exit 9
        touch "$TEST_FIXTURE/restarted"
        ;;
    *) exit 9 ;;
esac
EOF

cat >"$tmp/bin/getent" <<'EOF'
#!/bin/sh
[ "$*" = 'passwd 1000' ] || exit 9
printf 'tester:x:1000:1000::%s/test home:/bin/sh\n' "$TEST_FIXTURE"
EOF

cat >"$tmp/bin/findmnt" <<'EOF'
#!/bin/sh
while [ "$#" -gt 0 ]; do
    case "$1" in
        --source) source=$2; shift ;;
        --mountpoint) target=$2; shift ;;
        --output) field=$2; shift ;;
        --options) [ "$2" = x-gvfs-hide,x-gvfs-notrash ] || exit 9; shift ;;
    esac
    shift
done
[ "$source" = '192.0.2.10:/media/old T7' ] &&
    [ "$target" = "$TEST_FIXTURE/test home/SimpleServe/watnet/T7" ] || exit 1
case "$field" in
    OPTIONS)
        if [ -f "$TEST_FIXTURE/changed" ]; then
            printf 'rw,hard,x-other=test,x-gvfs-hide,x-gvfs-notrash\n'
        else
            printf 'rw,hard,x-other=test\n'
        fi ;;
    TARGET) [ -f "$TEST_FIXTURE/changed" ] ;;
    *) exit 9 ;;
esac
EOF

cat >"$tmp/bin/mount.nfs" <<'EOF'
#!/bin/sh
set -eu
[ "$#" -eq 5 ]
[ "$1" = '192.0.2.10:/media/old T7' ]
[ "$2" = "$TEST_FIXTURE/test home/SimpleServe/watnet/T7" ]
[ "$3 $4" = '-f -o' ]
[ "$5" = 'remount,rw,hard,x-other=test,x-gvfs-hide,x-gvfs-notrash' ]
[ ! -e "$TEST_FIXTURE/changed" ]
touch "$TEST_FIXTURE/changed"
EOF

chmod +x "$tmp/bin/"*
daemon=$(readlink "/proc/$$/exe")
for attempt in 1 2; do
    PATH="$tmp/bin:$PATH" sh "$repo/scripts/activate-ubuntu-simpleserve.sh" \
        "$daemon" "$tmp/mounts.conf"
    [ -f "$tmp/restarted" ] && [ -f "$tmp/changed" ]
done
echo 'OK Ubuntu activates the installed daemon and refreshes only matching legacy mount hints'
