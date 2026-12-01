---
name: hermes-gateway-troubleshooting
title: Hermes Gateway Troubleshooting
description: Diagnose and fix common Hermes gateway startup issues including stale locks, PID files, and platform conflicts.
tags: [hermes, gateway, troubleshooting, telegram, systemd]
trigger:
  - hermes gateway not starting
  - gateway already running error
  - telegram token lock
  - stale gateway process
  - PID file locked
---

# Hermes Gateway Troubleshooting

## Quick Start (Normal Case)

```bash
# Run in foreground (no systemd required)
hermes gateway run

# Run in background with auto-replace
hermes gateway run --replace &

# Verify it actually started (check logs)
hermes logs gateway -n 20
```

## Common Issues & Fixes

### Issue: "Gateway already running" but it's not

**Symptoms:**
```
❌ Gateway already running (PID 403).
   Use 'hermes gateway restart' to replace it
```

**Cause:** Stale PID file or the process died without cleanup.

**Fix:**
```bash
# 1. Check if process actually exists
kill -0 <PID> 2>&1 || echo "Process dead"

# 2. Clean up stale files
rm -f ~/.hermes/gateway.pid
rm -f ~/.local/state/hermes/gateway-locks/*.lock

# 3. Kill any lingering processes
kill -9 <PID> 2>/dev/null

# 4. Start fresh
hermes gateway run --replace
```

### Issue: Gateway appears to start but status shows "not running"

**Symptoms:**
```bash
hermes gateway run --verbose &
hermes gateway status
# → ✗ Gateway is not running
```

**Cause:** Background process may have exited immediately due to errors (token conflicts, config issues). The PID file gets cleaned up on exit.

**Fix:**
```bash
# 1. Start in foreground first to see errors
hermes gateway run --verbose

# 2. Once working, run in background and verify via logs
hermes gateway run --verbose &
sleep 2
hermes logs gateway -n 15

# Look for: "✓ telegram connected" or similar platform confirmation
```

### Issue: How to verify gateway is actually running

**Symptoms:** Gateway started but unclear if it's actually active and processing messages.

**Verification methods:**

```bash
# Method 1: Check logs for connection confirmation
hermes logs gateway -n 10
# Look for: "✓ telegram connected" and "Gateway running with N platform(s)"

# Method 2: Verify process exists (if you have the PID)
kill -0 <PID> 2>&1 && echo "Gateway is running" || echo "Gateway is not running"

# Method 3: Check for recent log activity
hermes logs gateway --since 1m
```

### Issue: Telegram token lock conflict

**Symptoms:**
```
ERROR: Another local Hermes gateway is already using this Telegram bot token (PID 403).
Stop the other gateway before starting a second Telegram poller.
```

**Cause:** Telegram bot tokens can only be used by one gateway instance at a time. The lock file prevents conflicts.

**Fix:**
```bash
# Remove the token lock (scope-scoped)
rm -f ~/.local/state/hermes/gateway-locks/telegram-bot-token-*.lock

# Then restart
hermes gateway run
```

**Lock file location:** `~/.local/state/hermes/gateway-locks/`
- `telegram-bot-token-<hash>.lock` - Telegram bot token lock
- Other platforms may have similar locks

### Issue: systemctl not found (container/ minimal environments)

**Symptoms:**
```
FileNotFoundError: [Errno 2] No such file or directory: 'systemctl'
```

**Cause:** `hermes gateway start` requires systemd. Not available in Docker containers or minimal systems.

**Fix:** Use foreground mode instead:
```bash
# Run directly (stays in foreground)
hermes gateway run

# Or background it with shell
hermes gateway run &

# Or with auto-replace to kill stale instances
hermes gateway run --replace &

# Alternative: direct Python execution with full backgrounding
python -m gateway.run > /dev/null 2>&1 &
echo $!  # Note the PID
```

### Issue: HTTP 404/401 errors in Telegram bot

**Symptoms:**
- Bot responds with errors like: `Not found the model  or Permission denied`
- Log shows: `Error code: 404 - {'error': {'message': 'Not found the model  or Permission denied', 'type': 'resource_not_found_error'}}`
- Or: `Error code: 401 - {'error': {'message': 'Missing Authentication header', 'code': 401}}`
- Or: `credential pool: no available entries (all exhausted or empty)`

