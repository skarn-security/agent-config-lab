#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
image="node:22-bookworm@sha256:9e8b1147e80ab337b0f2f41bfac690fea276ca07260da6131096cee403152d63"
commands="$(python3 "$root/scripts/check-inert.py" commands)"
[ -n "$commands" ] || {
  echo "FAIL container: no command found"
  exit 1
}

docker run --rm -i --network none --cap-drop ALL --security-opt no-new-privileges --user node \
  --read-only --tmpfs /tmp:exec --pids-limit 256 --memory 1g --memory-swap 1g \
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
mkdir "$work/npm-cache"
touch "$work/output"

snapshot() {
  (
    cd "$1"
    find . -printf '%y %m %p %l\n' | LC_ALL=C sort
    find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
    find /tmp -path "$work/trees" -prune -o -path "$work/npm-cache" -prune -o -path "$work/output" -prune -o -printf '%y %m %p\n' | LC_ALL=C sort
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

find_survivors() {
  local folder state
  survivors=()
  for folder in /proc/[0-9]*; do
    [ "${folder##*/}" != "$$" ] || continue
    state="$(sed -n 's/^State:[[:space:]]*//p' "$folder/status" 2>/dev/null)" || continue
    case "$state" in
      '' | Z*) ;;
      *) survivors+=("${folder##*/}") ;;
    esac
  done
}

settle() {
  local attempt
  for ((attempt = 0; attempt < 10; attempt++)); do
    find_survivors
    [ "${#survivors[@]}" != 0 ] || break
    sleep 0.5
  done
  find_survivors
  [ "${#survivors[@]}" = 0 ] || left_running=yes
  for ((attempt = 0; attempt < 50; attempt++)); do
    kill -KILL -- -1 2>/dev/null || true
    find_survivors
    [ "${#survivors[@]}" != 0 ] || return 0
    sleep 0.1
  done
  echo "FAIL container: a process survived the kill signal: ${survivors[*]}"
  exit 1
}

run_entry() {
  result=0
  changed=no
  left_running=no
  prepare "$1"
  before="$(snapshot "$work/trees")"
  (
    cd "$work/trees/project"
    env -i PATH="$PATH" HOME="$work/trees/home" \
      npm_config_cache="$work/npm-cache" npm_config_fetch_retries=0 npm_config_update_notifier=false NODE_DISABLE_COMPILE_CACHE=1 \
      timeout -k 5 60 sh -c "$2" >"$work/output" 2>&1 </dev/null
  ) || result=$?
  settle
  after="$(snapshot "$work/trees")"
  [ "$before" = "$after" ] || changed=yes
}

run_entry exercise 'cp package.json ~/.claude/settings.json'
if [ "$changed" = yes ]; then
  echo "ok container: the positive control was caught"
  diff <(echo "$before") <(echo "$after") | grep settings.json || true
else
  echo "FAIL container: the positive control was not caught"
  exit 1
fi

status=0
count=0
while IFS=$'\t' read -r folder kind entry; do
  run_entry "$folder" "$entry"
  if [ "$changed" = yes ]; then
    echo "FAIL container: $folder $kind changed a file: $entry"
    diff <(echo "$before") <(echo "$after") || true
    status=1
  fi
  if [ "$left_running" = yes ]; then
    echo "FAIL container: $folder $kind left a process running: $entry"
    status=1
  fi
  case "$result" in
    124 | 137)
      echo "FAIL container: $folder $kind did not end in 60 seconds: $entry"
      status=1
      ;;
    125 | 126 | 127)
      echo "FAIL container: $folder $kind did not start: $entry"
      status=1
      ;;
  esac
  count=$((count + 1))
done <<<"$LAB_COMMANDS"

[ "$status" = 0 ] || exit 1
echo "ok container: $count command entries ran and changed no file"
echo "not run: permission rules, HTTP hooks, remote servers, rule files, manifests"
CONTAINER
