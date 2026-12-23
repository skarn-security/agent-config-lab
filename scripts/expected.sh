#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
write=0
any_version=0
for option in "$@"; do
  case "$option" in
    --write) write=1 ;;
    --any-version) any_version=1 ;;
    *)
      echo "usage: bash scripts/expected.sh [--write] [--any-version]" >&2
      exit 2
      ;;
  esac
done

wanted="$(cat "$root/SKARN_VERSION")"
installed="$(skarn --version | awk '{print $2}')"
if [ "$installed" != "$wanted" ]; then
  if [ "$write" = 1 ] || [ "$any_version" = 0 ]; then
    echo "FAIL version: SKARN_VERSION is $wanted and the installed binary is $installed"
    exit 1
  fi
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/agent-config-lab-answers.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home"

failed=0
for folder in exercise home; do
  env -i PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" HOME="$work/home" \
    bash "$root/scripts/try.sh" "$folder" --format json --fail-on-scan-error \
    >"$work/$folder.raw" 2>"$work/$folder.err" || {
    echo "FAIL answers: the scan of $folder did not finish"
    cat "$work/$folder.err"
    exit 1
  }
  jq --arg folder "$folder" '
    [ .findings[]
      | .configPath |= gsub("\\\\"; "/")
      | if $folder == "home"
        then select(.configPath | test("/agent-config-lab\\.[A-Za-z0-9]+/home/"))
          | .configPath |= sub("^.*/agent-config-lab\\.[A-Za-z0-9]+/home/"; "")
        else .configPath |= ltrimstr("./")
        end
      | {configPath, locator, ruleId, severity}
    ] | sort_by(.configPath, .locator, .ruleId, .severity)
  ' "$work/$folder.raw" >"$work/$folder.json"
  if [ "$write" = 0 ] && ! diff -u "$root/answers/$folder.json" "$work/$folder.json"; then
    echo "FAIL answers: the scan of $folder differs from answers/$folder.json"
    failed=1
  fi
done

[ "$failed" = 0 ] || exit 1
if [ "$write" = 1 ]; then
  cp "$work/exercise.json" "$work/home.json" "$root/answers/"
fi
echo "ok answers: skarn $installed"
