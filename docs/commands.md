# Command Reference

> Complete command reference for `git wtr`

[Back to README](../README.md) | [Configuration](configuration.md) | [Advanced Usage](advanced-usage.md) | [Agent Usage](agent-usage.md) | [Troubleshooting](troubleshooting.md)

---

## Table of Contents

- [Overview](#overview)
- [Global Behavior](#global-behavior)
- [Worktree Creation](#worktree-creation)
  - [`new`](#new)
  - [`pr`](#pr)
- [Navigation and Execution](#navigation-and-execution)
  - [`go`](#go)
  - [`run`](#run)
  - [`cd` (shell integration)](#cd-shell-integration)
- [Editors and AI Tools](#editors-and-ai-tools)
  - [`editor`](#editor)
  - [`ai`](#ai)
- [Management](#management)
  - [`list` / `ls`](#list--ls)
  - [`rm`](#rm)
  - [`mv` / `rename`](#mv--rename)
  - [`clean`](#clean)
  - [`copy`](#copy)
- [Setup and Diagnostics](#setup-and-diagnostics)
  - [`config`](#config)
  - [`init`](#init)
  - [`doctor`](#doctor)
  - [`adapter`](#adapter)
  - [`completion`](#completion)
  - [`trust`](#trust)
  - [`version`](#version)
  - [`help`](#help)

---

## Overview

`git wtr` is a `git` subcommand. All commands are run as:

```bash
git wtr <command> [args...]
```

For local development in this repository, the equivalent direct entrypoint is `./bin/wtr <command>`.

## Global Behavior

- **Branch/ID argument:** Most commands accept a branch name or worktree identifier.
- **Main repo ID:** The special ID `1` refers to the main repository (for `go`, `run`, `editor`, `ai`).
- **Path output:** `git wtr go` prints the worktree path to stdout; human status messages go to stderr.
- **Porcelain output:** `new --porcelain` and `list --porcelain` emit machine-readable output (see [Agent Usage](agent-usage.md)).
- **Shell integration:** `cd`-style navigation requires `git wtr init` shell integration (see [`init`](#init)).

---

## Worktree Creation

### `new`

Create a new worktree.

```bash
git wtr new <branch> [options]
```

**Options:**

| Option | Description |
|---|---|
| `--from <ref>` | Create from a specific ref/branch/commit |
| `--from-current` | Create from the current branch (useful for parallel worktrees) |
| `--remote <name>` | Remote used for default base refs (default: `origin` / configured default) |
| `--track <mode>` | Tracking mode: `auto`, `remote`, `local`, `none` |
| `--no-copy` | Skip file/directory copying |
| `--no-fetch` | Skip `git fetch` before creation |
| `--no-hooks` | Skip post-create hooks |
| `--sparse` | Inherit sparse-checkout from the base worktree (Git 2.36+) |
| `--no-sparse` | Disable sparse-checkout inheritance |
| `--force` | Allow same branch in multiple worktrees (requires `--name` or `--folder`) |
| `--name <suffix>` | Append a suffix to the default folder name |
| `--folder <name>` | Use an explicit folder name |
| `--yes` | Non-interactive mode (accept defaults / skip prompts) |
| `--porcelain` | Machine-readable `key<TAB>value` output (implies `--yes`) |
| `-e`, `--editor` | Open in editor after creation |
| `-a`, `--ai` | Start AI tool after creation |

**Examples:**

```bash
git wtr new feature/auth
git wtr new feature/auth --from main
git wtr new hotfix --from-current --name hotfix-2
git wtr new feature/auth -e
git wtr new agent/task --porcelain --no-hooks --no-copy
```

**Notes:**
- Folder names are sanitized from branch names (`feature/foo` -> `feature-foo`).
- `--porcelain` cannot be combined with `--editor` or `--ai`.
- If hooks/copy/sparse are configured, `new` runs those steps after worktree creation.

### `pr`

Create a worktree for a GitHub pull request (requires `gh`).

```bash
git wtr pr <number|url|branch> [options]
```

**Options:**

| Option | Description |
|---|---|
| `-b`, `--branch <name>` | Local branch name (default: PR head branch) |
| `-R`, `--repo <repo>` | Repository to use for `gh pr view` |
| `--remote <name>` | Remote/repository used for ref fetch fallback |
| `--no-copy` | Skip file copying |
| `--no-hooks` | Skip post-create hooks |
| `--force` | Allow same branch in multiple worktrees (requires `--name` or `--folder`) |
| `--name <suffix>` | Append a suffix to the default folder name |
| `--folder <name>` | Use an explicit folder name |
| `--yes` | Non-interactive mode |
| `-e`, `--editor` | Open in editor after creation |
| `-a`, `--ai` | Start AI tool after creation |

**Examples:**

```bash
git wtr pr 123
git wtr pr https://github.com/owner/repo/pull/123
git wtr pr feature/auth-fix --branch pr-auth-fix
```

---

## Navigation and Execution

### `go`

Print the worktree path for a branch/ID.

```bash
git wtr go <branch|id>
```

**Examples:**

```bash
git wtr go feature/auth
git wtr go 1
cd "$(git wtr go feature/auth)"
```

Use `wtr cd <branch>` (shell integration) for direct navigation.

### `run`

Run a command inside a worktree.

```bash
git wtr run <branch|id> [--] <command...>
```

**Examples:**

```bash
git wtr run feature/auth npm test
git wtr run feature/auth -- npm test -v
git wtr run 1 npm run build
```

**Notes:**
- Use `--` before commands that start with options.
- Command output goes to stdout/stderr as normal; `git wtr` status messages go to stderr.

### `cd` (shell integration)

`cd` is provided by shell integration (not a standalone binary subcommand that changes your parent shell).

```bash
wtr cd <branch|id>
wtr cd               # interactive picker (requires fzf)
```

Set it up with [`init`](#init).

---

## Editors and AI Tools

### `editor`

Open a worktree in an editor.

```bash
git wtr editor <branch|id> [--editor <name>]
```

**Examples:**

```bash
git wtr editor feature/auth
git wtr editor 1
git wtr editor feature/auth --editor vscode
```

**Notes:**
- Default editor comes from `wtr.editor.default` (or `.wtrconfig` defaults) unless overridden.
- Use `git wtr adapter` to list available editors.

### `ai`

Start an AI coding tool in a worktree.

```bash
git wtr ai <branch|id> [--ai <name>] [-- <args...>]
```

**Examples:**

```bash
git wtr ai feature/auth
git wtr ai feature/auth --ai claude
git wtr ai feature/auth --ai aider -- --model gpt-4o
```

**Notes:**
- Default tool comes from `wtr.ai.default` (or `.wtrconfig` defaults) unless overridden.
- `--` passes extra arguments through to the AI tool.

---

## Management

### `list` / `ls`

List worktrees.

```bash
git wtr list [--porcelain]
git wtr ls [--porcelain]
```

**Output:**
- Human output: table with branch, status, and path (main repo listed first).
- `--porcelain`: tab-separated `path<TAB>branch<TAB>status` rows.

**Examples:**

```bash
git wtr list
git wtr list --porcelain
```

### `rm`

Remove one or more worktrees.

```bash
git wtr rm <branch|id>... [options]
```

**Options:**

| Option | Description |
|---|---|
| `--delete-branch` | Also delete the branch (prompts unless `--yes`) |
| `--force` | Force removal even if worktree is dirty |
| `--yes` | Skip confirmation prompts |

**Examples:**

```bash
git wtr rm feature/auth
git wtr rm feature/a feature/b --yes
git wtr rm feature/auth --delete-branch --yes
```

**Notes:**
- You cannot remove the main repository.
- `preRemove` hooks run before removal (failure aborts unless `--force`).

### `mv` / `rename`

Rename a worktree and its local branch.

```bash
git wtr mv <old> <new> [--force] [--yes]
git wtr rename <old> <new> [--force] [--yes]
```

**Options:**

| Option | Description |
|---|---|
| `--force` | Allow move when git requires force (e.g. locked worktree) |
| `--yes` | Skip confirmation prompt |

**Examples:**

```bash
git wtr mv feature-wip feature-auth
git wtr rename old-name new-name
```

**Notes:**
- Renames the local branch and worktree folder mapping; remote branch names are not changed.

### `clean`

Remove stale worktrees and (optionally) merged/closed PR worktrees.

```bash
git wtr clean [options]
```

**Options:**

| Option | Description |
|---|---|
| `--merged` | Also remove worktrees whose PRs/MRs are merged |
| `--closed` | Also remove worktrees whose PRs/MRs are closed |
| `--to <ref>` | Only remove worktrees for PRs/MRs targeting `<ref>` |
| `--yes`, `-y` | Skip confirmation prompts |
| `--dry-run`, `-n` | Show what would be removed without removing |
| `--force`, `-f` | Force removal even with uncommitted/untracked changes |

**Examples:**

```bash
git wtr clean
git wtr clean --merged
git wtr clean --merged --closed --to main
git wtr clean --merged --dry-run
git wtr clean --merged --force --yes
```

**Notes:**
- `clean` also detects locked registry entries whose directories no longer exist and offers to unlock/prune them.
- `--merged/--closed` uses GitHub (`gh`) or GitLab (`glab`) based on provider detection/config.

### `copy`

Copy files or directories from a source worktree/repo to target worktrees.

```bash
git wtr copy <target>... [-a] [--from <source>] [-n] [-- <pattern>...]
```

**Options:**

| Option | Description |
|---|---|
| `-a`, `--all` | Copy to all worktrees |
| `--from <source>` | Source worktree/ID (default: main repo) |
| `-n`, `--dry-run` | Preview only |

**Examples:**

```bash
git wtr copy my-feature
git wtr copy my-feature -- ".env*" "*.json"
git wtr copy -a --from main -- ".env.example"
git wtr copy -n my-feature -- "**/.env*"
```

**Notes:**
- Without `-- <pattern>...`, configured `wtr.copy.include` / `wtr.copy.exclude` patterns are used.
- Directory copies use `wtr.copy.includeDirs` / `wtr.copy.excludeDirs`.

---

## Setup and Diagnostics

### `config`

Get/set/list `wtr.*` configuration.

```bash
git wtr config {get|set|add|unset} <key> [value] [--local|--global|--system]
git wtr config list [--local|--global|--system]
```

**Examples:**

```bash
git wtr config list
git wtr config get wtr.editor.default
git wtr config set wtr.editor.default cursor --global
git wtr config add wtr.copy.include "**/.env.example"
git wtr config unset wtr.ai.default --local
```

**Notes:**
- Unknown keys produce a warning and a closest-key suggestion.
- Write operations (`set/add/unset`) default to local scope.

### `init`

Generate shell integration for `wtr cd` / shell wrappers.

```bash
git wtr init <bash|zsh|fish> [--as <name>]
```

**Examples:**

```bash
# Bash
eval "$(git wtr init bash)"

# Zsh
eval "$(git wtr init zsh)"

# Fish
git wtr init fish | source
```

`init` also supports a cached helper function for faster shell startup (see `git wtr help init`).

### `doctor`

Check environment and configuration health.

```bash
git wtr doctor
```

Checks include:
- Git availability/version
- repository/worktrees directory
- editor/AI adapter availability
- provider/CLI (`gh`/`glab`) status
- optional tools (e.g. `fzf`)
- shell integration hints

### `adapter`

List available editor and AI adapters.

```bash
git wtr adapter
git wtr adapters
```

### `completion`

Generate shell completion scripts.

```bash
git wtr completion <bash|zsh|fish>
```

### `trust`

Review and approve executable command entries from `.wtrconfig`.

```bash
git wtr trust
```

Required before `.wtrconfig`-defined hooks and editor/AI defaults are executed.

### `version`

Print version.

```bash
git wtr version
git wtr --version
```

### `help`

Show general or command-specific help.

```bash
git wtr help
git wtr help <command>
```

---

## See Also

- [Configuration Reference](configuration.md)
- [Advanced Usage](advanced-usage.md)
- [AI Agent Usage](agent-usage.md)
- [Troubleshooting](troubleshooting.md)
