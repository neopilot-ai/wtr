#!/usr/bin/env bash

# List command
# shellcheck disable=SC2154  # _arg_* set by parse_args, _ctx_* set by resolve_*
cmd_list() {
  parse_args "--porcelain" "$@"

  local porcelain="${_arg_porcelain:-0}"

  resolve_repo_context || exit 1

  local repo_root="$_ctx_repo_root"
  local records
  records=$(list_worktree_records "$repo_root")

  # Machine-readable output (porcelain)
  if [ "$porcelain" -eq 1 ]; then
    # Output: path<tab>branch<tab>status
    local is_main="" path="" branch="" status="" linked_rows="" line
    while IFS= read -r line; do
      case "$line" in
        "")
          [ -z "$path" ] && continue
          if [ "$is_main" = "1" ]; then
            printf "%s\t%s\t%s\n" "$path" "$branch" "$status"
          else
            linked_rows="${linked_rows}${path}"$'\t'"${branch}"$'\t'"${status}"$'\n'
          fi
          is_main=""
          path=""
          branch=""
          status=""
          ;;
        "is_main "*)
          is_main="${line#is_main }"
          ;;
        "path "*)
          path=$(_tsv_unescape_field "${line#path }")
          ;;
        "branch "*)
          branch=$(_tsv_unescape_field "${line#branch }")
          ;;
        "status "*)
          status="${line#status }"
          ;;
      esac
    done <<EOF
$records
EOF

    if [ -n "$path" ]; then
      if [ "$is_main" = "1" ]; then
        printf "%s\t%s\t%s\n" "$path" "$branch" "$status"
      else
        linked_rows="${linked_rows}${path}"$'\t'"${branch}"$'\t'"${status}"$'\n'
      fi
    fi

    if [ -n "$linked_rows" ]; then
      printf "%s" "$linked_rows" | LC_ALL=C sort -t "$(printf '\t')" -k2,2 -k1,1
    fi
    return 0
  fi

  # Human-readable output - table format
  local main_row="" linked_rows="" line
  local is_main="" path="" branch="" status=""

  while IFS= read -r line; do
    case "$line" in
      "")
        if [ -n "$path" ]; then
          if [ "$is_main" = "1" ]; then
            main_row="${branch} [main repo]"$'\t'"${status}"$'\t'"${path}"
          else
            linked_rows="${linked_rows}${branch}"$'\t'"${status}"$'\t'"${path}"$'\n'
          fi
        fi
        is_main=""
        path=""
        branch=""
        status=""
        ;;
      "is_main "*)
        is_main="${line#is_main }"
        ;;
      "path "*)
        path=$(_tsv_unescape_field "${line#path }")
        ;;
      "branch "*)
        branch=$(_tsv_unescape_field "${line#branch }")
        ;;
      "status "*)
        status="${line#status }"
        ;;
    esac
  done <<EOF
$records
EOF

  if [ -n "$path" ]; then
    if [ "$is_main" = "1" ]; then
      main_row="${branch} [main repo]"$'\t'"${status}"$'\t'"${path}"
    else
      linked_rows="${linked_rows}${branch}"$'\t'"${status}"$'\t'"${path}"$'\n'
    fi
  fi

  # Compute column width from data (cap for readability)
  local branch_width=6
  local row_branch row_status row_path
  if [ -n "$main_row" ]; then
    IFS=$'\t' read -r row_branch row_status row_path <<ROW
$main_row
ROW
    if [ ${#row_branch} -gt "$branch_width" ]; then
      branch_width=${#row_branch}
    fi
  fi
  if [ -n "$linked_rows" ]; then
    while IFS=$'\t' read -r row_branch row_status row_path; do
      [ -z "$row_branch" ] && continue
      if [ ${#row_branch} -gt "$branch_width" ]; then
        branch_width=${#row_branch}
      fi
    done <<ROWS
$linked_rows
ROWS
  fi
  [ "$branch_width" -gt 40 ] && branch_width=40

  echo "Git Worktrees"
  echo ""
  printf "%-${branch_width}s  %-8s %s\n" "BRANCH" "STATUS" "PATH"
  printf "%-${branch_width}s  %-8s %s\n" "------" "------" "----"

  if [ -n "$main_row" ]; then
    IFS=$'\t' read -r row_branch row_status row_path <<ROW
$main_row
ROW
    printf "%-${branch_width}s  %-8s %s\n" "$row_branch" "$row_status" "$row_path"
  fi

  if [ -n "$linked_rows" ]; then
    printf "%s" "$linked_rows" | LC_ALL=C sort -t "$(printf '\t')" -k1,1 -k3,3 | while IFS=$'\t' read -r row_branch row_status row_path; do
      [ -z "$row_branch" ] && continue
      printf "%-${branch_width}s  %-8s %s\n" "$row_branch" "$row_status" "$row_path"
    done
  fi

  echo ""
  echo "Tip: Use 'git wtr list --porcelain' for machine-readable output"
}
