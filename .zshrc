#!/usr/bin/env bash
# macOS zsh configuration for development

# ============================================================================
# Homebrew Configuration
# ============================================================================

# Apple Silicon & Intel support
if [[ -d /opt/homebrew/bin ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x "/usr/local/bin/brew" ]]; then
  eval "$(/usr/local/bin/brew shellenv)" || true
fi

# ============================================================================
# mise (Polyglot Runtime Manager) Configuration
# ============================================================================

# Polyglot runtime version manager (Node, Python, Ruby, Go, etc.)
if command -v mise &> /dev/null; then
  eval "$(mise activate zsh)"
fi

# ============================================================================
# Kubernetes/kubectl Configuration
# ============================================================================


# Colima aliases
alias colima-start='colima start'
alias colima-stop='colima stop'
alias colima-status='colima status'

# ============================================================================
# Useful Aliases
# ============================================================================

# Directory navigation
alias ll='ls -lah'
alias la='ls -lA'
alias l='ls -lh'
alias cd..='cd ..'
alias ...='cd ../..'

# Git aliases
alias g='git'
alias gs='git status'
alias ga='git add'
alias gc='git commit'
alias gp='git push'
alias gl='git log --oneline'
alias gb='git branch'
alias gco='git checkout'

# Kubernetes aliases
alias k='kubectl'
alias kgp='kubectl get pods'
alias kgs='kubectl get svc'
alias kgn='kubectl get nodes'
alias kdesc='kubectl describe'
alias klogs='kubectl logs'

# Docker aliases
alias d='docker'
alias dc='docker compose'
alias di='docker images'
alias dps='docker ps'

# Ollama aliases
alias ollama-start='brew services start ollama'
alias ollama-stop='brew services stop ollama'
alias ollama-status='brew services list | grep ollama'
alias ollama-gemma='ollama run gemma4:12b'

# macOS specific
alias hidefiles='defaults write com.apple.finder AppleShowAllFiles NO; killall Finder'
alias showfiles='defaults write com.apple.finder AppleShowAllFiles YES; killall Finder'

# ============================================================================
# Additional Configurations
# ============================================================================

# History settings
HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_SPACE
setopt INC_APPEND_HISTORY

# Enable completion
autoload -Uz compinit && compinit

# kubectl completion (must be loaded after compinit)
if command -v kubectl &> /dev/null; then
  source <(kubectl completion zsh)
  compdef _kubectl kubectl 2>/dev/null || true
fi

# ============================================================================
# fzf (Fuzzy Finder) Configuration
# ============================================================================

# Set up fzf key bindings and fuzzy completion
if [ -f ~/.fzf.zsh ]; then
  source ~/.fzf.zsh
elif command -v fzf &> /dev/null; then
  eval "$(fzf --zsh)"
fi

# Use ripgrep for fzf if available (respects .gitignore, includes hidden files)
if command -v rg &> /dev/null; then
  export FZF_DEFAULT_COMMAND='rg --files --hidden --glob "!.git"'
  export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
fi

# fzf default options (layout, border, and height)
export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border'

# Vi-like keybindings (optional - comment out if you prefer emacs)
# bindkey -v

# ============================================================================
# Path Configuration
# ============================================================================

# Add custom bin directories to PATH
export PATH="$HOME/.local/bin:$PATH"

# ============================================================================
# Useful Functions
# ============================================================================

# Docker cleanup function
dockerclean() {
  echo "Cleaning up Docker containers, images, and volumes..."
  docker container prune -f
  docker image prune -f
  docker volume prune -f
  echo "Docker cleanup complete!"
}

# Kubernetes context switcher
kctx() {
  if [ -z "$1" ]; then
    kubectl config current-context
  else
    kubectl config use-context "$1"
  fi
}

# Get all pod logs from a deployment
kgetlogs() {
  if [ -z "$1" ]; then
    echo "Usage: kgetlogs <deployment-name> [namespace]"
    return 1
  fi
  local namespace=${2:-default}
  local pods=$(kubectl get pods -n "$namespace" -l app="$1" -o jsonpath='{.items[*].metadata.name}')
  for pod in $pods; do
    echo "=== Logs for $pod ==="
    kubectl logs -n "$namespace" "$pod"
  done
}

# ============================================================================
# Git Branch Display
# ============================================================================

# Function to get current git branch
git_branch() {
  if command -v git &> /dev/null; then
    local branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
    if [ -n "$branch" ] && [ "$branch" != "HEAD" ]; then
      echo " [$branch]"
    fi
  fi
}

kubernetes_context() {
  if command -v kubectl &> /dev/null; then
    local context=$(kubectl config current-context 2>/dev/null)
    if [ -n "$context" ]; then
      echo " [$context]"
    fi
  fi
}

# ============================================================================
# Custom Prompt with Colors & Git Branch
# ============================================================================

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Custom prompt: user@host:path [git-branch] [k8s:context] $
# Uses colors and git branch for better development experience
setopt PROMPT_SUBST
PS1="%F{cyan}%n%f:%F{blue}%~%f\$(git_branch)\$(kubernetes_context)%F{yellow}%f "

# API keys are read from the macOS Keychain; never hard-code them here.
# Store one with: security add-generic-password -a "$USER" -s GEMINI_API_KEY -w
# ANTHROPIC_API_KEY is intentionally not exported: it would override the Claude Code login.
_export_keychain_secret() {
  local value
  value=$(security find-generic-password -a "$USER" -s "$1" -w 2>/dev/null) && export "$1=$value"
}
_export_keychain_secret GEMINI_API_KEY
_export_keychain_secret OPENAI_API_KEY
unset -f _export_keychain_secret

# Gemini CLI reads these from ~/.gemini/.env, but tools that forward the shell
# environment (e.g. herdr-team) pass them as empty values, which blocks the .env.
for _gemini_var in GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION; do
  if [[ -z "${(P)_gemini_var:-}" && -f "$HOME/.gemini/.env" ]]; then
    _gemini_val=$(sed -n "s/^${_gemini_var}=//p" "$HOME/.gemini/.env" | tail -n 1)
    [[ -n "$_gemini_val" ]] && export "$_gemini_var=$_gemini_val"
  fi
done
unset _gemini_var _gemini_val
# ============================================================================
# Welcome & Motivation Message
# ============================================================================

# Show a quick status and motivational message
echo "---"
echo "Welcome to your development shell!"
echo "Loaded tools: git, docker, kubectl, node, python"
echo "---"