**Cause 1:** The AI model is not configured in `config.yaml`. The gateway tries to send messages to the AI backend but doesn't know which model to use.

**Cause 2:** The API key was previously rejected and marked as "exhausted" in the credential pool, even if the key is now valid.

**Diagnose:**
```bash
# Check if model is configured
cat ~/.hermes/config.yaml | grep -A3 "model:"

# Should show something like:
# model:
#   default: moonshotai/kimi-k2.5
#   provider: openrouter

# Test API key directly
python3 << 'EOF'
import os
from openai import OpenAI
from dotenv import load_dotenv
load_dotenv(os.path.expanduser("~/.hermes/.env"))

client = OpenAI(
    api_key=os.getenv("KIMI_API_KEY"),
    base_url=os.getenv("KIMI_BASE_URL", "https://api.moonshot.cn/v1")
)
try:
    response = client.chat.completions.create(
        model="kimi-k2.5",
        messages=[{"role": "user", "content": "Hi"}],
        max_tokens=10
    )
    print("✅ API key is valid!")
except Exception as e:
    print(f"❌ API Error: {e}")
EOF
```

**Diagnose:**
```bash
# Check if model is configured
cat ~/.hermes/config.yaml | grep -A3 "model:"

# Should show something like:
# model:
#   default: moonshotai/kimi-k2.5
#   provider: openrouter
```

**Fix - Missing model config:**
```bash
# Add model configuration
cat >> ~/.hermes/config.yaml << 'EOF'

model:
  default: moonshotai/kimi-k2.5
  provider: openrouter
EOF

# Restart gateway
hermes gateway restart
# OR if no systemd:
hermes gateway stop --all
hermes gateway run --replace
```

**Fix - Credential pool exhausted (API key marked invalid):**
```bash
# Clear the credential pool cache
rm -f ~/.hermes/credential_pool.json

# Restart gateway
hermes gateway restart
# OR:
hermes gateway stop --all
hermes gateway run --replace
```

**Note:** The error appears in Telegram bot context but is actually an AI backend configuration issue, not a Telegram API problem. Always verify your API key is valid with the direct test above before clearing the credential pool.

### Issue: No user allowlists configured

**Symptoms:**
```
WARNING: No user allowlists configured. All unauthorized users will be denied.
```

**Fix - Option 1 (Open access - development only):**
```bash
echo "GATEWAY_ALLOW_ALL_USERS=true" >> ~/.hermes/.env
```

**Fix - Option 2 (Secure - specify allowed users):**
```bash
# For Telegram
echo "TELEGRAM_ALLOWED_USERS=your_telegram_user_id" >> ~/.hermes/.env

# For Discord
echo "DISCORD_ALLOWED_USERS=your_discord_user_id" >> ~/.hermes/.env
```

## File Locations Reference

| File | Location | Purpose |
|------|----------|---------|
| PID file | `~/.hermes/gateway.pid` | Tracks running gateway process |
| Token locks | `~/.local/state/hermes/gateway-locks/` | Prevents token conflicts |
| Logs | `~/.hermes/logs/gateway.log` | Gateway runtime logs |
| Config | `~/.hermes/config.yaml` | Platform settings |
| Session DB | `~/.hermes/sessions/` | Conversation storage |

## Useful Commands

```bash
# Check gateway status
hermes gateway status

# View recent logs
hermes logs gateway -n 50

# Follow logs in real-time
hermes logs gateway -f

# Stop all gateway processes across all profiles
hermes gateway stop --all

# Check what platforms are enabled
cat ~/.hermes/config.yaml | grep -A5 messaging
```

## Prevention

Always shut down the gateway cleanly:
```bash
# Preferred - graceful shutdown
hermes gateway stop

# If stuck - force kill and cleanup
hermes gateway stop --all
rm -f ~/.hermes/gateway.pid ~/.local/state/hermes/gateway-locks/*.lock
```

## Pitfalls

1. **Don't use `hermes gateway start` in containers** - It requires systemd. Use `run` instead.

2. **Token locks persist across restarts** - If the gateway crashes, token locks may remain and block restart.

3. **PID file may outlive the process** - If the gateway crashes or is killed with `-9`, the PID file remains stale.

4. **Multiple profiles** - Each HERMES_HOME profile has its own PID file, but token locks are machine-scoped in `~/.local/state/`.
