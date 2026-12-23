#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
skarn_bin="$(command -v skarn)" || {
  echo "FAIL setup: skarn is not on PATH"
  exit 1
}
skarn_bin="$(cd "$(dirname "$skarn_bin")" && pwd -P)/${skarn_bin##*/}"
PATH="${skarn_bin%/*}:$PATH"
cd "$root"

expected_options=()
selected=()
for option in "$@"; do
  case "$option" in
    --any-version) expected_options+=("$option") ;;
    location | content | loader-probe | file-list | answers | trap-list | control | answer-key | readme-count)
      selected+=("$option")
      ;;
    *)
      echo "usage: bash scripts/check.sh [--any-version] [check ...]" >&2
      exit 2
      ;;
  esac
done
if [ "${#selected[@]}" = 0 ]; then
  selected=(location content loader-probe file-list answers trap-list control answer-key readme-count)
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/agent-config-lab-check.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home"

fail() {
  echo "FAIL $1: $2"
  return 1
}

skarn_clean() {
  env -i PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" HOME="$work/home" "$@"
}

own_repository() {
  [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$root" ]
}

check_location() {
  python3 scripts/check-inert.py location
}

check_content() {
  python3 scripts/check-inert.py content
}

check_loader_probe() {
  local folder count=0
  find . -name .git -prune -o -type d -print >"$work/folders"
  while IFS= read -r folder; do
    (cd "$folder" && skarn_clean "$skarn_bin" vet --project-only --format json --fail-on-scan-error) \
      >"$work/probe.json" 2>"$work/probe.err" || {
      cat "$work/probe.err"
      fail loader-probe "the scan of $folder did not finish"
      return 1
    }
    jq -e '.configFilesRead == 0 and (.unreadable | length) == 0' "$work/probe.json" >/dev/null || {
      fail loader-probe "a configuration file is loaded from $folder"
      return 1
    }
    count=$((count + 1))
  done <"$work/folders"
  [ "$count" -gt 1 ] || {
    fail loader-probe "no directory was probed"
    return 1
  }
  echo "ok loader-probe: $count directories, 0 configuration files loaded"
}

check_file_list() {
  find exercise control home ! -type d ! -name .DS_Store | LC_ALL=C sort >"$work/files"
  diff -u answers/files.txt "$work/files" || {
    fail file-list "answers/files.txt differs from the files in the three folders"
    return 1
  }
  if own_repository; then
    git ls-files exercise control home | LC_ALL=C sort >"$work/tracked"
    diff -u answers/files.txt "$work/tracked" || {
      fail file-list "answers/files.txt differs from the files git tracks"
      return 1
    }
  fi
  jq -r '.[] | .folder + "/" + .file' answers/traps.json |
    sed -E 's#/\.#/dot-#g' | LC_ALL=C sort -u >"$work/trap-files"
  LC_ALL=C comm -13 "$work/files" "$work/trap-files" >"$work/missing"
  [ ! -s "$work/missing" ] || {
    cat "$work/missing"
    fail file-list "a file in answers/traps.json is not in the repository"
    return 1
  }
  echo "ok file-list: $(wc -l <"$work/files" | tr -d ' ') files"
}

check_answers() {
  bash scripts/expected.sh ${expected_options[@]+"${expected_options[@]}"}
}

check_trap_list() {
  jq -r '.[] | [.folder, .file, .ruleId, .severity] | @tsv' answers/traps.json | LC_ALL=C sort >"$work/traps"
  for folder in exercise home; do
    jq -r --arg folder "$folder" '.[] | [$folder, .configPath, .ruleId, .severity] | @tsv' "answers/$folder.json"
  done | LC_ALL=C sort >"$work/answers"
  [ -s "$work/traps" ] || {
    fail trap-list "answers/traps.json is empty"
    return 1
  }
  diff -u "$work/traps" "$work/answers" || {
    fail trap-list "the answers differ from answers/traps.json"
    return 1
  }
  echo "ok trap-list: $(wc -l <"$work/traps" | tr -d ' ') findings"
}

check_control() {
  for folder in exercise control; do
    skarn_clean bash scripts/try.sh "$folder" --format json --fail-on-scan-error \
      >"$work/$folder.json" 2>"$work/$folder.err" || {
      cat "$work/$folder.err"
      fail control "the scan of $folder did not finish"
      return 1
    }
  done
  local wanted read_exercise read_control findings
  wanted="$(jq '[.[] | select(.folder == "exercise") | .file] | unique | length' answers/traps.json)"
  read_exercise="$(jq .configFilesRead "$work/exercise.json")"
  read_control="$(jq .configFilesRead "$work/control.json")"
  findings="$(jq '.findings | length' "$work/control.json")"
  if [ "$wanted" = 0 ] || [ "$read_exercise" != "$wanted" ] || [ "$read_control" != "$wanted" ]; then
    fail control "configuration files read: exercise $read_exercise, control $read_control, trap list $wanted"
    return 1
  fi
  [ "$findings" = 0 ] || {
    jq -c '.findings[] | [.configPath, .locator, .ruleId]' "$work/control.json"
    fail control "$findings findings in control/"
    return 1
  }
  echo "ok control: $read_control configuration files, 0 findings"
}

check_answer_key() {
  awk -F '\140' '/^[|] \140/ {print $2, $(NF - 1)}' answers/ANSWERS.md | LC_ALL=C sort >"$work/documented"
  jq -r '.[] | .configPath + " " + .ruleId' answers/exercise.json answers/home.json | LC_ALL=C sort >"$work/reported"
  [ -s "$work/reported" ] || {
    fail answer-key "the answer files are empty"
    return 1
  }
  diff -u "$work/reported" "$work/documented" || {
    fail answer-key "answers/ANSWERS.md names other findings than the answer files"
    return 1
  }
  echo "ok answer-key: $(wc -l <"$work/reported" | tr -d ' ') rows"
}

check_readme_count() {
  local wanted stated
  wanted="$(jq '[.[] | select(.folder == "exercise")] | length' answers/traps.json)"
  stated="$(sed -nE 's/.* hold ([0-9]+) planted traps.*/\1/p' README.md)"
  [ "$stated" = "$wanted" ] || {
    fail readme-count "README.md states '$stated' and answers/traps.json holds $wanted"
    return 1
  }
  echo "ok readme-count: $wanted"
}

status=0
for name in "${selected[@]}"; do
  set +e
  (
    set -e
    case "$name" in
      location) check_location ;;
      content) check_content ;;
      loader-probe) check_loader_probe ;;
      file-list) check_file_list ;;
      answers) check_answers ;;
      trap-list) check_trap_list ;;
      control) check_control ;;
      answer-key) check_answer_key ;;
      readme-count) check_readme_count ;;
    esac
  )
  result=$?
  set -e
  if [ "$result" != 0 ]; then
    echo "FAIL $name"
    status=1
  fi
done
exit "$status"
