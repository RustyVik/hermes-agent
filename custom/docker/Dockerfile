# Hermes Gateway - Standalone Docker Image
# Downloads and runs Hermes from GitHub - no local code needed

FROM python:3.11-slim

# Prevent Python from writing pyc files and buffering stdout
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV HERMES_HOME=/root/.hermes

# Install system dependencies
# nodejs/npm are required: the configured MCP servers (github, atlassian, jira)
# all launch via `npx`, which was missing entirely from this image, so every
# MCP server failed to start and burned its startup timeout.
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    curl \
    bash \
    ca-certificates \
    gnupg \
    && mkdir -p /etc/apt/keyrings \
    && curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
        | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg \
    && echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_20.x nodistro main" \
        > /etc/apt/sources.list.d/nodesource.list \
    && apt-get update && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# Install the coding CLIs in the image so they are available after every
# container recreation. Their launchers select separate default workspaces.
ENV PATH="/root/.local/bin:/usr/local/bin:${PATH}"
RUN curl -fsSL https://claude.ai/install.sh | bash \
    && curl -fsSL https://antigravity.google/cli/install.sh \
        | bash -s -- --dir /opt/antigravity-cli
COPY docker/claude-workspace /usr/local/bin/claude
COPY docker/agy-workspace /usr/local/bin/agy
RUN chmod 0755 /usr/local/bin/claude /usr/local/bin/agy

# Set working directory
WORKDIR /app

# Clone Hermes repository
ARG HERMES_VERSION=main
RUN git clone --depth 1 --branch ${HERMES_VERSION} https://github.com/NousResearch/hermes-agent.git .

# Install Hermes with messaging dependencies
RUN pip install --no-cache-dir -e ".[messaging]"

# Create necessary directories
RUN mkdir -p /root/.hermes/logs /root/.hermes/sessions /root/.hermes/skills

# Health check
# The gateway writes {HERMES_HOME}/gateway.pid (JSON: {"pid": N, ...}), NOT
# /tmp/gateway.pid with a bare integer. The old check could never pass, so the
# container reported "unhealthy" permanently and masked real failures.
HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=3 \
    CMD python -c "import json,os,sys; d=json.load(open(os.environ.get('HERMES_HOME','/root/.hermes')+'/gateway.pid')); os.kill(d['pid'], 0); sys.exit(0)" || exit 1

# Expose webhook port (optional)
EXPOSE 8080

# Start gateway
CMD ["python", "-m", "gateway.run"]
