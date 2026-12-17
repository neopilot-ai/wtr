#!/usr/bin/env bash
set -euo pipefail

# CI test selector/matrix/runner.
# Single source of truth for which BATS suites run and how they are grouped.
#
# Usage:
#   scripts/ci-tests.sh list
#   scripts/ci-tests.sh matrix
#   scripts/ci-tests.sh run --jobs N -- <file.bats>...
#   scripts/ci-tests.sh run-group <group-name>
#   scripts/ci-tests.sh measure

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
COSTS_FILE="$ROOT_DIR/scripts/ci-test-costs.tsv"
BATS_JOBS_DEFAULT=8

usage() {
  cat <<'EOF'
Usage:
  scripts/ci-tests.sh list
  scripts/ci-tests.sh matrix
  scripts/ci-tests.sh run [--jobs N] -- <tests/file.bats>...
  scripts/ci-tests.sh run-group <group-name>
  scripts/ci-tests.sh measure

Commands:
  list       List BATS suite files selected for CI (stable order).
  matrix     Emit GitHub Actions matrix JSON for the configured groups.
  run        Run selected BATS suite files sequentially (per-file --jobs N).
  run-group  Run a named CI group (same selector used by matrix).
  measure    Measure per-file runtime (seconds) and print TSV cost data.
EOF
}

# Group plan (single source of truth for matrix + execution).
# Format: name|os|files|overlap_files
# - files: space-separated tests run sequentially
# - overlap_files: optional two space-separated tests run concurrently (jobs split)
CI_GROUPS=(
  "linux-1|ubuntu-latest|tests/adapters.bats tests/copy_safety.bats tests/cmd_clean.bats tests/cmd_copy.bats tests/cmd_list.bats tests/debug_trap.bats tests/resolve_base_dir.bats tests/provider.bats tests/parse_args.bats tests/platform.bats|"
  "linux-2|ubuntu-latest|tests/sparse.bats tests/cmd_pr.bats tests/cmd_create_integration.bats tests/cmd_remove.bats tests/cmd_trust.bats tests/cmd_run.bats tests/cmd_rename.bats tests/cmd_config.bats tests/launch.bats tests/ui_color.bats|"
  "linux-3|ubuntu-latest|tests/hooks.bats tests/init.bats tests/core_resolve_target.bats tests/core_create_worktree.bats tests/integration_lifecycle.bats tests/worktree_dir_template.bats tests/config.bats tests/cmd_go.bats tests/cmd_help.bats tests/completion.bats tests/sanitize_branch_name.bats|"
  "macos-1|macos-15||tests/adapters.bats tests/launch.bats"
  "macos-2|macos-15|tests/sparse.bats tests/config.bats|tests/resolve_base_dir.bats tests/ui_color.bats"
  "macos-3|macos-15|tests/hooks.bats tests/cmd_copy.bats tests/cmd_list.bats tests/cmd_config.bats tests/sanitize_branch_name.bats|"
  "macos-4|macos-15|tests/init.bats tests/cmd_remove.bats tests/integration_lifecycle.bats tests/debug_trap.bats tests/provider.bats|"
  "macos-5|macos-15|tests/cmd_pr.bats tests/core_create_worktree.bats tests/cmd_run.bats tests/cmd_rename.bats tests/parse_args.bats|"
  "macos-6|macos-15|tests/copy_safety.bats tests/cmd_clean.bats tests/worktree_dir_template.bats tests/cmd_go.bats tests/completion.bats|"
  "macos-7|macos-15|tests/core_resolve_target.bats tests/cmd_create_integration.bats tests/cmd_trust.bats tests/cmd_help.bats tests/platform.bats|"
)

