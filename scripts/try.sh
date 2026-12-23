#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

usage() {
  echo "usage: bash scripts/try.sh <exercise|control|home> [skarn vet options]" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
folder="$1"
shift
case "$folder" in
  exercise | control | home) ;;
  *) usage ;;
esac

skarn_bin="$(command -v skarn)" || {
  echo "try.sh: skarn is not on PATH" >&2
  exit 127
}
skarn_bin="$(cd "$(dirname "$skarn_bin")" && pwd -P)/${skarn_bin##*/}"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
temp_parent="$(cd "${TMPDIR:-/tmp}" && pwd -P)"
case "$temp_parent/" in
  "$root"/*)
    echo "try.sh: the temporary directory is inside this repository" >&2
    exit 2
    ;;
esac

copy=""
cleanup() {
  if [ -n "$copy" ]; then
    rm -rf -- "$copy"
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

copy="$(mktemp -d "$temp_parent/agent-config-lab.XXXXXX")"
mkdir "$copy/$folder" "$copy/$folder/.git"
cp -R "$root/$folder/." "$copy/$folder/"
find "$copy/$folder" -depth -name 'dot-*' -exec sh -c '
  for stored do
    name="${stored##*/}"
    mv -- "$stored" "${stored%/*}/.${name#dot-}"
  done
' sh {} +

if [ "$folder" = home ]; then
  mkdir "$copy/empty" "$copy/empty/.git"
  cd "$copy/empty"
  env -i PATH="$PATH" TMPDIR="$temp_parent" HOME="$copy/home" "$skarn_bin" vet "$@"
else
  cd "$copy/$folder"
  "$skarn_bin" vet --project-only "$@"
fi
