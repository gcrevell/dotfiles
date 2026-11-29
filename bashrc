# ~/.bashrc — managed by dotfiles repo
# zsh is the interactive shell; this gives bash, which Claude Code's Bash tool
# runs in, the same environment. No aliases: Claude Code expands them in its
# commands. Local machine-specific overrides live in ~/.bashrc.local.

eval "$(/opt/homebrew/bin/brew shellenv)"

export EDITOR="vim"
export VISUAL="$EDITOR"
export LANG="en_US.UTF-8"

export PATH="$HOME/.bin:$HOME/.local/bin:$PATH"

[[ -f "$HOME/.bashrc.local" ]] && source "$HOME/.bashrc.local"
