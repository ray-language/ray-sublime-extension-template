#!/bin/sh
# Zips an extension the way the index and Install from File take it
# (docs/extensions/packaging.md): extension.json at the top of the zip, and
# everything the folder ships beside it but its sources.
#
#     sh tools/pack_extension.sh <extension folder> <out dir>
#
# An extension with binaries (bin/<os>-<arch>/) gets one zip per platform,
# <id>-<version>-<os>-<arch>.zip, holding only that platform's binaries; one
# with none gets a single <id>-<version>.zip, the index's "any". What is left
# out: server/ (the sources and their .ray-deps), every other platform's
# bin/, an .install.json the editor wrote, .DS_Store, and — for an extension
# that is a repository of its own (templates/extension) — what is the
# repository's rather than the extension's: everything whose name starts
# with a dot (.git, .github, .gitignore), this script under tools/, the
# editor's docs the template carries (docs/ray-sublime/), and the out dir
# when it is inside the folder.
#
# The binaries come out executable whatever modes they arrived with: CI
# artifacts lose them on the way.
set -eu

ext="${1:?usage: pack_extension.sh <extension folder> <out dir>}"
out="${2:?usage: pack_extension.sh <extension folder> <out dir>}"
test -f "$ext/extension.json" || { echo "pack_extension: no extension.json in $ext"; exit 1; }

field() { sed -n "s/^    \"$1\": \"\(.*\)\",*$/\1/p" "$ext/extension.json" | head -1; }
id="$(field id)"
version="$(field version)"
test -n "$id" && test -n "$version" || { echo "pack_extension: no id or version in $ext/extension.json"; exit 1; }

mkdir -p "$out"
out="$(cd "$out" && pwd)"
ext_abs="$(cd "$ext" && pwd)"
# The out dir as a path inside the folder ("./dist"), or one that matches
# nothing when it is elsewhere.
case "$out/" in
    "$ext_abs"/*) inside="./${out#"$ext_abs"/}" ;;
    *) inside="./ /none" ;;
esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# What every zip of it holds: the folder but its sources and binaries.
mkdir -p "$work/common"
(cd "$ext" && find . -type f \
    ! -path './server/*' ! -path './bin/*' \
    ! -path './.*' ! -path './tools/pack_extension.sh' ! -path './docs/ray-sublime/*' \
    ! -path "$inside/*" \
    ! -name .install.json ! -name .DS_Store -print) |
while IFS= read -r f; do
    mkdir -p "$work/common/$(dirname "$f")"
    cp -p "$ext/$f" "$work/common/$f"
done

zip_dir() {
    # Sorted entries, no extra attributes: the same folder zips the same way.
    (cd "$1" && find . -type f | sed 's#^\./##' | LC_ALL=C sort | zip -q -X -@ "$2")
    echo "pack_extension: $2"
}

keys=""
if [ -d "$ext/bin" ]; then
    keys="$(cd "$ext/bin" && find . -mindepth 1 -maxdepth 1 -type d | sed 's#^\./##' | LC_ALL=C sort)"
fi

if [ -z "$keys" ]; then
    rm -f "$out/$id-$version.zip"
    zip_dir "$work/common" "$out/$id-$version.zip"
    exit 0
fi

for key in $keys; do
    dir="$work/$key"
    cp -R "$work/common" "$dir"
    mkdir -p "$dir/bin"
    cp -R "$ext/bin/$key" "$dir/bin/$key"
    find "$dir/bin/$key" -type f -exec chmod 755 {} +
    rm -f "$out/$id-$version-$key.zip"
    zip_dir "$dir" "$out/$id-$version-$key.zip"
done
