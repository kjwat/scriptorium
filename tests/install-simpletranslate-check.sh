#!/bin/sh
# Run the actual filtered build with a disposable, clean checkout and private prefix.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
source=${SIMPLESUITE_SOURCE_DIR:-$root/../simplesuite}
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
export HOME="$stage/home" SIMPLESUITE_DIR="$stage/suite"
export SIMPLESUITE_SYSTEM_BIN_DIR="$stage/local/bin"
export SIMPLESUITE_SYSTEM_DATA_DIR="$stage/local/share/simplesuite"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME/.local/bin" "$SIMPLESUITE_DIR/assets" "$SIMPLESUITE_SYSTEM_BIN_DIR" "$SIMPLESUITE_SYSTEM_DATA_DIR"
cp "$source"/build-environment.sh "$source"/Makefile "$source"/program-manifest.sh "$source"/install-simpletranslate.sh "$source"/uninstall.sh "$SIMPLESUITE_DIR/"
cp -R "$source/simpletranslate" "$SIMPLESUITE_DIR/"
cp "$source/assets/simpletranslate.svg" "$source/assets/org.simplesuite.Simpletranslate.desktop" "$SIMPLESUITE_DIR/assets/"
printf 'build/\n' >"$SIMPLESUITE_DIR/.gitignore"
git -C "$SIMPLESUITE_DIR" init -q
git -C "$SIMPLESUITE_DIR" add .
git -C "$SIMPLESUITE_DIR" -c user.name=Test -c user.email=test@example.invalid commit -qm fixture
printf 'stale\n' >"$HOME/.local/bin/simpletranslate"
ln -s simpletranslate "$HOME/.local/bin/translate"
export SCRIPTORIUM_OFFLINE=1 SIMPLESUITE_INSTALL_PACKAGES=0 SIMPLESUITE_NETWORK_ROLE=none
export SIMPLESUITE_PROGRAM_FILTER=simpletranslate
"$root/scripts/install-simplesuite.sh"
cmp "$SIMPLESUITE_DIR/build/simpletranslate" "$SIMPLESUITE_SYSTEM_BIN_DIR/simpletranslate"
"$SIMPLESUITE_SYSTEM_BIN_DIR/simpletranslate" --check
test ! -e "$HOME/.local/bin/simpletranslate"
test ! -L "$HOME/.local/bin/translate"
test ! -e "$SIMPLESUITE_SYSTEM_BIN_DIR/translate"
test ! -e "$SIMPLESUITE_SYSTEM_BIN_DIR/simplewords"
grep -qx 'translate simpletranslate' "$SIMPLESUITE_SYSTEM_DATA_DIR/command-abbreviations"
cmp "$source/assets/org.simplesuite.Simpletranslate.desktop" "$stage/local/share/applications/org.simplesuite.Simpletranslate.desktop"
cmp "$source/assets/simpletranslate.svg" "$SIMPLESUITE_SYSTEM_DATA_DIR/simpletranslate/simpletranslate.svg"
for file in README.md ubuntu-packages.txt; do
    cmp "$source/simpletranslate/$file" "$SIMPLESUITE_SYSTEM_DATA_DIR/simpletranslate/$file"
done
printf '%s\n' 'OK filtered SimpleTranslate install, launcher, assets, abbreviation and user-local cleanup'
