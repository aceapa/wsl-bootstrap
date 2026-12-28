#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PKG_FILE="${1:-$SCRIPT_DIR/packages.txt}"

INSTALL_ZIM="${INSTALL_ZIM:-1}"
INSTALL_FZF="${INSTALL_FZF:-1}"
INSTALL_NVIM="${INSTALL_NVIM:-1}"
INSTALL_ZSH_CONFIG="${INSTALL_ZSH_CONFIG:-1}"
UPDATE_NVIM="${UPDATE_NVIM:-1}"
INSTALL_PIP="${INSTALL_PIP:-1}"
INSTALL_UV="${INSTALL_UV:-1}"
UPDATE_UV="${UPDATE_UV:-1}"
UPGRADE_APT="${UPGRADE_APT:-1}"
PRUNE_REMOVED="${PRUNE_REMOVED:-0}"
UPDATE_REPOS="${UPDATE_REPOS:-1}"

NVIM_REPO="https://github.com/aceapa/nvim.config.git"
NVIM_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
NVIM_OPT_DIR="/opt/nvim"
NVIM_BIN_LINK="/usr/local/bin/nvim"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wsl-bootstrap"
STATE_FILE="$STATE_DIR/installed-packages.txt"
ZIM_HOME="${ZIM_HOME:-$HOME/.zim}"
FZF_HOME="${FZF_HOME:-$HOME/.fzf}"
ZSH_CONFIG_HOME="${ZSH_CONFIG_HOME:-$HOME/.config/zsh}"
ZSH_CONFIG_REPO="https://github.com/aceapa/zsh-config.git"

if [[ ! -f "$PKG_FILE" ]]; then
  echo "Error: Package file '$PKG_FILE' not found." >&2
  exit 1
fi

# Parse packages.txt (strip CRLF, comments, surrounding whitespace, empty lines)
mapfile -t desired_packages < <(
  tr -d '\r' < "$PKG_FILE" \
    | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
    | grep -v '^$' \
    | sort -u
)

mkdir -p "$STATE_DIR"

# --- Clean up discontinued/unauthorized griffo.io repo files if present ---
sudo rm -f \
  /etc/apt/sources.list.d/deb.griffo.io.list \
  /etc/apt/sources.list.d/debian.griffo.io.list \
  /etc/apt/keyrings/deb.griffo.io.gpg \
  /etc/apt/trusted.gpg.d/debian.griffo.io.gpg

echo "Updating apt index..."
sudo apt-get update

if [[ "$UPGRADE_APT" == "1" ]]; then
  echo "Upgrading existing apt packages..."
  sudo apt-get upgrade -y
fi

# Core baseline packages required by the script
base_packages=(zsh curl git unzip ripgrep fd-find build-essential)
if [[ "$INSTALL_PIP" == "1" ]]; then
  base_packages+=(python3-pip)
fi

