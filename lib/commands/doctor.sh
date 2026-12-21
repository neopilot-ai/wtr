#!/usr/bin/env bash

# Doctor command (health check)
cmd_doctor() {
  parse_args "" "$@"

  echo "Running git wtr health check..."
  echo ""

  local issues=0

  # Check git
  if command -v git >/dev/null 2>&1; then
    local git_version git_version_num git_major git_minor
    git_version=$(git --version)
    git_version_num=$(printf "%s" "$git_version" | sed -n 's/.*version \([0-9][0-9.]*\).*/\1/p')
    git_major=${git_version_num%%.*}
    git_minor=${git_version_num#*.}
    git_minor=${git_minor%%.*}
    if [ -n "$git_major" ] && [ -n "$git_minor" ] && { [ "$git_major" -gt 2 ] 2>/dev/null || { [ "$git_major" -eq 2 ] && [ "$git_minor" -ge 17 ]; }; }; then
      echo "[OK] Git: $git_version"
    else
      echo "[!] Git: $git_version (git wtr requires Git 2.17+)"
      issues=$((issues + 1))
    fi
  else
    echo "[x] Git: not found"
    issues=$((issues + 1))
  fi

  # Check SHA-256 tool (used for .wtrconfig trust)
  if command -v shasum >/dev/null 2>&1; then
    echo "[OK] SHA-256: shasum"
  elif command -v sha256sum >/dev/null 2>&1; then
    echo "[OK] SHA-256: sha256sum"
  elif command -v openssl >/dev/null 2>&1; then
    echo "[OK] SHA-256: openssl"
  else
    echo "[!] SHA-256: no tool found (needed for .wtrconfig hook trust; install shasum/sha256sum/openssl)"
  fi

  # Check repo
  local repo_root
  if repo_root=$(discover_repo_root 2>/dev/null); then
    echo "[OK] Repository: $repo_root"

    # Check worktree base dir
    local base_dir prefix
    base_dir=$(resolve_base_dir "$repo_root")
    prefix=$(cfg_default wtr.worktrees.prefix WTR_WORKTREES_PREFIX "")

    if [ -d "$base_dir" ]; then
      local count prunable_count locked_count wt_label
      count=$(git worktree list --porcelain 2>/dev/null | grep -c '^worktree ' || true)
      count=$((count - 1)) # Exclude main worktree
      [ "$count" -lt 0 ] && count=0
      prunable_count=$(git worktree list --porcelain 2>/dev/null | grep -c '^prunable' || true)
      locked_count=$(git worktree list --porcelain 2>/dev/null | grep -c '^locked' || true)
      wt_label="worktrees"
      [ "$count" -eq 1 ] && wt_label="worktree"
      echo "[OK] Worktrees directory: $base_dir ($count $wt_label)"
      if [ "$prunable_count" -gt 0 ]; then
        echo "[!] Prunable worktrees: $prunable_count (run: git worktree prune)"
        issues=$((issues + 1))
      fi
      if [ "$locked_count" -gt 0 ]; then
        echo "[i] Locked worktrees: $locked_count"
      fi
    else
      echo "[i] Worktrees directory: $base_dir (not created yet)"
    fi
    if [ -n "$prefix" ]; then
      echo "[i] Worktree prefix: $prefix"
    fi
  else
    echo "[x] Not in a git repository"
    issues=$((issues + 1))
  fi

  # Check configured editor (with .wtrconfig support)
  local editor
  editor=$(_cfg_editor_default)
  if [ "$editor" != "none" ]; then
    if load_editor_adapter "$editor" 2>/dev/null; then
      if editor_can_open 2>/dev/null; then
        echo "[OK] Editor: $editor (found)"
      else
        echo "[!] Editor: $editor (configured but not found in PATH)"
        echo "    Fix: install '$editor' or run: git wtr config set wtr.editor.default <name>"
      fi
    else
      echo "[!] Editor: $editor (adapter not found)"
      echo "    Fix: run: git wtr config set wtr.editor.default <name>"
    fi
  else
    echo "[i] Editor: none configured (set with: git wtr config set wtr.editor.default <name>)"
  fi

  # Check configured AI tool (with .wtrconfig support)
  local ai_tool
  ai_tool=$(_cfg_ai_default)
  if [ "$ai_tool" != "none" ]; then
    if load_ai_adapter "$ai_tool" 2>/dev/null; then
      if ai_can_start 2>/dev/null; then
        echo "[OK] AI tool: $ai_tool (found)"
      else
        echo "[!] AI tool: $ai_tool (configured but not found in PATH)"
        echo "    Fix: install '$ai_tool' or run: git wtr config set wtr.ai.default <name>"
      fi
    else
      echo "[!] AI tool: $ai_tool (adapter not found)"
      echo "    Fix: run: git wtr config set wtr.ai.default <name>"
    fi
  else
    echo "[i] AI tool: none configured (set with: git wtr config set wtr.ai.default <name>)"
  fi

  # Check OS
  local os
  os=$(detect_os)
  echo "[OK] Platform: $os"

  # Check hosting provider
  if [ -n "$repo_root" ]; then
    local provider
    provider=$(detect_provider 2>/dev/null) || true
    if [ -n "$provider" ]; then
      echo "[OK] Provider: $provider"
      case "$provider" in
        github)
          if command -v gh >/dev/null 2>&1; then
            echo "[OK] GitHub CLI: $(gh --version 2>/dev/null | head -1)"
          else
            echo "[!] GitHub CLI: not found (needed for: clean --merged/--closed)"
          fi
          ;;
        gitlab)
          if command -v glab >/dev/null 2>&1; then
            echo "[OK] GitLab CLI: $(glab --version 2>/dev/null | head -1)"
          else
            echo "[!] GitLab CLI: not found (needed for: clean --merged/--closed)"
          fi
          ;;
      esac
    else
      echo "[i] Provider: unknown (set wtr.provider for clean --merged/--closed)"
    fi
  fi

  # Check .wtrconfig trust status (hooks/defaults)
  if [ -n "$repo_root" ]; then
    local _wtrconfig
    _wtrconfig=$(_wtrconfig_path 2>/dev/null || true)
    if [ -n "$_wtrconfig" ] && [ -f "$_wtrconfig" ]; then
      local _wtr_defs=""
      _wtr_defs=$(_hooks_read_definitions "$_wtrconfig" 2>/dev/null || true)
      if [ -n "$_wtr_defs" ]; then
        if _hooks_snapshot_is_trusted "$_wtrconfig" "$_wtr_defs"; then
          echo "[OK] .wtrconfig: trusted (hooks/defaults)"
        else
          echo "[!] .wtrconfig: has untrusted hooks/defaults (run: git wtr trust)"
        fi
      else
        echo "[i] .wtrconfig: present (no hooks/defaults requiring trust)"
      fi
    fi
  fi

  # Check fzf (optional, for interactive picker)
  if command -v fzf >/dev/null 2>&1; then
    echo "[OK] fzf: $(fzf --version 2>/dev/null | awk '{print $1}') (interactive picker: wtr cd)"
  else
    echo "[i] fzf: not found (install for interactive picker: wtr cd)"
  fi

  # Check shell integration (required for wtr cd)
  local _shell_name _rc_file
  _shell_name="$(basename "${SHELL:-bash}")"
  case "$_shell_name" in
    zsh) _rc_file="$HOME/.zshrc" ;;
    bash) _rc_file="$HOME/.bashrc" ;;
    fish) _rc_file="$HOME/.config/fish/config.fish" ;;
    *) _rc_file="" ;;
  esac
  if [ "$_shell_name" = "fish" ]; then
    echo "[i] Shell integration: run 'git wtr init fish | source' for setup instructions"
  fi
  if [ -n "$_rc_file" ] && [ -f "$_rc_file" ] && grep -qE 'git wtr init|wtr/init-' "$_rc_file" 2>/dev/null; then
    echo "[OK] Shell integration: loaded (wtr cd available)"
  elif [ -n "$_rc_file" ]; then
    echo "[i] Shell integration: not detected in $_rc_file"
    echo "    Setup: eval \"\$(git wtr init $_shell_name)\"  (add to $_rc_file)"
  else
    echo "[i] Shell integration: unknown shell; run 'git wtr help init' for setup instructions"
  fi

  echo ""
  if [ "$issues" -eq 0 ]; then
    echo "Everything looks good!"
    return 0
  else
    echo "[!] Found $issues issue(s)"
    return 1
  fi
}
