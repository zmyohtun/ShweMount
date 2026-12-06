#!/bin/bash
# Shwe Mount — one-click NTFS driver setup (Apple Silicon)
# Installs: Homebrew (if missing) → anylinuxfs → ntfsmac. Safe to run again (repairs).
clear
GOLD=$'\e[1;33m'; GREEN=$'\e[1;32m'; RED=$'\e[1;31m'; DIM=$'\e[2m'; OFF=$'\e[0m'
say()  { printf '\n%s▶ %s%s\n' "$GOLD" "$*" "$OFF"; }
ok()   { printf '%s✓ %s%s\n' "$GREEN" "$*" "$OFF"; }
fail() { printf '\n%s✗ %s%s\n\nPress Return to close.' "$RED" "$*" "$OFF"; read -r _; exit 1; }

printf '%s\n  Shwe Mount — NTFS driver setup\n%s' "$GOLD" "$OFF"
printf '%s  This takes 2–5 minutes. Type your Mac password if asked (nothing shows while typing — that is normal).%s\n' "$DIM" "$OFF"

[ "$(uname -m)" = "arm64" ] || fail "This Mac is not Apple Silicon. Shwe Mount needs an M-series Mac."

# 1. Homebrew
if [ -x /opt/homebrew/bin/brew ]; then ok "Homebrew already installed"
else
  say "Installing Homebrew (Apple's Command Line Tools may download too)…"
  sudo -v || fail "Password was not accepted."
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
    || fail "Homebrew install failed. Check the internet connection and run setup again."
fi
eval "$(/opt/homebrew/bin/brew shellenv)"
grep -q 'brew shellenv' "$HOME/.zprofile" 2>/dev/null || { echo; echo 'eval "$(/opt/homebrew/bin/brew shellenv)"'; } >> "$HOME/.zprofile"
export HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_AUTO_UPDATE=1

# 2. anylinuxfs (the tiny Linux VM engine)
say "Installing anylinuxfs…"
brew tap nohajc/anylinuxfs >/dev/null 2>&1
brew trust nohajc/anylinuxfs >/dev/null 2>&1 || true
brew list anylinuxfs >/dev/null 2>&1 && brew upgrade anylinuxfs >/dev/null 2>&1
brew list anylinuxfs >/dev/null 2>&1 || brew install anylinuxfs || fail "anylinuxfs install failed."
ok "anylinuxfs ready"

# 3. ntfsmac (NTFS + BitLocker on top of anylinuxfs)
say "Installing ntfsmac…"
brew tap khr898/ntfsmac >/dev/null 2>&1
brew trust khr898/ntfsmac >/dev/null 2>&1 || true
brew list ntfsmac >/dev/null 2>&1 && brew upgrade ntfsmac >/dev/null 2>&1
brew list ntfsmac >/dev/null 2>&1 || brew install ntfsmac || fail "ntfsmac install failed."
ok "ntfsmac ready"

# 4. CLI + health check
mkdir -p /opt/homebrew/bin 2>/dev/null
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SELF_DIR/shwemount" ] && cp "$SELF_DIR/shwemount" /opt/homebrew/bin/shwemount && chmod +x /opt/homebrew/bin/shwemount
[ -f "/Applications/Shwe Mount.app/Contents/Resources/shwemount" ] && cp "/Applications/Shwe Mount.app/Contents/Resources/shwemount" /opt/homebrew/bin/shwemount && chmod +x /opt/homebrew/bin/shwemount
for f in shwe-askpass; do
  [ -f "/Applications/Shwe Mount.app/Contents/Resources/$f" ] && cp "/Applications/Shwe Mount.app/Contents/Resources/$f" /opt/homebrew/bin/$f && chmod +x /opt/homebrew/bin/$f
done
xattr -dr com.apple.quarantine "/Applications/Shwe Mount.app" 2>/dev/null

say "Checking…"
ntfsmac diagnose 2>&1 | tail -n 15

printf '\n%s══════════════════════════════════════════════\n  ✓ All done! Go back to Shwe Mount in the menu bar\n    and click your drive → Mount Read/Write.\n══════════════════════════════════════════════%s\n\nYou can close this window.\n' "$GREEN" "$OFF"
touch "$HOME/.shwemount/setup_done"
