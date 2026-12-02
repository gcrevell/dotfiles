# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Personal dotfiles repo for setting up zsh (via oh-my-zsh) on macOS and Linux. Small, all bash/zsh, no build system, no tests, no package manager.

## Running / testing changes

There's no test suite. To validate changes, run the install flow itself:

```bash
./install.sh --env personal            # personal git config + LLM headless signing & key sync from 1P
./install.sh --env personal-headless   # minimal personal git config (no 1Password / no prompts)
./install.sh --env work                # work git & SSH config (interactive 1P desktop signing & URL routing)
```

- `linux-install.sh` and `mac-install.sh` are also safe to run standalone (each `source`s `lib.sh` itself).
- Scripts use `set -euo pipefail` (`install.sh`) / `set -e` (the others) — keep new code compatible with that (no unbound var reads, check command success).
- `lib.sh` only defines `info()`/`warn()` helpers and has no side effects when sourced.

## Architecture

`install.sh` is the entrypoint and orchestrates everything in order:

1. On Linux, runs `linux-install.sh` first (installs zsh via whichever package manager is present — apt/dnf/pacman/zypper/apk — and chsh's it as the default shell, then `direnv`, `jq`, `ag` (the_silver_searcher — `silversearcher-ag` on apt), and, outside of `personal-headless`, `gh`) **before** oh-my-zsh is installed, since oh-my-zsh requires zsh to exist. `gh` is the one package not available from the stock apt repos on older Ubuntu/Debian, so the apt branch registers GitHub's own repo (`cli.github.com/packages`) before installing. `personal-headless` skips it entirely — that's the Pi fleet's environment, and nothing there has a GitHub credential to use `gh` with.
2. Installs oh-my-zsh itself (unattended) plus the `zsh-autosuggestions` and `zsh-syntax-highlighting` plugins if missing, and copies `pure.zsh-theme` into oh-my-zsh's custom themes dir.
3. On macOS, runs `mac-install.sh` with the environment flag (installs Homebrew, `1password-cli` for `personal`/`work`, the `claude-code` cask, `git-recent`, `direnv`, `gh`, `bash` (for Claude Code, see below), `jq`, `ag` (`the_silver_searcher`), `tea` — the Gitea CLI, macOS-only — and, for `personal` only, `influxdb-cli`, the `paperless-ngx-cli` cask from `stefanhoth/tap` along with its bundled Claude Code skill (upgraded and reinstalled every run, with `disable-model-invocation: true` added so it only loads as `/paperless-ngx-cli`), and `unifly` (the UniFi Network CLI) from `hyperb1iss/tap` along with its Claude Code skill, reinstalled every run so it matches the upgraded binary, with `disable-model-invocation: true` added so it only loads as `/unifly`), then copies `zshrc.darwin` into `~/.zshrc-config/darwin.zsh`.
4. Backs up any existing `~/.zshrc` to `~/.zshrc.local` (or to `~/.zshrc.bak` if `.zshrc.local` already exists), then installs this repo's `zshrc` as `~/.zshrc`.
5. Sets up global git aliases (`co`, `lg`), and configures Git and SSH per `--env`:
   - `work`: Interactive 1Password setup (`user.name = "Gabriel Revells"`, prompts for work email, work org, and public signing key if not set; configures `op-ssh-sign`, 1P `IdentityAgent`, and URL rewriting for the work org).
   - `personal`: LLM setup (`user.name = "Skyler Revells"`, iCloud email; installs `sync-llm-keys` to `~/.local/bin/sync-llm-keys` and runs it; installs `ssh-keygen-noagent.sh` to `~/.local/bin/ssh-keygen-noagent` and points `gpg.ssh.program` at it, which is what keeps signing on the on-disk key rather than the 1Password agent — see that script's header; configures non-interactive push keys `id_personal_github` and `id_personal_gitea` for `git-server`). Writes a marker-delimited managed block at the **top** of `~/.ssh/config` (backing the old file up to `~/.ssh/config.bak`), since ssh takes the first value it obtains for an option and the agent-based entries below it would otherwise win. Re-running replaces that block rather than stacking duplicates.
   - `personal-headless`: Minimal personal setup with no 1Password CLI, no token/org prompts, and no signing overrides.
6. Within `mac-install.sh`, under `personal` only, sets up Claude Code token-usage shipping: clones `github.com/gcrevell/claude-token-influx` to `~/src/claude-token-influx` (fast-forward only if already present), installs `claude-tokens-influx.sh` to `~/.local/bin/claude-tokens-influx`, renders `claude-tokens.plist` into `~/Library/LaunchAgents/com.skyler.claude-tokens.plist`, and `bootout`s then `bootstrap`s the agent. See below.
   Also under `personal`, clones the private `github.com/gcrevell/glog` to `~/src/glog` (fast-forward only if present; a failed clone, e.g. before `gh auth login`, only warns) and symlinks its `glog` script into `~/.local/bin`. Its URL and token live in the untracked `~/.config/glog/config.vars`, which this only creates the directory for and tightens.
7. Copies `themes/claude-theme-satellite.json` into `~/.claude/themes/` regardless of `--env`, and a ccstatusline config into `~/.config/ccstatusline/settings.json`: `ccstatusline-config.work.json` for `work` (shows session cost), `ccstatusline-config.personal.json` for `personal`/`personal-headless` (shows subscription usage instead). The status line's widget colors are hardcoded hex values pulled from `claude-theme-satellite.json`'s roles (e.g. `claude`, `remember`, `planMode`, `fastMode`, `success`, `text`) so it matches the Claude Code theme. The personal config's weekly usage is a `custom-command` widget running `jq` over Claude Code's status JSON (`rate_limits.seven_day.used_percentage`) rather than ccstatusline's own `weekly-usage` widget, because ccstatusline has no way to hide a widget below a threshold — the `jq` filter prints nothing until weekly usage is above 80%. The leading `, ` lives in that command's output rather than in a `separator` widget, since ccstatusline would still render a separator before an empty widget.
8. Rebuilds `~/.claude/settings.json` from three layers with `jq` — the existing file, then the tracked `claude-settings.json`, then `~/.claude-settings.local.json` — each overwriting the one before it. Skipped with a warning if `jq` isn't on `PATH`. This is what turns on the status line above: `claude-settings.json` sets `statusLine` to run `npx -y ccstatusline@latest`, which reads the config installed in step 7. Before the merge it copies `claude-hooks/rm-literal-paths.py` to `~/.claude/hooks/`, and the same `jq` call then registers it as a `PreToolUse` hook on `Bash` (see the arrays note below). The hook denies a recursive `rm` whose arguments contain `$` or a backtick, so Claude writes literal paths.
9. Force-applies the keys in the tracked `claude-global-config.json` (currently just `prStatusFooterEnabled: false`, which hides Claude Code's native PR/MR footer badge — redundant once the status line's own `git-review` widget shows it) over `~/.claude.json`, Claude Code's own global config file. Skipped if that file doesn't exist yet (Claude Code creates it on first run) or if `jq` isn't on `PATH`.

`~/.secrets.env` is the one place for credentials. `install.sh` creates it empty with mode `0600` if missing, `chmod`s it to `0600` on every run, and otherwise never touches it. **Never add credentials to this repo or have `install.sh` write them.** The installed `~/.zshrc` sources it just before `~/.zshrc.local`, and `claude-settings.json` sets `env.BASH_ENV` to it so Claude Code's Bash tool, which never reads `~/.zshrc`, gets the same variables. Two details:

- **`$HOME` in `claude-settings.json` is expanded by `install.sh`, not by Claude Code.** Claude Code's settings `env` block doesn't expand variables, and the tracked file can't hardcode a home directory. The merge step runs the tracked layer through `jq` first, substituting a literal `$HOME` in `env` string values only. The existing `~/.claude/settings.json` and `~/.claude-settings.local.json` layers are never rewritten this way, so a `$HOME` in a user's own hook is left alone.
- **The file must stay POSIX sh.** Both zsh and bash read it, and `BASH_ENV` means it runs for every non-interactive bash Claude Code starts. Plain `export NAME=value` lines only; no zsh-isms, no slow init (`nvm`, `pyenv`), nothing that prints. Also remember everything exported there reaches every subprocess Claude runs.

Key convention: **OS-specific zsh config is layered in, not hardcoded into `zshrc`.** The tracked `zshrc` sources every `*.zsh` file under `~/.zshrc-config/` (populated by `install.sh` per-OS, e.g. `darwin.zsh` from `zshrc.darwin`) and finally sources `~/.zshrc.local` for untracked, machine-specific overrides. When adding OS-specific shell config, add a new `zshrc.<os>` file and wire its install step into `install.sh`, rather than adding conditionals to `zshrc` directly.

Similarly, **Claude Code settings are layered in, not hand-maintained per machine.** Claude Code itself has no `~/.claude/settings.local.json` for user-level settings (that path only means something at project scope), so `install.sh` does the layering with `jq`, rebuilding `~/.claude/settings.json` from three layers that each overwrite the one before:

1. **the existing `~/.claude/settings.json`** — the base. Keys nothing else touches (`model`, `enabledPlugins`, …) survive untouched.
2. **the tracked `claude-settings.json`** — shared defaults, re-applied on *every* run, so changing a default here actually reaches machines that are already set up.
3. **`~/.claude-settings.local.json`** — deliberate per-machine overrides, always wins. It lives in `$HOME` next to `.zshrc.local`, deliberately *not* at `~/.claude/settings.local.json`, since Claude Code doesn't read this file — only `install.sh` does.

**The rule is the same one `~/.zshrc` already follows: don't hand-edit the generated file for anything you want to keep.** Any key managed by `claude-settings.json` gets overwritten on every install; per-machine choices belong in `~/.claude-settings.local.json`.

Three details worth knowing about the merge:

- **Removing a key from `claude-settings.json` doesn't unset it.** It just stops being force-applied — whatever a previous run wrote stays in `~/.claude/settings.json`. Same as content in `~/.zshrc.local` sitting there forever.
- **Arrays are replaced, not merged.** `jq`'s `*` recurses into objects only, so a tracked list-valued key (e.g. `permissions.allow`) would replace the local list wholesale rather than appending to it.
  - **That's why `hooks` stays out of `claude-settings.json`.** iTerm2 writes its own `cc-status` hook into most events of the live file, and a tracked `hooks.PreToolUse` would wipe it on every install.
  - **Instead, `install.sh` upserts its hook after all three layers.** It drops any hook whose command mentions `rm-literal-paths.py`, deletes any group that leaves empty, and appends one `Bash` entry. That makes re-runs idempotent, and a changed entry reaches machines that are already set up.
  - **The command is an absolute path, expanded from `$HOME` at install time.** This matches how `claude-tokens.plist` gets its paths. Claude Code runs shell-form hook commands with `sh -c`, so a literal `$HOME` would work too.
- **`null` in the local file means the literal value `null`**, not "stop applying this default". A `null`-means-unset escape hatch could be added later if a real need shows up.

`~/.claude.json` is a *different* file — Claude Code's own global config (accounts, project list, UI toggles), not settings scoped under `~/.claude/`. It gets the same force-apply treatment via `claude-global-config.json`, but only two layers (existing file, then the tracked one) — no local-override tier exists for it yet, since nothing has needed a per-machine exception so far. Same discipline applies: don't hand-edit a key that file manages, or the next install will clobber it.

**Homebrew's bash is installed for Claude Code's Bash tool, not for people.** `claude-settings.json` sets `env.CLAUDE_CODE_SHELL` to `/opt/homebrew/bin/bash`. There is deliberately no tracked `~/.bashrc`. Claude Code's shell snapshot sources `~/.bashrc` if one exists, but it then exports the `PATH` of the Claude Code process itself, so the tool's environment comes from the terminal Claude Code was launched from. A `~/.bashrc` would add only functions, aliases and non-`PATH` exports. Keep aliases out of one if it's ever added, because Claude Code turns on `expand_aliases`, so an alias like `grep --color=auto` would change its commands' output. On Linux the override path doesn't exist and Claude Code falls back to detecting the login shell (zsh).

## Claude Code token usage → InfluxDB

macOS + `--env personal` only. Two halves in two repos, deliberately:

- **`github.com/gcrevell/claude-token-influx`** (public, cloned to `~/src/claude-token-influx`) — the collector. Walks `~/.claude/projects`, prints influx line protocol, writes nothing and knows no hostnames. Public because it has no network detail or credential in it. Note that home-ansible still ships its **own vendored copy** of this script to the Pi fleet (`shared/roles/telegraf/files/claude_tokens.sh`) rather than consuming this repo; the two are duplicates for now, and a fix to one needs applying to both until home-ansible is switched over.
- **this repo** — `claude-tokens-influx.sh` (wrapper: runs the collector, POSTs the result) and `claude-tokens.plist` (hourly launchd agent, `com.skyler.claude-tokens`).

**All configuration is untracked, in `~/.config/claude-tokens/config.vars`** — `CLAUDE_TOKENS_INFLUX_URL`, `_TOKEN`, `_ORG`, `_BUCKET`, `CLAUDE_TOKENS_HOST`, and the optional `CLAUDE_TOKENS_REPO_DIR`. The wrapper is a **zsh** script specifically so it can `source` that file. This is a dedicated file holding nothing but these assignments, deliberately not `~/.zshrc.local`, which is free to carry arbitrary shell logic that has no business running inside a launchd job. None of these get defaults except `CLAUDE_TOKENS_REPO_DIR` (`~/src/claude-token-influx`): this repo is public, so any default for the rest would commit a hostname or bucket name, and a wrong `CLAUDE_TOKENS_HOST` silently fragments the InfluxDB series rather than failing.

Constraints to preserve when touching any of this:

- **Counts only.** The collector reads transcripts containing every prompt and tool result on the machine and emits seven integers plus three tags. Any change that carries a transcript-derived *string* into a field is a data leak into a database with no read-side access control.
- **`--fail-with-body` on the curl is load-bearing.** `curl` exits 0 on a 401. Drop that flag and a revoked token makes every run report success while writing nothing.
- **No state, no retry, by design.** Full history every run; there is no cursor to get wrong, and a failed run is just a gap until the next one. Don't add a last-success file without also revisiting that reasoning.
- **The wrapper owns its log** (`~/Library/Logs/claude-tokens-influx.log`, trimmed to 500 lines). The plist points launchd's own streams at `/dev/null` — pointing them at a file instead would give an unrotated file *and* hold it open while the wrapper rewrites it.
- **Zero collector output is an error here**, though it's a legitimate result in general. On this laptop it means something broke, so the wrapper refuses to POST an empty body.
- **Don't enable this alongside home-ansible's telegraf collector on one host.** Both write the same measurement, and writes are idempotent on the tag set, so they'd clobber rather than sum.
