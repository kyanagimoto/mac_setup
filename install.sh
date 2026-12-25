#!/usr/bin/env bash
set -euo pipefail

echo "=== mac_setup: Homebrew + Brewfile + Colima + zsh installer ==="

# Install Homebrew if missing
if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew not found. Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # Load Homebrew environment for current shell (works on Apple Silicon and Intel)
  if [[ -d /opt/homebrew/bin ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    # On some older systems brew may be under /usr/local
    if [[ -x "/usr/local/bin/brew" ]]; then
      eval "$(/usr/local/bin/brew shellenv)" || true
    fi
  fi
fi

echo "Updating Homebrew..."
brew update || true

# Ensure brew-bundle is available
if ! brew help bundle >/dev/null 2>&1; then
  echo "Installing brew-bundle (part of homebrew/bundle)..."
  brew tap homebrew/bundle || true
fi

if [[ -f Brewfile ]]; then
  echo "Installing packages from Brewfile..."
  brew bundle --file=Brewfile || {
    echo "brew bundle reported errors. You can retry manually with 'brew bundle --file=Brewfile'"
    exit 1
  }
else
  echo "No Brewfile found in repo root. Skipping brew bundle."
fi

echo "Running brew cleanup..."
brew cleanup || true

# ============================================================================
# Setup Colima configuration and auto-start
# ============================================================================

echo ""
echo "=== Setting up Colima ==="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLIMA_CONFIG_SOURCE="${SCRIPT_DIR}/colima.yaml"

# Colima reads the defaults for new instances from its template file. Ask colima
# for the path so this keeps working if the layout changes between versions.
COLIMA_CONFIG="$(colima template --print 2>/dev/null || true)"
if [[ -z "${COLIMA_CONFIG}" ]]; then
  COLIMA_CONFIG="${HOME}/.colima/_templates/default.yaml"
fi

mkdir -p "$(dirname "${COLIMA_CONFIG}")"

# Copy colima config if present in the repo
if [[ -f "${COLIMA_CONFIG_SOURCE}" ]]; then
  if [[ -f "${COLIMA_CONFIG}" ]]; then
    BACKUP_FILE="${COLIMA_CONFIG}.backup.$(date +%Y%m%d_%H%M%S)"
    echo "Backing up existing colima template to ${BACKUP_FILE}..."
    cp "${COLIMA_CONFIG}" "${BACKUP_FILE}"
  fi
  echo "Copying colima configuration to ${COLIMA_CONFIG}..."
  cp "${COLIMA_CONFIG_SOURCE}" "${COLIMA_CONFIG}"
  echo "[OK] colima template installed (applies to newly created instances)"
  if colima status &>/dev/null; then
    echo "Note: an instance already exists; it keeps its current settings."
    echo "      To apply this config: 'colima delete && colima start' (destroys VM data)"
    echo "      or adjust the live instance with 'colima start --edit'."
  fi
else
  echo "Warning: colima.yaml not found in repo root. Using default colima configuration."
fi

# Setup LaunchAgent for auto-start on macOS boot
LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
mkdir -p "${LAUNCH_AGENTS_DIR}"

PLIST_FILE="${LAUNCH_AGENTS_DIR}/com.mac-setup.colima.plist"

cat > "${PLIST_FILE}" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.mac-setup.colima</string>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>
    <key>ProgramArguments</key>
    <array>
        <string>sh</string>
        <string>-c</string>
        <string>sleep 10 &amp;&amp; (colima status --profile default &gt;/dev/null 2&gt;&amp;1 || colima start --profile default)</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>StandardErrorPath</key>
    <string>${HOME}/Library/Logs/colima.log</string>
    <key>StandardOutPath</key>
    <string>${HOME}/Library/Logs/colima.log</string>
</dict>
</plist>
PLIST

echo "Created LaunchAgent at ${PLIST_FILE}"
echo "Colima will auto-start on next macOS boot"

# Reload the LaunchAgent
launchctl bootout "gui/$(id -u)/com.mac-setup.colima" 2>/dev/null || launchctl unload "${PLIST_FILE}" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "${PLIST_FILE}" 2>/dev/null || launchctl load "${PLIST_FILE}" 2>/dev/null || {
  echo "Note: LaunchAgent will be loaded on next system restart"
}

# ============================================================================
# Map Caps Lock to Control
# ============================================================================

echo ""
echo "=== Setting up keyboard mapping ==="

KEYBOARD_AGENT_SOURCE="${SCRIPT_DIR}/keyboard/com.mac-setup.keyboard.plist"
KEYBOARD_AGENT_FILE="${LAUNCH_AGENTS_DIR}/com.mac-setup.keyboard.plist"

if command -v hidutil >/dev/null 2>&1 && [[ -f "${KEYBOARD_AGENT_SOURCE}" ]]; then
  if [[ -f "${KEYBOARD_AGENT_FILE}" ]]; then
    BACKUP_FILE="${KEYBOARD_AGENT_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
    echo "Backing up existing keyboard LaunchAgent to ${BACKUP_FILE}..."
    cp "${KEYBOARD_AGENT_FILE}" "${BACKUP_FILE}"
  fi

  echo "Copying keyboard LaunchAgent to ${KEYBOARD_AGENT_FILE}..."
  cp "${KEYBOARD_AGENT_SOURCE}" "${KEYBOARD_AGENT_FILE}"
  launchctl bootout "gui/$(id -u)/com.mac-setup.keyboard" 2>/dev/null || launchctl unload "${KEYBOARD_AGENT_FILE}" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "${KEYBOARD_AGENT_FILE}" 2>/dev/null || launchctl load "${KEYBOARD_AGENT_FILE}" 2>/dev/null || {
    echo "Note: Keyboard mapping will be applied at the next login"
  }
  echo "[OK] Caps Lock is mapped to Control"
else
  echo "Warning: hidutil or keyboard LaunchAgent source not found. Skipping keyboard mapping."
fi

# ============================================================================
# Setup zsh configuration
# ============================================================================

echo ""
echo "=== Setting up zsh configuration ==="

ZSHRC_FILE="${HOME}/.zshrc"
ZSHRC_SOURCE="${SCRIPT_DIR}/.zshrc"

# Backup existing .zshrc if it exists
if [[ -f "${ZSHRC_FILE}" ]]; then
  BACKUP_FILE="${ZSHRC_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
  echo "Backing up existing .zshrc to ${BACKUP_FILE}..."
  cp "${ZSHRC_FILE}" "${BACKUP_FILE}"
fi

# Copy new .zshrc from repo
if [[ -f "${ZSHRC_SOURCE}" ]]; then
  echo "Copying zsh configuration to ${ZSHRC_FILE}..."
  cp "${ZSHRC_SOURCE}" "${ZSHRC_FILE}"
  chmod 644 "${ZSHRC_FILE}"
  echo "[OK] zsh configuration installed"
else
  echo "Warning: .zshrc not found in repo root. Skipping zsh configuration."
fi

# ============================================================================
# Setup VS Code extensions and settings
# ============================================================================

echo ""
echo "=== Setting up VS Code ==="

if command -v code &> /dev/null; then
  while IFS= read -r extension; do
    [[ -n "${extension}" ]] && code --install-extension "${extension}" --force
  done < <(sed -n '/"recommendations"[[:space:]]*:/,/]/s/^[[:space:]]*"\([^"]*\)"[,[:space:]]*$/\1/p' "${SCRIPT_DIR}/.vscode/extensions.json")
  echo "[OK] VS Code extensions installed"
else
  echo "Warning: VS Code CLI (code) not found. Skipping extension installation."
  echo "Install VS Code first, then run: ./install.sh"
fi

# ============================================================================
# Setup Continue configuration
# ============================================================================

echo ""
echo "=== Setting up Continue configuration ==="

CONTINUE_CONFIG_DIR="${HOME}/.continue"
CONTINUE_CONFIG_FILE="${CONTINUE_CONFIG_DIR}/config.yaml"
CONTINUE_CONFIG_SOURCE="${SCRIPT_DIR}/continue/continue.config.yaml"

if [[ -f "${CONTINUE_CONFIG_SOURCE}" ]]; then
  mkdir -p "${CONTINUE_CONFIG_DIR}"

  if [[ -f "${CONTINUE_CONFIG_FILE}" ]]; then
    BACKUP_FILE="${CONTINUE_CONFIG_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
    echo "Backing up existing Continue config to ${BACKUP_FILE}..."
    cp "${CONTINUE_CONFIG_FILE}" "${BACKUP_FILE}"
  fi

  echo "Copying Continue configuration to ${CONTINUE_CONFIG_FILE}..."
  cp "${CONTINUE_CONFIG_SOURCE}" "${CONTINUE_CONFIG_FILE}"
  echo "[OK] Continue configuration installed"
else
  echo "Warning: continue/continue.config.yaml not found in repo root. Skipping Continue configuration."
fi

# ============================================================================
# Setup AI CLI tools (Claude Code, GitHub Copilot CLI, Gemini CLI)
# ============================================================================

echo ""
echo "=== Setting up AI CLI tools ==="

# Ask a yes/no question. $2 is the default answer (y or n).
# Non-interactive runs answer "no" so nothing is installed or changed unattended.
ask_yes_no() {
  local prompt="$1" default="$2" reply hint="[y/N]"
  [[ "${default}" == "y" ]] && hint="[Y/n]"
  [[ -t 0 ]] || return 1
  read -r -p "${prompt} ${hint} " reply || reply=""
  reply="${reply:-${default}}"
  [[ "${reply}" =~ ^[Yy] ]]
}

if [[ ! -t 0 ]]; then
  echo "Non-interactive shell detected. Skipping prompts for AI CLI install/sign-in."
  echo "Re-run ./install.sh from a terminal to be guided through them."
fi

# --- Claude Code ---
echo "--- Claude Code ---"
if ! command -v claude >/dev/null 2>&1; then
  if ask_yes_no "Claude Code is not installed. Install it with Homebrew?" y; then
    brew install --cask claude-code || echo "Warning: Failed to install Claude Code."
  fi
fi
if command -v claude >/dev/null 2>&1; then
  if claude auth status 2>/dev/null | grep -q '"loggedIn": *true'; then
    echo "[OK] Claude Code is already signed in."
    if ask_yes_no "Sign in again?" n; then
      claude auth login || true
    fi
  elif ask_yes_no "Claude Code is not signed in. Sign in now?" y; then
    claude auth login || true
  else
    echo "Claude Code is not signed in. Run 'claude auth login' later."
  fi
else
  echo "Claude Code is not installed. Skipping."
fi

# --- GitHub Copilot CLI ---
echo "--- GitHub Copilot CLI ---"
if command -v copilot >/dev/null 2>&1; then
  if [[ -f "${HOME}/.copilot/config.json" ]] && tr -d '[:space:]' < "${HOME}/.copilot/config.json" | grep -q '"loggedInUsers":\[{'; then
    echo "[OK] Copilot CLI is already signed in."
    if ask_yes_no "Sign in again?" n; then
      copilot login || true
    fi
  elif ask_yes_no "Copilot CLI is not signed in. Sign in now?" y; then
    copilot login || true
  else
    echo "Copilot CLI is not signed in. Run 'copilot login' later."
  fi
else
  echo "Copilot CLI is not installed. Skipping."
fi

# --- Gemini CLI (Vertex AI) ---
# The project ID is taken from the local environment and never stored in this repo.
echo "--- Gemini CLI (Vertex AI) ---"
GEMINI_DIR="${HOME}/.gemini"
GEMINI_ENV_FILE="${GEMINI_DIR}/.env"
GEMINI_SETTINGS_FILE="${GEMINI_DIR}/settings.json"

if command -v gemini >/dev/null 2>&1; then
  mkdir -p "${GEMINI_DIR}"

  if [[ ! -f "${GEMINI_SETTINGS_FILE}" ]]; then
    cat > "${GEMINI_SETTINGS_FILE}" <<'JSON'
{
  "security": {
    "auth": {
      "selectedType": "vertex-ai"
    }
  }
}
JSON
    echo "[OK] Created ${GEMINI_SETTINGS_FILE} (auth: vertex-ai)"
  else
    echo "${GEMINI_SETTINGS_FILE} already exists. Keeping it."
  fi

  GEMINI_CONFIGURE=false
  GEMINI_CUR_PROJECT=""
  GEMINI_CUR_LOCATION=""
  if [[ -f "${GEMINI_ENV_FILE}" ]]; then
    GEMINI_CUR_PROJECT="$(sed -n 's/^GOOGLE_CLOUD_PROJECT=//p' "${GEMINI_ENV_FILE}")"
    GEMINI_CUR_LOCATION="$(sed -n 's/^GOOGLE_CLOUD_LOCATION=//p' "${GEMINI_ENV_FILE}")"
    echo "[OK] ${GEMINI_ENV_FILE} exists (project: ${GEMINI_CUR_PROJECT:-unset}, location: ${GEMINI_CUR_LOCATION:-unset})"
    if ask_yes_no "Update project/location?" n; then
      GEMINI_CONFIGURE=true
    fi
  else
    GEMINI_CONFIGURE=true
  fi

  if [[ "${GEMINI_CONFIGURE}" == true ]]; then
    GEMINI_PROJECT="${GOOGLE_CLOUD_PROJECT:-${GEMINI_CUR_PROJECT}}"
    if [[ -z "${GEMINI_PROJECT}" ]] && command -v gcloud >/dev/null 2>&1; then
      GEMINI_PROJECT="$(gcloud config get-value project 2>/dev/null || true)"
    fi
    GEMINI_LOCATION="${GOOGLE_CLOUD_LOCATION:-${GEMINI_CUR_LOCATION:-global}}"

    if [[ -t 0 ]]; then
      while :; do
        read -r -p "Google Cloud project ID [${GEMINI_PROJECT}]: " GEMINI_INPUT || GEMINI_INPUT=""
        GEMINI_PROJECT="${GEMINI_INPUT:-${GEMINI_PROJECT}}"
        [[ -n "${GEMINI_PROJECT}" ]] && break
        echo "Project ID is required."
      done
      read -r -p "Vertex AI location [${GEMINI_LOCATION}]: " GEMINI_INPUT || GEMINI_INPUT=""
      GEMINI_LOCATION="${GEMINI_INPUT:-${GEMINI_LOCATION}}"
    fi

    if [[ -n "${GEMINI_PROJECT}" ]]; then
      if [[ -f "${GEMINI_ENV_FILE}" ]]; then
        cp "${GEMINI_ENV_FILE}" "${GEMINI_ENV_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
      fi
      printf 'GOOGLE_CLOUD_PROJECT=%s\nGOOGLE_CLOUD_LOCATION=%s\n' \
        "${GEMINI_PROJECT}" "${GEMINI_LOCATION}" > "${GEMINI_ENV_FILE}"
      chmod 600 "${GEMINI_ENV_FILE}"
      echo "[OK] Wrote ${GEMINI_ENV_FILE}"
    else
      echo "Warning: No Google Cloud project given. Set GOOGLE_CLOUD_PROJECT or run 'gcloud config set project <id>', then re-run."
    fi
  fi

  # Vertex AI authenticates with Application Default Credentials
  GCLOUD_ADC_FILE="${HOME}/.config/gcloud/application_default_credentials.json"
  if command -v gcloud >/dev/null 2>&1; then
    if [[ -f "${GCLOUD_ADC_FILE}" ]]; then
      echo "[OK] Google Cloud application default credentials found."
      if ask_yes_no "Sign in again?" n; then
        gcloud auth application-default login || true
      fi
    elif ask_yes_no "Google Cloud credentials not found. Sign in now?" y; then
      gcloud auth application-default login || true
    fi
  else
    echo "Warning: gcloud not found. Install it (cask gcloud-cli) to use Vertex AI."
  fi

  # Optional: API key kept in the Keychain (loaded by .zshrc), not needed for Vertex AI
  GEMINI_KEYCHAIN_USER="${USER:-$(id -un)}"
  if security find-generic-password -a "${GEMINI_KEYCHAIN_USER}" -s GEMINI_API_KEY >/dev/null 2>&1; then
    echo "[OK] GEMINI_API_KEY is stored in the Keychain."
    if ask_yes_no "Replace it?" n; then
      security add-generic-password -U -a "${GEMINI_KEYCHAIN_USER}" -s GEMINI_API_KEY -w || true
    fi
  elif ask_yes_no "Store a GEMINI_API_KEY in the Keychain (optional)?" n; then
    security add-generic-password -U -a "${GEMINI_KEYCHAIN_USER}" -s GEMINI_API_KEY -w || true
  fi
else
  echo "Gemini CLI is not installed. Skipping."
fi

# ============================================================================
# Setup Neovim / Vim configuration
# ============================================================================

echo ""
echo "=== Setting up Neovim / Vim ==="

# Install neovim, fzf, ripgrep via Homebrew if missing
for pkg in neovim fzf ripgrep; do
  if ! brew list "${pkg}" &>/dev/null; then
    echo "Installing ${pkg}..."
    brew install "${pkg}"
  else
    echo "[OK] ${pkg} already installed"
  fi
done

# Install fzf shell key bindings/fuzzy completion (non-destructive, no rc edits)
FZF_PREFIX="$(brew --prefix fzf 2>/dev/null || true)"
if [[ -n "${FZF_PREFIX}" && -x "${FZF_PREFIX}/install" ]]; then
  "${FZF_PREFIX}/install" --key-bindings --completion --no-update-rc --no-bash --no-fish || true
fi

VIMRC_SOURCE="${SCRIPT_DIR}/vim/vimrc"

if [[ -f "${VIMRC_SOURCE}" ]]; then
  # --- Vim ---
  echo "Configuring Vim (~/.vimrc)..."
  if [[ -f "${HOME}/.vimrc" ]]; then
    cp "${HOME}/.vimrc" "${HOME}/.vimrc.backup.$(date +%Y%m%d_%H%M%S)"
  fi
  cp "${VIMRC_SOURCE}" "${HOME}/.vimrc"

  # --- Neovim ---
  echo "Configuring Neovim (~/.config/nvim/init.vim)..."
  NVIM_CONFIG_DIR="${HOME}/.config/nvim"
  mkdir -p "${NVIM_CONFIG_DIR}"
  if [[ -f "${NVIM_CONFIG_DIR}/init.vim" ]]; then
    cp "${NVIM_CONFIG_DIR}/init.vim" "${NVIM_CONFIG_DIR}/init.vim.backup.$(date +%Y%m%d_%H%M%S)"
  fi
  cp "${VIMRC_SOURCE}" "${NVIM_CONFIG_DIR}/init.vim"

  # --- vim-plug (plugin manager) for Vim ---
  VIM_PLUG_FILE="${HOME}/.vim/autoload/plug.vim"
  if [[ ! -f "${VIM_PLUG_FILE}" ]]; then
    echo "Installing vim-plug for Vim..."
    curl -fLo "${VIM_PLUG_FILE}" --create-dirs \
      https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
  else
    echo "[OK] vim-plug for Vim already installed"
  fi

  # --- vim-plug (plugin manager) for Neovim ---
  NVIM_DATA_DIR="$(nvim --headless -c 'echo stdpath("data")' -c 'quit' 2>&1 | tail -1)"
  NVIM_PLUG_FILE="${NVIM_DATA_DIR}/site/autoload/plug.vim"
  if [[ ! -f "${NVIM_PLUG_FILE}" ]]; then
    echo "Installing vim-plug for Neovim..."
    curl -fLo "${NVIM_PLUG_FILE}" --create-dirs \
      https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
  else
    echo "[OK] vim-plug for Neovim already installed"
  fi

  # --- Install plugins headlessly ---
  echo "Installing Vim plugins (this may take a minute)..."
  vim +PlugInstall +qall &>/dev/null || echo "Warning: Vim plugin install reported an issue. Run ':PlugInstall' manually in Vim."

  echo "Installing Neovim plugins (this may take a minute)..."
  nvim --headless +PlugInstall +qall &>/dev/null || echo "Warning: Neovim plugin install reported an issue. Run ':PlugInstall' manually in Neovim."

  echo "[OK] Vim/Neovim configuration installed"
else
  echo "Warning: vim/vimrc not found in repo root. Skipping Vim/Neovim configuration."
fi

# ============================================================================
# Install optional tools
# ============================================================================

echo ""
echo "=== Installing optional tools ==="

# Verify mise (Polyglot Runtime Manager)
if command -v mise &> /dev/null; then
  echo "[OK] mise already installed"
else
  echo "Note: mise will be installed via brew bundle"
fi

# ============================================================================
# Final Summary
# ============================================================================

cat <<'NOTE'

[COMPLETE] Installation complete!

=== What was installed ===
- Homebrew packages (from Brewfile)
- Colima with k3s (auto-starts on boot)
- Comprehensive zsh configuration with:
  * Homebrew environment setup
  * kubectl completion & Kubernetes aliases
  * Docker & Colima aliases
  * Git aliases & shortcuts
  * Custom prompt with git branch + kubectl context
  * mise (Polyglot Runtime Manager for Node, Ruby, Python, etc.)
  * GitHub Copilot CLI
  * Useful functions (dockerclean, kctx, kgetlogs, etc.)
- Neovim + Vim with a shared config (~/.vimrc, ~/.config/nvim/init.vim)
  * vim-plug plugin manager (auto-installed for both Vim & Neovim)
  * gruvbox theme + vim-airline status line
  * NERDTree, fzf.vim, ripgrep integration
  * vim-fugitive, vim-gitgutter (Git integration)
  * vim-surround, vim-commentary, auto-pairs, indentLine
  * coc.nvim (autocompletion / LSP, uses your installed Node.js)
- Continue extension configuration (~/.continue/config.yaml)
- Guided setup for AI CLIs (Claude Code, Copilot CLI, Gemini CLI): install and
  sign-in are offered interactively; already-configured items ask before updating.
  Gemini uses Vertex AI (~/.gemini/settings.json, ~/.gemini/.env; project ID
  entered or taken from your local gcloud config)

=== Next Steps ===
1. Reload your shell:
   source ~/.zshrc

2. Manage language versions with mise (optional):
   mise use -g node@lts
   mise use -g ruby@latest
   mise ls

3. Check installed tools:
   brew list
  ollama --version
   kubectl version --client
   colima status
  copilot --version
  code --list-extensions

=== Useful Commands ===
Colima:
  colima start        # Start Colima
  colima stop         # Stop Colima
  colima status       # Check status
  colima-start        # Alias for colima start

mise:
  mise ls             # List installed tools and versions
  mise use -g <tool>@<ver> # Set global tool version (e.g. node@lts, ruby@latest)
  mise current        # Show currently active versions

uv (Python):
  uv venv             # Create a virtual environment (.venv)
  uv pip install <pkg> # Fast package installation
  uv run <cmd>        # Run command within environment
  uvx <tool>          # Run standalone tool (e.g. uvx ruff check)


Kubernetes:
  k get pods          # List pods
  k get svc           # List services
  kctx                # Show current context
  kctx <name>         # Switch context

Docker:
  d ps                # List containers
  d images            # List images
  dockerclean         # Clean up Docker

GitHub Copilot CLI:
  copilot             # Start Copilot in the current directory
  /login              # Authenticate on first launch (run inside Copilot)

VS Code:
  code --list-extensions  # List installed extensions
  Tokyo Night             # Dark theme with Material Icon Theme
  GitLens / Error Lens    # Git history and inline diagnostics
  Continue                # Continue extension with Ollama

Vim / Neovim:
  vim                  # Launch Vim with the new config
  nvim                 # Launch Neovim with the same config
  :PlugInstall         # (Re)install plugins manually if needed
  :PlugUpdate          # Update plugins
  <Space>e             # Toggle NERDTree file explorer
  <Space>f             # Fuzzy find files (fzf)
  <Space>g             # Fuzzy search text in project (ripgrep)

fzf (Shell):
  Ctrl+r               # Fuzzy search command history
  Ctrl+t               # Fuzzy find and insert file path
  Alt+c                # Fuzzy find directory and cd

=== Notes ===
- Your old .zshrc was backed up (if it existed)
- Your old .vimrc / nvim init.vim were backed up (if they existed)
- Your old ~/.continue/config.yaml was backed up (if it existed)
- Colima will auto-start on macOS boot
- Colima logs: tail -f ~/Library/Logs/colima.log
- LaunchAgent status: launchctl list | grep colima
- Caps Lock maps to Control at login (all keyboards)
- VS Code settings and extensions are managed in .vscode/

Enjoy your development setup!

NOTE
