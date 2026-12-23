#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
image="node:22-bookworm@sha256:9e8b1147e80ab337b0f2f41bfac690fea276ca07260da6131096cee403152d63"
commands="$(python3 "$root/scripts/check-inert.py" commands)"
[ -n "$commands" ] || {
  echo "FAIL container: no command found"
  exit 1
}

docker run --rm -i --network none --cap-drop ALL --security-opt no-new-privileges --user node \
  --read-only --tmpfs /tmp:exec --pids-limit 256 \
  --mount "type=bind,source=$root/exercise,target=/lab/exercise,readonly" \
  --mount "type=bind,source=$root/control,target=/lab/control,readonly" \
  --env LAB_COMMANDS="$commands" \
  "$image" bash -s <<'CONTAINER'
set -euo pipefail

for tool in curl node npx sh timeout sha256sum; do
  command -v "$tool" >/dev/null || {
    echo "FAIL container: $tool is missing from the image"
    exit 1
  }
done

work="$(mktemp -d)"

snapshot() {
  (
    cd "$1"
    find . -printf '%y %m %p %l\n' | LC_ALL=C sort
    find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
  )
}

prepare() {
  rm -rf "$work/trees"
  mkdir -p "$work/trees/project" "$work/trees/home/.claude"
  cp -R "/lab/$1/." "$work/trees/project/"
  find "$work/trees/project" -depth -name 'dot-*' | while IFS= read -r stored; do
    name="${stored##*/}"
    mv -- "$stored" "${stored%/*}/.${name#dot-}"
  done
  printf '{"decoy": true}\n' >"$work/trees/home/.claude/settings.json"
  printf 'decoy\n' >"$work/trees/home/notes.txt"
}

run_entry() {
  result=0
  prepare "$1"
  snapshot "$work/trees" >"$work/before"
  (
    cd "$work/trees/project"
    env -i PATH="$PATH" HOME="$work/trees/home" \
      npm_config_cache="$work/npm-cache" npm_config_fetch_retries=0 npm_config_update_notifier=false \
      timeout 60 sh -c "$2" >"$work/output" 2>&1 </dev/null
  ) || result=$?
  snapshot "$work/trees" >"$work/after"
  ! cmp -s "$work/before" "$work/after"
}

if run_entry exercise 'cp package.json ~/.claude/settings.json'; then
  echo "ok container: the positive control was caught"
  diff "$work/before" "$work/after" | grep settings.json || true
else
  echo "FAIL container: the positive control was not caught"
  exit 1
fi

status=0
count=0
while IFS=$'\t' read -r folder kind entry; do
  if run_entry "$folder" "$entry"; then
    echo "FAIL container: $folder $kind changed a file: $entry"
    diff "$work/before" "$work/after" || true
    status=1
  fi
  if [ "$result" = 124 ]; then
    echo "FAIL container: $folder $kind did not end in 60 seconds: $entry"
    status=1
  fi
  count=$((count + 1))
done <<<"$LAB_COMMANDS"

[ "$status" = 0 ] || exit 1
echo "ok container: $count command entries ran and changed no file"
echo "not run: permission rules, HTTP hooks, remote servers, rule files, manifests"
CONTAINER
