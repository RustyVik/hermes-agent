---
title: Codex CLI with Pass Keyvault Integration
name: codex-pass-keyvault
description: Setup and troubleshooting guide for using pass (Unix password manager) with OpenAI Codex CLI for secure API key storage with GPG passphrase protection.
triggers:
  - codex pass
  - pass keyvault
  - OPENAI_API_KEY missing
  - codex api key auth
---

# Codex + Pass Keyvault Setup

## Problem
Codex CLI fails with "API key auth is missing a key" when using pass for secure API key storage.

## Common Causes
1. **pass not installed** - The password manager isn't available
2. **gpg-agent not running** - Can't decrypt the keyvault
3. **OPENAI_API_KEY not exported** - Variable set in subshell but not reaching Codex
4. **GPG_TTY not set** - Pinentry can't prompt for passphrase

## Prerequisites

```bash
# Install pass
sudo apt-get update && sudo apt-get install -y pass  # Debian/Ubuntu
# or
brew install pass  # macOS

# Ensure you have a GPG key pair
gpg --list-secret-keys
# If none, generate one:
# gpg --full-generate-key
```

## Setup Steps

### 1. Initialize pass and store API key

```bash
# Get your GPG key ID
GPG_KEY=$(gpg --list-secret-keys --with-colons | grep fpr | head -1 | cut -d: -f10)

# Initialize pass
pass init $GPG_KEY

# Store OpenAI API key
pass insert openai/api-key
# Enter your API key when prompted
```

### 2. Configure gpg-agent for caching

```bash
# Add to ~/.bashrc or ~/.zshrc
export GPG_TTY=$(tty)
eval $(gpg-agent --daemon 2>/dev/null)
```

### 3. Create Codex launcher script

Create `~/bin/codex-with-pass`:

```bash
#!/bin/bash
set -e

# Ensure gpg-agent is running
if ! pgrep -x "gpg-agent" > /dev/null; then
    eval $(gpg-agent --daemon)
fi

export GPG_TTY=$(tty)

# Get API key from pass
export OPENAI_API_KEY=$(pass show openai/api-key)

if [ -z "$OPENAI_API_KEY" ]; then
    echo "ERROR: Failed to retrieve API key from pass"
    exit 1
fi

# Launch codex
codex "$@"
```

```bash
chmod +x ~/bin/codex-with-pass
```

### 4. Optional: Create alias

Add to `~/.bashrc`:
```bash
alias codex='~/bin/codex-with-pass'
```

## Debugging

```bash
# Test pass works
pass show openai/api-key

# Check if API key is being set
export OPENAI_API_KEY=$(pass show openai/api-key)
echo "Key set: ${#OPENAI_API_KEY} chars"

# Check gpg-agent status
echo "GETINFO pid" | gpg-connect-agent

# Test pinentry works
echo "test" | gpg --batch --yes --passphrase-fd 0 --pinentry-mode loopback -d /dev/null 2>&1
```

## Common Mistakes

### ❌ BAD: Alias in subshell
```bash
alias codex='OPENAI_API_KEY=$(pass show openai/api-key) codex'
# Variable not exported to codex process
```

### ✅ GOOD: Export before running
```bash
codex() {
  export OPENAI_API_KEY=$(pass show openai/api-key)
  command codex "$@"
}
```

## Troubleshooting Passphrase Prompts

If you're prompted every time:

```bash
# Set longer cache time in ~/.gnupg/gpg-agent.conf
default-cache-ttl 3600
max-cache-ttl 7200

# Reload gpg-agent
gpg-connect-agent reloadagent /bye
```

## References

- [pass website](https://www.passwordstore.org/)
- [Codex CLI docs](https://github.com/openai/codex)