# Merge desired packages + baseline (deduplicated)
all_packages=()
if [[ ${#desired_packages[@]} -gt 0 ]]; then
  mapfile -t all_packages < <(
    printf '%s\n' "${desired_packages[@]}" "${base_packages[@]}" | sort -u
  )
else
  all_packages=("${base_packages[@]}")
fi

# Determine which packages are not yet installed
missing_packages=()
for pkg in "${all_packages[@]}"; do
  if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
    missing_packages+=("$pkg")
  fi
done

if [[ ${#missing_packages[@]} -gt 0 ]]; then
  echo "Installing ${#missing_packages[@]} new/missing packages: ${missing_packages[*]}"
  sudo apt-get install -y "${missing_packages[@]}"
else
  echo "All listed apt packages are already installed."
fi

# Optional: remove packages that were previously installed from packages.txt but removed from it
if [[ "$PRUNE_REMOVED" == "1" && -f "$STATE_FILE" ]]; then
  mapfile -t prev_packages < "$STATE_FILE"
  removed_packages=()
  for pkg in "${prev_packages[@]}"; do
    if [[ " ${desired_packages[*]-} " != *" $pkg "* ]]; then
      if [[ " ${base_packages[*]} " != *" $pkg "* ]]; then
        removed_packages+=("$pkg")
      fi
    fi
  done

  if [[ ${#removed_packages[@]} -gt 0 ]]; then
    echo "Removing packages no longer in '$PKG_FILE': ${removed_packages[*]}"
    sudo apt-get remove -y "${removed_packages[@]}"
    sudo apt-get autoremove -y
  fi
fi

# Save current desired list as state for future diffs
printf '%s\n' "${desired_packages[@]}" > "$STATE_FILE"

# --- fd command setup ---
if ! command -v fd >/dev/null 2>&1; then
  if command -v fdfind >/dev/null 2>&1; then
    mkdir -p "$HOME/.local/bin"
    ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
  else
    echo "Warning: neither 'fd' nor 'fdfind' found; install fd via cargo or GitHub releases." >&2
  fi
fi

# --- Python tooling: uv ---
if [[ "$INSTALL_UV" == "1" ]]; then
  if command -v uv >/dev/null 2>&1; then
    if [[ "$UPDATE_UV" == "1" ]]; then
      echo "Updating uv..."
      uv self update || echo "Warning: uv self update failed (check if uv was installed via apt/brew)." >&2
    fi
  else
    echo "Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
  fi
fi

# --- Neovim release tarball (install or update) ---
if [[ "$INSTALL_NVIM" == "1" ]]; then
  # Remove apt neovim packages so /usr/bin/nvim doesn't conflict or shadow
  if dpkg-query -W -f='${Status}' neovim 2>/dev/null | grep -q "install ok installed"; then
    echo "Removing apt neovim package in favor of release tarball..."
    sudo apt-get remove -y neovim neovim-runtime 2>/dev/null || true
  fi

  case "$(uname -m)" in
    x86_64) NVIM_ARCH="x86_64" ;;
    aarch64|arm64) NVIM_ARCH="arm64" ;;
    *)
      echo "Error: Unsupported architecture '$(uname -m)' for Neovim tarball." >&2
      exit 1
      ;;
  esac

  if [[ ! -x "$NVIM_OPT_DIR/bin/nvim" || "$UPDATE_NVIM" == "1" ]]; then
    TMP_TARBALL="$(mktemp /tmp/nvim-linux-XXXXXX.tar.gz)"
    TMP_EXTRACT="$(mktemp -d /tmp/nvim-extract-XXXXXX)"
    trap 'rm -rf "$TMP_TARBALL" "$TMP_EXTRACT"' EXIT

    NVIM_URL="https://github.com/neovim/neovim/releases/latest/download/nvim-linux-${NVIM_ARCH}.tar.gz"
    echo "Downloading Neovim release tarball (${NVIM_ARCH})..."
    curl -fsSL "$NVIM_URL" -o "$TMP_TARBALL"

    tar -C "$TMP_EXTRACT" --strip-components=1 -xzf "$TMP_TARBALL"
    sudo rm -rf "$NVIM_OPT_DIR"
    sudo mkdir -p "$NVIM_OPT_DIR"
    sudo cp -a "$TMP_EXTRACT"/. "$NVIM_OPT_DIR"/
    sudo ln -sf "$NVIM_OPT_DIR/bin/nvim" "$NVIM_BIN_LINK"

    rm -rf "$TMP_TARBALL" "$TMP_EXTRACT"
    trap - EXIT
  fi
fi

# --- Zsh environment workaround for zimfw on Ubuntu ---
ZSENV_FILE="${ZDOTDIR:-$HOME}/.zshenv"
SKIP_COMPINIT_LINE="skip_global_compinit=1"
if [[ -f "$ZSENV_FILE" ]]; then
  if ! grep -Eq '^[[:space:]]*skip_global_compinit=' "$ZSENV_FILE"; then
    printf '\n%s\n' "$SKIP_COMPINIT_LINE" >> "$ZSENV_FILE"
  fi
else
  printf '%s\n' "$SKIP_COMPINIT_LINE" > "$ZSENV_FILE"
fi

# --- zimfw (install or update) ---
if [[ "$INSTALL_ZIM" == "1" ]]; then
  if [[ -f "$ZIM_HOME/zimfw.zsh" ]]; then
    if [[ "$UPDATE_REPOS" == "1" ]]; then
      echo "Updating zimfw and modules..."
      zsh -i -c 'zimfw upgrade && zimfw update' \
        || echo "Warning: zimfw update failed; run 'zimfw update' manually inside zsh." >&2
    fi
  else
    echo "Installing zimfw..."
    curl -fsSL https://raw.githubusercontent.com/zimfw/install/master/install.zsh | zsh
  fi
fi

# --- fzf  (install or update) ---
if [[ "$INSTALL_FZF" == "1" ]]; then
  if [[ -f "$FZF_HOME/install" ]]; then
    if [[ "$UPDATE_REPOS" == "1" ]]; then
      echo "Updating fzf..."
      git -C "$FZF_HOME" pull --ff-only || echo "Warning: local fzf changes prevented fast-forward pull." >&2
      $FZF_HOME/install || echo "Warning: fzf install script failed; run '$FZF_HOME/install' manually inside zsh." >&2
    fi
  else
    echo "Installing fzf..."
    git clone https://github.com/junegunn/fzf.git "$FZF_HOME"
  fi
fi

# --- Neovim GitHub Config (install or update) ---
if [[ "$INSTALL_NVIM" == "1" ]]; then
  mkdir -p "$(dirname "$NVIM_DIR")"
  if [[ -d "$NVIM_DIR/.git" ]]; then
    if [[ "$UPDATE_REPOS" == "1" ]]; then
      echo "Updating Neovim config from $NVIM_REPO..."
      git -C "$NVIM_DIR" pull --ff-only || echo "Warning: local Neovim changes prevented fast-forward pull." >&2
    fi
  else
    if [[ -e "$NVIM_DIR" ]]; then
      BACKUP_DIR="${NVIM_DIR}.bak.$(date +%Y%m%d%H%M%S)"
      echo "Backing up existing $NVIM_DIR to $BACKUP_DIR..."
      mv "$NVIM_DIR" "$BACKUP_DIR"
    fi
    echo "Cloning $NVIM_REPO into $NVIM_DIR..."
    git clone "$NVIM_REPO" "$NVIM_DIR"
  fi
fi
# config ZSH
if [[ "$INSTALL_ZSH_CONFIG" == "1" ]]; then
  if [[ -d "$ZSH_CONFIG_HOME/.git" ]]; then
    if [[ "$UPDATE_REPOS" == "1" ]]; then
      echo "Updating Zsh config from $ZSH_CONFIG_REPO..."
      git -C "$ZSH_CONFIG_HOME" pull --ff-only || echo "Warning: local Zsh config changes prevented fast-forward pull." >&2
    fi
  else
    mkdir -p "$(dirname "$ZSH_CONFIG_HOME")"
    if [[ -e "$ZSH_CONFIG_HOME" || -L "$ZSH_CONFIG_HOME" ]]; then
      BACKUP_DIR="${ZSH_CONFIG_HOME}.bak.$(date +%Y%m%d%H%M%S)"
      echo "Backing up existing Zsh config path to $BACKUP_DIR..."
      mv "$ZSH_CONFIG_HOME" "$BACKUP_DIR"
    fi
    git clone "$ZSH_CONFIG_REPO" "$ZSH_CONFIG_HOME"
  fi
  # create symbolic link for ~/.zshrc if it doesn't exist or is not a symlink
  if [[ ! -L "$HOME/.zshrc" ]]; then
    if [[ -e "$HOME/.zshrc" ]]; then
      BACKUP_ZSHRC="${HOME}/.zshrc.bak.$(date +%Y%m%d%H%M%S)"
      echo "Backing up existing ~/.zshrc to $BACKUP_ZSHRC..."
      mv "$HOME/.zshrc" "$BACKUP_ZSHRC"
    fi
    ln -s "$ZSH_CONFIG_HOME/zshrc/.zshrc.local" "$HOME/.zshrc"
  fi
  # create symbolic link for ~/.zimrc if it doesn't exist or is not a symlink
  if [[ ! -L "$HOME/.zimrc" ]]; then
    if [[ -e "$HOME/.zimrc" ]]; then
      BACKUP_ZIMRC="${HOME}/.zimrc.bak.$(date +%Y%m%d%H%M%S)"
      echo "Backing up existing ~/.zimrc to $BACKUP_ZIMRC..."
      mv "$HOME/.zimrc" "$BACKUP_ZIMRC"
    fi
    [ -f "$ZSH_CONFIG_HOME/zimrc/.zimrc.local" ] && ln -s "$ZSH_CONFIG_HOME/zimrc/.zimrc.local" "$HOME/.zimrc"
  fi
fi
# Default shell check
ZSH_PATH="$(command -v zsh)"
if [[ "${SHELL:-}" != "$ZSH_PATH" ]]; then
  echo "Setting default shell to $ZSH_PATH..."
  if ! sudo chsh -s "$ZSH_PATH" "$USER"; then
    echo "Warning: chsh failed. In WSL, you can also launch 'exec zsh' from ~/.bashrc." >&2
  fi
fi

echo "Update/install complete. Open a new WSL terminal or run: exec zsh"