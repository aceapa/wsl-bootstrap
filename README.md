# wsl-bootstrap

A portable Bash script (`install-tools.sh`) for **Ubuntu** (native or WSL) that installs and updates CLI packages from a plain-text list, along with `zsh`, `zimfw`, `fd`, `pip`, `uv`, and the latest **Neovim** release tarball with your personal Neovim configuration.

## Target Environment
- **Ubuntu** (native Linux or WSL)
- Requires `sudo` access and an internet connection
- Supports `x86_64` and `arm64`/`aarch64` for the Neovim release tarball

## What It Does
- Parses `packages.txt` (ignores `#` comments, blank lines, and Windows CRLF line endings)
- Runs `apt-get update`, optional `apt-get upgrade`, and installs missing packages from `packages.txt` plus baseline tools (`zsh`, `curl`, `git`, `unzip`, `ripgrep`, `fd-find`, `build-essential`, `python3-pip`)
- Optionally prunes packages removed from `packages.txt` (tracks state in `~/.local/state/wsl-bootstrap/installed-packages.txt`)
- Symlinks Ubuntu's `fdfind` binary to `~/.local/bin/fd`
- Installs or updates `uv` via Astral's official installer
- Adds `skip_global_compinit=1` to `~/.zshenv` (Ubuntu workaround for `zimfw`)
- Installs or updates `zimfw` and its modules
- Clones or fast-forward pulls `https://github.com/aceapa/zsh-config.git` into `~/.config/zsh` (backing up a pre-existing non-repository destination); on first install, backs up an existing `~/.zshrc` and links the config's `zshrc/.zshrc.local` as `~/.zshrc`
- Installs or updates the latest official Neovim release tarball into `/opt/nvim` (linked to `/usr/local/bin/nvim`) and removes conflicting `apt` Neovim packages
- Clones or fast-forward pulls `https://github.com/aceapa/nvim.config.git` into `~/.config/nvim`
- Sets `zsh` as your default shell

## Quick Start

1. Clone the repository:

   ```bash
   git clone [https://github.com/aceapa/wsl-bootstrap.git](https://github.com/aceapa/wsl-bootstrap.git)
   cd wsl-bootstrap
   ```

2. Edit `packages.txt` with any extra Ubuntu `apt` packages you want:

   ```text
   # Core tools
   tmux
   jq
   htop
   ```

3. Run the installer / updater (make it executable first if needed):

   ```bash
   chmod +x install-tools.sh
   ./install-tools.sh
   ```

   You can also pass a custom package list file:

   ```bash
   ./install-tools.sh path/to/packages.txt
   ```

4. Restart your terminal or switch into `zsh`:

   ```bash
   exec zsh
   ```

## Common Usage Examples

| Goal | Command |
| :--- | :--- |
| Full install or update | `./install-tools.sh` |
| Fast package sync only (skip apt upgrade & repo updates) | `UPGRADE_APT=0 UPDATE_REPOS=0 UPDATE_NVIM=0 UPDATE_UV=0 ./install-tools.sh` |
| Remove packages deleted from `packages.txt` | `PRUNE_REMOVED=1 ./install-tools.sh` |
| Skip Neovim installation/updates | `INSTALL_NVIM=0 ./install-tools.sh` |
| Skip `zimfw` installation/updates | `INSTALL_ZIM=0 ./install-tools.sh` |
| Skip Zsh config installation/updates | `INSTALL_ZSH_CONFIG=0 ./install-tools.sh` |

## Configuration Flags (Environment Variables)

All flags default to `1` (enabled) except `PRUNE_REMOVED` (`0`):

- `INSTALL_ZIM` — Install/update `zimfw`
- `INSTALL_FZF` — Install/update `fzf`
- `INSTALL_ZSH_CONFIG` — Install/update the Zsh configuration and set up `~/.zshrc`
- `INSTALL_NVIM` — Install/update Neovim tarball and clone/pull Neovim config
- `ZSH_CONFIG_HOME` — Destination for the Zsh configuration (default: `~/.config/zsh`)
- `UPDATE_NVIM` — Re-download the latest Neovim tarball on re-runs
- `INSTALL_PIP` — Install `python3-pip`
- `INSTALL_UV` — Install/update `uv`
- `UPDATE_UV` — Run `uv self update` on re-runs
- `UPGRADE_APT` — Run `apt-get upgrade -y`
- `UPDATE_REPOS` — Update `zimfw` modules and pull the fzf, Zsh, and Neovim config repositories
- `PRUNE_REMOVED` — Uninstall packages previously installed via `packages.txt` that are no longer listed
