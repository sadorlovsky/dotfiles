#!/bin/bash
# Install the Homebrew packages these dotfiles depend on.
# chezmoi run_onchange_ script: re-runs automatically whenever the package list
# below changes (the list is part of this file's contents, which chezmoi hashes).
set -eu

if ! command -v brew >/dev/null 2>&1; then
    echo "Homebrew not found — install it first (https://brew.sh), then run 'chezmoi apply'." >&2
    exit 0
fi

# Homebrew has a single owner. On a second account of a shared Mac (e.g. a work
# profile) installing would fail on permissions; the owner's run already put
# binaries, apps (/Applications) and fonts (/Library/Fonts) where every account
# sees them. So skip here — package changes get applied from the owner account.
# (Owner, not writability: the prefix is group-writable by every admin account.)
brew_owner="$(stat -f %Su "$(brew --prefix)")"
if [ "$brew_owner" != "$(id -un)" ]; then
    echo "Homebrew belongs to '$brew_owner' — skipping package install for this account." >&2
    exit 0
fi

# zsh-ai ships from a third-party tap. Homebrew 6+ refuses to load formulae
# from untrusted taps when HOMEBREW_REQUIRE_TAP_TRUST is set, so tap and trust
# it explicitly before the bundle runs.
brew tap matheusml/zsh-ai
brew trust --tap matheusml/zsh-ai

brew bundle --file=/dev/stdin <<'BREWFILE'
# Shell tools
brew "starship"
brew "zoxide"
brew "atuin"              # SQLite-backed shell history + fuzzy Ctrl-R search
brew "fzf"
brew "fd"
brew "ripgrep"            # rg
brew "eza"
brew "bat"
brew "chafa"             # terminal image previews (fzf CTRL-T on images)
brew "hexyl"             # hex preview of binaries (fzf CTRL-T on non-text)
brew "git-delta"          # syntax-highlighting pager for git diffs (theme via $BAT_THEME)
brew "vivid"
brew "jq"
brew "helix"              # $EDITOR (hx)
brew "chezmoi"
brew "age"                # decrypts encrypted_ source files (e.g. ~/.ssh/config)
brew "mise"
brew "uv"                 # Python runtimes + `uv tool install` shims in ~/.local/bin
brew "gh"                 # GitHub CLI
brew "mactop"             # Apple Silicon top: CPU/GPU/power/temps/fans, sudoless
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "zsh-history-substring-search"

# zsh-ai — natural-language command generation (from matheusml/zsh-ai tap,
# tapped and trusted above)
brew "matheusml/zsh-ai/zsh-ai"

# Terminal
cask "wezterm@nightly"

# Secrets — 1Password app + CLI back the age key and secrets.zsh templates
cask "1password"
cask "1password-cli"

# Apps
cask "raycast"            # launcher / clipboard history; replaces Spotlight
cask "swiftbar"           # menu bar plugins in ~/.config/swiftbar (dotfiles-status)

# AI
cask "claude"             # Claude desktop app
cask "claude-code"        # Claude Code CLI (update with `brew upgrade`)
cask "codex"              # OpenAI Codex CLI
cask "chatgpt"            # ChatGPT desktop app

# Fonts — Fairfax Hax (bundled in the Fairfax family) is the WezTerm UI font;
# JetBrains Mono is the WezTerm text font. Installed system-wide into
# /Library/Fonts (not the default ~/Library/Fonts) so every account on the Mac
# gets them, not only the Homebrew owner.
cask "font-fairfax", args: { fontdir: "/Library/Fonts" }
cask "font-jetbrains-mono", args: { fontdir: "/Library/Fonts" }
BREWFILE
