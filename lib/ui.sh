#!/usr/bin/env bash
# UI utilities for logging and prompting

# ── Color support ────────────────────────────────────────────────────────────
# Color variables — empty when disabled, ANSI codes when enabled.
# Pre-computed once at source time; zero per-call overhead.
_UI_GREEN="" _UI_YELLOW="" _UI_RED="" _UI_CYAN=""
_UI_BOLD="" _UI_RESET=""
_UI_BOLD_STDOUT="" _UI_RESET_STDOUT=""

# Check if color output should be enabled for a file descriptor
# Respects: NO_COLOR (no-color.org), WTR_COLOR env, TTY detection
# Usage: _ui_should_color <fd>
_ui_should_color() {
  [ -n "${NO_COLOR:-}" ] && return 1
  case "${WTR_COLOR:-auto}" in
    always) return 0 ;;
    never) return 1 ;;
  esac
  [ -t "$1" ]
}

_ui_enable_color() {
  _UI_GREEN=$(printf '\033[0;32m')
  _UI_YELLOW=$(printf '\033[0;33m')
  _UI_RED=$(printf '\033[0;31m')
  _UI_CYAN=$(printf '\033[0;36m')
  _UI_BOLD=$(printf '\033[1m')
  _UI_RESET=$(printf '\033[0m')
  _UI_BOLD_STDOUT="$_UI_BOLD"
  _UI_RESET_STDOUT="$_UI_RESET"
}

_ui_disable_color() {
  _UI_GREEN="" _UI_YELLOW="" _UI_RED="" _UI_CYAN=""
  _UI_BOLD="" _UI_RESET=""
  _UI_BOLD_STDOUT="" _UI_RESET_STDOUT=""
}

# Phase 1: auto-detect color at source time (before config.sh is available)
if _ui_should_color 2; then
  _UI_GREEN=$(printf '\033[0;32m')
  _UI_YELLOW=$(printf '\033[0;33m')
  _UI_RED=$(printf '\033[0;31m')
  _UI_CYAN=$(printf '\033[0;36m')
  _UI_BOLD=$(printf '\033[1m')
  _UI_RESET=$(printf '\033[0m')
fi
if _ui_should_color 1; then
  _UI_BOLD_STDOUT=$(printf '\033[1m')
  _UI_RESET_STDOUT=$(printf '\033[0m')
fi

# Phase 2: re-evaluate after config.sh is available
# Called from bin/wtr after config.sh is sourced
_ui_apply_color_config() {
  # NO_COLOR always wins, regardless of config
  if [ -n "${NO_COLOR:-}" ]; then
    _ui_disable_color
    return 0
  fi
  local color_mode
  color_mode=$(cfg_get "wtr.ui.color") || true
  [ -z "$color_mode" ] && return 0
  case "$color_mode" in
    always) _ui_enable_color ;;
    never) _ui_disable_color ;;
  esac
}

# ── Logging functions ────────────────────────────────────────────────────────

log_info() {
  printf "%s[OK]%s %s\n" "$_UI_GREEN" "$_UI_RESET" "$*" >&2
}

log_warn() {
  printf "%s[!]%s %s\n" "$_UI_YELLOW" "$_UI_RESET" "$*" >&2
}

log_error() {
  printf "%s[x]%s %s\n" "$_UI_RED" "$_UI_RESET" "$*" >&2
}

log_step() {
  printf "%s==>%s %s\n" "${_UI_BOLD}${_UI_CYAN}" "$_UI_RESET" "$*" >&2
}

log_question() {
  printf "%s[?]%s %s" "$_UI_BOLD_STDOUT" "$_UI_RESET_STDOUT" "$*" >&2
}

