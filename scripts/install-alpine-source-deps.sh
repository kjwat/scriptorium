#!/bin/sh
# abuild -r adds/removes host build dependencies and is unsuitable for an app installer.
set -eu
printf '%s\n' \
    'Automatic Alpine source dependency installation is disabled.' \
    'abuild -r can install, upgrade and remove host packages outside the transaction guard.' \
    'Build the pinned recipes in an isolated Alpine builder and provision the resulting' \
    'dependencies separately; then rerun Scriptorium. No host build was started.' >&2
exit 1
