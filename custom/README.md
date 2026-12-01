# Hermes Local Deployment & Customizations

This directory captures all local customizations from `~/.hermes`, macOS LaunchAgents/LaunchDaemons, and the running Docker containers (`hermes-telegram` and `hermes-lmstudio-https`), kept separate from upstream `NousResearch/hermes-agent` files to allow conflict-free upstream syncs.

## Directory Layout

- **`docker/`** — Standalone Docker build context & Compose stack:
  - `Dockerfile`: Python 3.11-slim image with Node.js 20 (for `npx`-based MCP servers), Claude Code CLI, Antigravity CLI (`agy`), workspace wrappers, and a JSON `gateway.pid` healthcheck.
  - `compose.yaml`: Two-service stack:
    - `hermes` (`hermes-telegram`): Runs `python -m gateway.run` with tmpfs `/run/hermes-secrets`, persistent volumes (`hermes_data`, `claude_code_data`, `antigravity_cli_data`), and host workspace bind mounts (`Claude`, `Antigravity`, `Hermes`).
    - `lmstudio-https` (`hermes-lmstudio-https`): `caddy:2-alpine` sidecar sharing `hermes`'s network namespace (`network_mode: "service:hermes"`), terminating local TLS and exporting its local CA cert to the shared `caddy_ca` volume.
  - `Caddyfile`: Loopback-only (`127.0.0.1`) HTTPS reverse proxy (`https://localhost:1235` -> `host.docker.internal:1165`) with `tls internal`.
  - `keychain-entrypoint.sh`: Fail-closed container entrypoint that waits for tmpfs secret injection, exports Keychain secrets, trusts Caddy's local CA cert, verifies LM Studio rejects unauthenticated requests (`401`/`403`) and accepts `LM_API_KEY` (`200`), wipes secret files from tmpfs, and `exec`s the gateway.
  - `docker/claude-workspace` & `docker/agy-workspace`: CLI wrappers that default to `/root/.hermes/Claude` and `/root/.hermes/Antigravity`.
  - `.env.example`: Template of non-secret environment variables (`KIMI_BASE_URL`, `TELEGRAM_ALLOWED_USERS`, `JIRA_URL`, `JIRA_EMAIL`).

- **`macos/`** — macOS host integration:
  - `hermes-compose`: Wrapper around `docker compose` that reads secrets (`KIMI_API_KEY`, `OPENROUTER_API_KEY`, `TELEGRAM_BOT_TOKEN`, `GITHUB_TOKEN`, `JIRA_API_TOKEN`, `LM_API_KEY`) from macOS Keychain (`com.hermes.agent.env`), injects them into `/run/hermes-secrets`, and supports a `watch` loop for automatic reinjection after restarts.
  - `com.vikyathbandaru.hermes-keychain.plist`: LaunchAgent (`~/Library/LaunchAgents/`) running `hermes-compose watch` at login.
  - `lmstudio-pf/`: Persistent macOS PF firewall rules blocking non-loopback TCP traffic to LM Studio port `1165` (`lmstudio-pf.conf`, `lmstudio-pf-load.sh`, `com.hermes.lmstudio-pf.plist`, `install-lmstudio-pf.sh`).

- **`config/`**:
  - `config.yaml`: Runtime Hermes configuration (primary model via LM Studio over `https://localhost:1235/v1`, fallbacks to `kimi-coding` and `openrouter`, MCP servers for `github`, `atlassian`, and `jira`, disabled toolsets/skills, and compression/checkpoint settings).

- **`security/`**:
  - `security.conf` and the full SSRF protection suite (`url_validator.py`, `request_patch.py`, `audit_logger.py`, `web_search_secure.py`, `test_ssrf.py`, `install.sh`, `iptables-setup.sh`, `monitor.sh`, `check-status.sh`, `weekly-review.sh`, `hermes-security.service`, `cron-setup.txt`).

- **`skills/`**:
  - 27 custom and non-upstream skills exported from `/root/.hermes/skills/` inside `hermes-telegram`.

## Intentionally Excluded (Not Tracked)

- Secrets and credentials (`~/.hermes/.env`, macOS Keychain items, `auth.json`).
- Runtime state, caches, logs, and SQLite databases (`state.db`, `kanban.db`, `projects.db`, `cron/executions.db`, `sessions/`, `logs/`, `cache/`, `backups/`).
- Personal memory files (`memories/MEMORY.md`, `memories/USER.md`).
- Pre-installed binaries and toolchains (`bin/tirith`, `tools/`).
- Default catalog plugins (`qqbot`, `weixin`) and upstream bundled/archived skills.

## Restoring on macOS

1. Copy `custom/docker/*` and `custom/macos/hermes-compose` into `~/.hermes/`.
2. Copy `custom/docker/.env.example` to `~/.hermes/.env` and fill in non-secret values.
3. Store the 6 secret keys in macOS Keychain under service `com.hermes.agent.env`.
4. Install the LaunchAgent (`cp custom/macos/com.vikyathbandaru.hermes-keychain.plist ~/Library/LaunchAgents/` and load via `launchctl`).
5. Install the LM Studio PF firewall rule: `sudo sh custom/macos/lmstudio-pf/install-lmstudio-pf.sh`.
6. Copy `custom/config/config.yaml`, `custom/security/*`, and `custom/skills/*` into the `hermes_data` volume (`/root/.hermes/`).
7. Start the stack with `~/.hermes/hermes-compose up -d --build`.
