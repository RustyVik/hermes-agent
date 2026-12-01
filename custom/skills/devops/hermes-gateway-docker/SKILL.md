---
name: hermes-gateway-docker
title: Hermes Gateway Docker Deployment
description: Deploy and run Hermes messaging gateway in Docker containers with persistent storage, auto-restart, and health checks.
tags: [hermes, gateway, docker, container, telegram, deployment, systemd-alternative]
trigger:
  - hermes gateway docker
  - run gateway in docker
  - docker compose hermes gateway
  - keep gateway running after terminal closes
  - gateway without systemd
  - deploy hermes gateway container
  - hermes gateway persistent
---

# Hermes Gateway Docker Deployment

Deploy the Hermes messaging gateway in a Docker container for persistent, headless operation without requiring systemd.

## When to Use This

- Running on a VPS/server without systemd (Docker containers, WSL, minimal Linux)
- Need the gateway to survive terminal closure and system reboots
- Want process isolation and easy updates
- Running multiple isolated gateway instances

## Quick Start

### 1. Create Dockerfile

```dockerfile
FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV HERMES_HOME=/root/.hermes

RUN apt-get update && apt-get install -y --no-install-recommends git curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Option A: Use local code (development)
COPY . /app/
RUN pip install --no-cache-dir -e ".[messaging]"

# Option B: Download from GitHub (production)
# ARG HERMES_VERSION=main
# RUN git clone --depth 1 --branch ${HERMES_VERSION} https://github.com/NousResearch/hermes-agent.git .
# RUN pip install --no-cache-dir -e ".[messaging]"

RUN mkdir -p /root/.hermes/logs /root/.hermes/sessions /root/.hermes/skills

HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD python -c "import os,sys; f='/tmp/gateway.pid'; sys.exit(0 if os.path.exists(f) and __import__('os').kill(int(open(f).read()),0) is None else 1)" || exit 1

EXPOSE 8080
CMD ["python", "-m", "gateway.run"]
```

### 2. Create docker-compose.yml

```yaml
version: '3.8'

services:
  hermes-gateway:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: hermes-gateway
    restart: unless-stopped

    environment:
      - KIMI_API_KEY=${KIMI_API_KEY}
      - KIMI_BASE_URL=${KIMI_BASE_URL:-https://api.moonshot.cn/v1}
      - TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}
      - TELEGRAM_ALLOWED_USERS=${TELEGRAM_ALLOWED_USERS}
      - TELEGRAM_HOME_CHANNEL=${TELEGRAM_HOME_CHANNEL:-}
      - HERMES_HOME=/root/.hermes
      - PYTHONUNBUFFERED=1

    volumes:
      - ./data/hermes:/root/.hermes

    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "5"

    # Optional: webhook mode
    # ports:
    #   - "8080:8080"
```

### 3. Configure Environment

```bash
cp .env.example .env
```

Edit `.env`:
```bash
KIMI_API_KEY=your_kimi_api_key
TELEGRAM_BOT_TOKEN=your_telegram_bot_token
TELEGRAM_ALLOWED_USERS=your_telegram_user_id
```

### 4. Deploy

```bash
# Create data directory
mkdir -p data/hermes

# Build and start
docker-compose up -d --build

# View logs
docker-compose logs -f hermes-gateway
```

## Management Commands

```bash
# Start
docker-compose up -d

# Stop
docker-compose down

# Restart
docker-compose restart hermes-gateway

# View logs
docker-compose logs -f hermes-gateway

# Update (pull latest code and rebuild)
git pull && docker-compose up -d --build

# Shell access
docker-compose exec hermes-gateway bash
```

## Key Configuration Details

### Environment Variables Required

| Variable | Purpose | Example |
|----------|---------|---------|
| `KIMI_API_KEY` | LLM API access | `sk-...` |
| `TELEGRAM_BOT_TOKEN` | Bot authentication | `123456:ABC...` |
| `TELEGRAM_ALLOWED_USERS` | Authorized user IDs | `123456789` |
| `HERMES_HOME` | Config location inside container | `/root/.hermes` |

### Volume Persistence

Host path `./data/hermes` is mounted to container `/root/.hermes`, preserving:
- `config.yaml` - Configuration
- `.env` - Secrets (if stored there)
- `logs/` - Gateway logs
- `sessions/` - Conversation history
- `skills/` - Custom skills

### Auto-Restart Behavior

`restart: unless-stopped` ensures:
- Container starts on system boot
- Restarts after crashes
- Survives Docker daemon restarts

To prevent auto-start:
```bash
docker-compose down
```

## Alternative: Direct Docker (No Compose)

```bash
# Build
docker build -t hermes-gateway -f Dockerfile.standalone .

# Run with auto-restart
docker run -d \
  --name hermes-gateway \
  --restart unless-stopped \
  -e KIMI_API_KEY=xxx \
  -e TELEGRAM_BOT_TOKEN=xxx \
  -e TELEGRAM_ALLOWED_USERS=123456 \
  -e HERMES_HOME=/root/.hermes \
  -v $(pwd)/data:/root/.hermes \
  hermes-gateway

# View logs
docker logs -f hermes-gateway
```

## Troubleshooting Docker Deployment

### Container keeps restarting

```bash
# Check logs for errors
docker-compose logs hermes-gateway

# Common causes:
# - Missing API keys
# - Invalid Telegram bot token
# - Permission issues with volume
```

### Gateway not connecting to Telegram

```bash
# Verify environment variables loaded
docker-compose exec hermes-gateway env | grep TELEGRAM

# Check if config exists
docker-compose exec hermes-gateway cat /root/.hermes/config.yaml
```

### Update fails with permission errors

```bash
# Fix ownership on data directory
sudo chown -R $(id -u):$(id -g) data/hermes
```

## Production Considerations

1. **Security**: Use Docker secrets or external vault for API keys in production
2. **Monitoring**: Health check configured; use `docker ps` to verify
3. **Backups**: Backup `./data/hermes` directory regularly
4. **Updates**: Test updates in staging before production
5. **Resources**: Consider adding memory/CPU limits in compose file

## Comparison: Docker vs systemd

| Feature | systemd | Docker |
|---------|---------|--------|
| Auto-start on boot | Yes | Yes (with restart policy) |
| Log rotation | journald | Configured in compose |
| Process isolation | Limited | Full container isolation |
| Multiple instances | Complex | Easy with compose |
| Works without systemd | No | Yes |
| Resource overhead | Minimal | Container overhead |

## Pitfalls

1. **Don't use `hermes gateway start` in containers** - It requires systemd. The Dockerfile uses `python -m gateway.run` directly.

2. **Volume permissions** - Ensure the host user can write to `./data/hermes` or the container may fail to save sessions/logs.

3. **Environment vs config.yaml** - Environment variables override config.yaml. Use one source of truth to avoid confusion.

4. **Health check timing** - Gateway may take 30-60 seconds to fully start. Health check has `start-period=60s` to account for this.

5. **Telegram polling vs webhooks** - Default is polling (works out of the box). For webhooks, expose port and configure webhook URL in config.yaml.
