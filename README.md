# 8tomat8's Dotfiles

Managed with [chezmoi](https://www.chezmoi.io/).

## Bootstrap

```sh
sh -c "$(curl -fsLS get.chezmoi.io)" -- init --apply 8tomat8/dotfiles
```

## What's included

This repository contains configuration for:

- **Shell**: zsh (with oh-my-zsh and plugins)
- **Terminal**: ghostty with herdr (and its local `equalize-splits` plugin) on macOS and Linux; Rex as its own app on macOS (`~/.config/rex`). `crew` works in both herdr and Rex
- **Git**: git configuration and global ignore
- **Editor**: neovim (AstroNvim), Zed (keymaps and tasks), IdeaVim
- **AI Tools**: oh-my-pi (`~/.omp/agent`: config, agents, commands, skills, extensions), shared agent skills (`~/.agents/skills`)
- **CLI Tools**: btop, television, pgcli, lsd, lspmux, tuicr
- **Version Management**: asdf plugin bootstrap (no global `.tool-versions` tracked)
- **Package Management**: Homebrew (Brewfile)

## What's NOT included (Secrets)

The following files are ignored and must be set up manually:

- `~/.npmrc` — npm auth token
- `~/.sentryclirc` — sentry auth token
- `~/.config/gh/hosts.yml` — GitHub auth (run `gh auth login`)
- `~/.config/zed/settings.json` — Zed settings with API keys
- `~/.zsh_secrets` — local-only env secrets (e.g. `HINDSIGHT_API_URL`, `HINDSIGHT_API_TOKEN` for oh-my-pi memory); sourced by `~/.zshrc` if present, `chmod 600`

## Cross-platform notes

- **macOS**: Fully supported and tested.
  - AeroSpace leaves an empty tile when an app hides its window on close. `aerospace-ghost-gc` removes it; `chezmoi apply` builds it with `swiftc` from `~/.local/bin/aerospace-ghost-gc.swift`.
- **Linux**: CachyOS/Arch with KDE Plasma. System packages are not installed by chezmoi; see below.
  - AeroSpace is ported to KWin: `~/.local/share/kwin/scripts/aerospace-port` (workspaces, monitors, routing) plus the Krohnkite tiling script. Same `ctrl-cmd` shortcuts, with `cmd` = Super; resizing is `ctrl-cmd-alt-hjkl` instead of a resize mode.
  - lspmux runs as a systemd user service.
  - The panel shows workspace numbers with app icons (`~/.local/share/plasma/plasmoids/dotfiles.workspaces`). Super+Space opens the launcher, Alt+Space switches between English and Russian.
  - Super acts as Cmd: keyd turns Super+C/V/... into Ctrl+... except in terminals and Zed (`.chezmoiscripts/run_onchange_after_21-mac-keys.sh.tmpl`, applied with sudo).
  - Before updating a machine set up earlier, finish its open crew runs: their state moves from `~/.omp/crewit` to `~/.omp/herdr/crewit`.
  - Ghostty opens into herdr, which answers to the default shortcuts of Rex for Mac (`cmd` = Super) until Rex has a Linux app.

## Manual steps after bootstrap

1. Import GPG keys.
2. Set up SSH keys.
3. Copy secret files from backup (see list above).
4. Name this machine's key from `.chezmoidata/signing_keys.yaml` as `signing_key` under `[data]` in `~/.config/chezmoi/chezmoi.toml` (`chezmoi init` asks for it).
5. Let herdr see the state of omp: `herdr integration install omp`.
6. Register herdr plugins: `herdr plugin link ~/.config/herdr/plugins/local/equalize-splits` and `herdr plugin install plannotator/herdr-annotate`.
7. Install third-party agent skills (not tracked) with `npx skills add <owner/repo>`: `vercel-labs/skills` (find-skills), `github/gh-stack`, `herdrdev/herdr`, `upstash/context7` (context7-mcp).

## Package management

- **macOS**: Uses Homebrew via `Brewfile`.
- **Arch**: before `chezmoi apply`, install rustup from https://rustup.rs, the `herdr` and `asdf` release binaries into `~/.local/bin`, `uv tool install virtualenvwrapper`, and:
  ```sh
  sudo pacman -Syu --needed act aria2 ast-grep aws-cli-v2 bat btop bun chezmoi docker docker-compose fd fswatch fx fzf \
    github-cli htop imagemagick ipython jq just kubectl lazydocker lazygit postgresql-libs mariadb-libs lsd mtr neovim nmap \
    ripgrep pgcli pnpm television thefuck tuicr websocat yubikey-manager go-yq zsh zsh-autosuggestions zsh-syntax-highlighting \
    android-tools ghostty vlc zed paru ttf-jetbrains-mono-nerd noto-fonts-emoji nodejs npm go uv openbsd-netcat \
    wl-clipboard tree-sitter-cli sound-theme-freedesktop keyd python-dbus python-gobject
  paru -S 1password-cli watchman-bin android-studio tidal-hifi-bin kwin-scripts-krohnkite inputactions-kwin inputactions-kwin-alpm-hook
  ```
- **Tools**: cargo, go, and npm tools are installed via bootstrap scripts.

## External dependencies

The following are automatically fetched by chezmoi:
- oh-my-zsh (not on macOS, where it is installed by hand)
- honukai zsh theme
- zsh-history-substring-search