list_suites() {
  (
    cd "$ROOT_DIR"
    local f
    for f in tests/*.bats; do
      [ -e "$f" ] && printf '%s\n' "$f"
    done | LC_ALL=C sort
  )
}

emit_matrix() {
  local json='{"include":['
  local first=1
  local entry name os files overlap
  for entry in "${CI_GROUPS[@]}"; do
    IFS='|' read -r name os files overlap <<<"$entry"
    if [ "$first" -eq 0 ]; then
      json+=','
    fi
    first=0
    json+="{\"name\":\"$name\",\"os\":\"$os\",\"files\":\"$files\",\"overlap\":\"$overlap\"}"
  done
  json+=']}'
  printf '%s\n' "$json"
}

validate_suite() {
  local f="$1"
  case "$f" in
    tests/*.bats) ;;
    *)
      echo "Refusing to run non-suite path: $f" >&2
      exit 2
      ;;
  esac
  if [ ! -f "$ROOT_DIR/$f" ]; then
    echo "Test file not found: $f" >&2
    exit 1
  fi
}

run_bats_file() {
  local jobs="$1"
  local file="$2"
  validate_suite "$file"
  (
    cd "$ROOT_DIR"
    # Linux CI can run under non-default SIGPIPE disposition; restore default so
    # pipelines behave normally for BATS and test helpers.
    trap - PIPE 2>/dev/null || true
    bats --jobs "$jobs" "$file"
  )
}

run_files_sequential() {
  local jobs="$1"
  shift
  local f
  for f in "$@"; do
    [ -n "$f" ] || continue
    echo "==> bats --jobs $jobs $f"
    run_bats_file "$jobs" "$f"
  done
}

run_overlap_pair() {
  local total_jobs="$1"
  local a="$2"
  local b="$3"
  local jobs_a=$((total_jobs / 2))
  local jobs_b=$((total_jobs - jobs_a))
  [ "$jobs_a" -ge 1 ] || jobs_a=1
  [ "$jobs_b" -ge 1 ] || jobs_b=1

  echo "==> overlap: bats --jobs $jobs_a $a  +  bats --jobs $jobs_b $b"
  local pid_a pid_b status_a=0 status_b=0
  local tmp_a tmp_b
  tmp_a=$(mktemp -d "${TMPDIR:-/tmp}/wtr-bats-a.XXXXXX")
  tmp_b=$(mktemp -d "${TMPDIR:-/tmp}/wtr-bats-b.XXXXXX")

  (
    cd "$ROOT_DIR"
    export TMPDIR="$tmp_a"
    export XDG_CONFIG_HOME="$tmp_a/xdg"
    export GIT_CONFIG_GLOBAL="$tmp_a/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    mkdir -p "$XDG_CONFIG_HOME"
    trap - PIPE 2>/dev/null || true
    validate_suite "$a"
    bats --jobs "$jobs_a" "$a"
  ) &
  pid_a=$!

  (
    cd "$ROOT_DIR"
    export TMPDIR="$tmp_b"
    export XDG_CONFIG_HOME="$tmp_b/xdg"
    export GIT_CONFIG_GLOBAL="$tmp_b/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    mkdir -p "$XDG_CONFIG_HOME"
    trap - PIPE 2>/dev/null || true
    validate_suite "$b"
    bats --jobs "$jobs_b" "$b"
  ) &
  pid_b=$!

  wait "$pid_a" || status_a=$?
  wait "$pid_b" || status_b=$?

  rm -rf "$tmp_a" "$tmp_b"

  if [ "$status_a" -ne 0 ] || [ "$status_b" -ne 0 ]; then
    echo "Overlapped test invocation failed (status_a=$status_a status_b=$status_b)" >&2
    return 1
  fi
}

run_suites() {
  local jobs="$BATS_JOBS_DEFAULT"
  while [ $# -gt 0 ]; do
    case "$1" in
      --jobs)
        jobs="${2:-}"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        break
        ;;
    esac
  done

  if [ $# -eq 0 ]; then
    echo "No test files provided" >&2
    usage >&2
    exit 2
  fi

  local files=()
  local f
  for f in "$@"; do
    case "$f" in
      *' '*)
        # Allow a single space-separated list.
        # shellcheck disable=SC2086
        for part in $f; do
          files+=("$part")
        done
        ;;
      *)
        files+=("$f")
        ;;
    esac
  done

  run_files_sequential "$jobs" "${files[@]}"
}

run_group() {
  local group="${1:-}"
  local jobs="$BATS_JOBS_DEFAULT"
  if [ -z "$group" ]; then
    echo "Missing group name" >&2
    usage >&2
    exit 2
  fi

  local entry name os files overlap
  for entry in "${CI_GROUPS[@]}"; do
    IFS='|' read -r name os files overlap <<<"$entry"
    if [ "$name" = "$group" ]; then
      # Overlap pair runs concurrently (split worker budget); remaining files sequential.
      if [ -n "$overlap" ]; then
        local oa ob
        # shellcheck disable=SC2086
        set -- $overlap
        oa="${1:-}"
        ob="${2:-}"
        if [ -n "$oa" ] && [ -n "$ob" ]; then
          run_overlap_pair "$jobs" "$oa" "$ob"
        elif [ -n "$oa" ]; then
          run_files_sequential "$jobs" "$oa"
        fi
      fi
      if [ -n "$files" ]; then
        # shellcheck disable=SC2086
        run_files_sequential "$jobs" $files
      fi
      return 0
    fi
  done

  echo "Unknown group: $group" >&2
  exit 2
}

measure_suites() {
  printf '# measured test cost (seconds)\tfile\n'
  local f real
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    real=$(python3 -c "import subprocess,time,sys; s=time.time(); subprocess.run(['bats', sys.argv[1]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); print('%.2f'%(time.time()-s))" "$ROOT_DIR/$f")
    printf '%s\t%s\n' "$real" "$f"
  done < <(list_suites)
}

main() {
  local cmd="${1:-}"
  shift || true
  case "$cmd" in
    list)
      list_suites
      ;;
    matrix)
      emit_matrix
      ;;
    run)
      run_suites "$@"
      ;;
    run-group)
      run_group "$@"
      ;;
    measure)
      measure_suites "$@"
      ;;
    -h | --help | help | '')
      usage
      ;;
    *)
      echo "Unknown command: $cmd" >&2
      usage >&2
      exit 2
      ;;
  esac
}

main "$@"
