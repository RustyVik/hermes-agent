FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV HERMES_HOME=/root/.hermes

RUN apt-get update && apt-get install -y --no-install-recommends \
    git curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Copy local Hermes code
COPY . /app/

# Install Hermes with messaging dependencies (includes python-telegram-bot)
RUN pip install --no-cache-dir -e ".[messaging]"

# Create necessary directories
RUN mkdir -p /root/.hermes/logs /root/.hermes/sessions /root/.hermes/skills

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD python -c "import os,sys; f='/tmp/gateway.pid'; sys.exit(0 if os.path.exists(f) and __import__('os').kill(int(open(f).read()),0) is None else 1)" || exit 1

# Expose webhook port (optional)
EXPOSE 8080

CMD ["python", "-m", "gateway.run"]