# Suggest closest matches for a mistyped token.
# Usage: suggest_closest "needle" candidates...
# Prints matching candidates (one per line) to stdout.
suggest_closest() {
  local needle="$1"
  shift
  [ $# -gt 0 ] || return 0
  printf '%s\n' "$@" | awk -v needle="$needle" '
  function min3(a, b, c,    m) { m = a; if (b < m) m = b; if (c < m) m = c; return m }
  function lev(a, b,    n, m, i, j, cost, prev, cur, tmp) {
    n = length(a); m = length(b)
    if (n == 0) return m
    if (m == 0) return n
    for (j = 0; j <= m; j++) prev[j] = j
    for (i = 1; i <= n; i++) {
      cur[0] = i
      for (j = 1; j <= m; j++) {
        cost = (substr(a, i, 1) == substr(b, j, 1)) ? 0 : 1
        cur[j] = min3(cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost)
      }
      for (j = 0; j <= m; j++) { tmp = prev[j]; prev[j] = cur[j]; cur[j] = tmp }
    }
    return prev[m]
  }
  BEGIN { n = 0 }
  NF {
    d = lev(needle, $0)
    maxd = (length(needle) <= 4 ? 2 : 3)
    if (d <= maxd) {
      n++
      dist[n] = d
      word[n] = $0
    }
  }
  END {
    # simple insertion sort by distance, then lexical for stability
    for (i = 2; i <= n; i++) {
      dd = dist[i]; ww = word[i]; j = i - 1
      while (j >= 1 && (dist[j] > dd || (dist[j] == dd && word[j] > ww))) {
        dist[j + 1] = dist[j]; word[j + 1] = word[j]; j--
      }
      dist[j + 1] = dd; word[j + 1] = ww
    }
    if (n < 1) exit
    best = dist[1]
    limit = 0
    for (i = 1; i <= n && limit < 5; i++) {
      if (dist[i] != best) break
      print word[i]
      limit++
    }
  }
  '
}

# Print a git-style "did you mean" block to stderr.
# Usage: print_suggestions "command" "needle" candidates...
print_suggestions() {
  local kind="$1" needle="$2"
  shift 2
  local matches
  matches=$(suggest_closest "$needle" "$@")
  [ -n "$matches" ] || return 1

  local count
  count=$(printf '%s\n' "$matches" | grep -c .)

  echo "" >&2
  if [ "$count" -eq 1 ]; then
    echo "The most similar $kind is" >&2
  else
    echo "The most similar ${kind}s are" >&2
  fi
  printf '%s\n' "$matches" | while IFS= read -r m; do
    printf '\t%s\n' "$m" >&2
  done
}

# ── Help and prompts ─────────────────────────────────────────────────────────

# Show help for the current command and exit (called by parse_args on --help)
show_command_help() {
  cmd_help "${_WTR_CURRENT_COMMAND:-}"
  exit 0
}

# Prompt for yes/no confirmation
# Usage: prompt_yes_no "Question text" [default]
# Returns: 0 for yes, 1 for no
prompt_yes_no() {
  local question="$1"
  local default="${2:-n}"
  local prompt_suffix="[y/N]"

  if [ "$default" = "y" ]; then
    prompt_suffix="[Y/n]"
  fi

  if [ ! -t 0 ]; then
    log_warn "Interactive confirmation required but stdin is not a TTY; defaulting to '$default'"
    log_info "Re-run with --yes to proceed non-interactively"
    [ "$default" = "y" ] && return 0 || return 1
  fi

  log_question "$question $prompt_suffix "
  read -r reply

  case "$reply" in
    [yY] | [yY][eE][sS])
      return 0
      ;;
    [nN] | [nN][oO])
      return 1
      ;;
    "")
      [ "$default" = "y" ] && return 0 || return 1
      ;;
    *)
      log_warn "Unrecognized response '$reply'; using default"
      [ "$default" = "y" ] && return 0 || return 1
      ;;
  esac
}

# Prompt for text input
# Usage: prompt_input "Question text" [variable_name]
# If variable_name provided, sets it, otherwise echoes result
prompt_input() {
  local question="$1"
  local var_name="${2:-}"

  if [ ! -t 0 ]; then
    log_error "Interactive input required but stdin is not a TTY"
    log_info "Provide the required argument to run non-interactively"
    exit 1
  fi

  log_question "$question "
  read -r input

  if [ -n "$var_name" ]; then
    printf -v "$var_name" '%s' "$input"
  else
    printf "%s" "$input"
  fi
}
