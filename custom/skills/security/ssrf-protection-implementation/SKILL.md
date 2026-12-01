---
name: SSRF Protection Implementation
description: Complete SSRF (Server-Side Request Forgery) protection implementation for Hermes Agent infrastructure
version: 1.0.0
tags: [security, ssrf, firewall, egress-filtering, hermes]
author: Hermes Agent
---

# SSRF Protection for Hermes Agent

Complete defense-in-depth implementation for protecting AI agent infrastructure from Server-Side Request Forgery attacks.

## Overview

This skill provides a 4-layer defense strategy:
1. **Application Layer**: Python URL validation with strict whitelist
2. **Request Interception**: Global monkey-patching of requests library
3. **Network Layer**: iptables firewall rules (production systems)
4. **Audit & Monitoring**: Comprehensive logging and alerting

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│  Application Layer (Python)                                  │
│  • URL validation with 44-domain whitelist                  │
│  • IP resolution checks (prevent DNS rebinding)             │
│  • Protocol filtering (block file://, ftp://)               │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│  Request Interceptor (Monkey Patch)                         │
│  • Intercepts all requests.get() / requests.post()          │
│  • Validates before allowing outbound traffic               │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│  Network Layer (iptables)                                    │
│  • Block 169.254.169.254 (cloud metadata)                   │
│  • Block private networks (10/8, 172.16/12, 192.168/16)    │
│  • Allow only HTTP/HTTPS/DNS ports                          │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│  Audit & Monitoring                                          │
│  • JSON-structured security logs                            │
│  • Real-time blocked request alerts                         │
│  • Weekly security reports                                  │
└─────────────────────────────────────────────────────────────┘
```

## Installation

```bash
cd ~/.hermes/security
./install.sh
```

## Domain Whitelist (44 Domains)

### Model Providers (15)
- api.openai.com (OpenAI)
- api.anthropic.com (Anthropic)
- openrouter.ai (OpenRouter)
- api.moonshot.ai (Moonshot/Kimi)
- generativelanguage.googleapis.com (Google)
- api.groq.com (Groq)
- api.together.xyz (Together AI)
- api.cohere.com (Cohere)
- api.perplexity.ai (Perplexity)
- api.deepseek.com (DeepSeek)
- api.mistral.ai (Mistral)
- api.fireworks.ai (Fireworks)
- api.elevenlabs.io (ElevenLabs)
- api.replicate.com (Replicate)
- api.lemonfox.ai (LemonFox)

### GitHub (6)
- github.com
- api.github.com
- raw.githubusercontent.com
- objects.githubusercontent.com
- codeload.github.com
- gist.github.com

### Cloud Infrastructure
- *.snowflakecomputing.com (Snowflake)
- *.blob.core.windows.net (Azure Blob)
- *.queue.core.windows.net (Azure Queue)
- *.table.core.windows.net (Azure Table)
- api.telegram.org (Telegram)

### Atlassian (3)
- atlassian.com
- *.atlassian.com
- *.atlassian.net

### Package Repositories (3)
- pypi.org
- files.pythonhosted.org
- pypi.python.org

### OS Repositories (4)
- deb.debian.org
- archive.ubuntu.com
- security.ubuntu.com
- dl-cdn.alpinelinux.org

### CDNs (3)
- cdn.jsdelivr.net
- unpkg.com
- cdnjs.cloudflare.com

### Search Engines (3)
- duckduckgo.com
- html.duckduckgo.com
- lite.duckduckgo.com

### Development (1)
- git-scm.com

## Blocked Patterns

### Cloud Metadata APIs
- 169.254.169.254 (AWS, Azure, GCP metadata)
- 192.0.0.1 (AWS Lambda runtime)
- 100.64.0.0/10 (AWS VPC DNS)
- fd00::/8 (IPv6 private)

### Private Networks
- 10.0.0.0/8 (RFC1918)
- 172.16.0.0/12 (RFC1918)
- 192.168.0.0/16 (RFC1918)
- 127.0.0.0/8 (Loopback)
- ::1/128 (IPv6 loopback)

### Dangerous Protocols
- file://
- ftp://
- ftps://
- sftp://
- gopher://
- telnet://
- ldap://
- ldaps://

## Commands

```bash
# Apply protection
./install.sh

# Check status
./check-status.sh

# View logs
tail -f ~/.hermes/logs/security.log

# Run tests
python3 test_ssrf.py

# Apply firewall (production)
sudo iptables-setup.sh apply
sudo iptables-setup.sh verify

# Start monitoring
./monitor.sh daemon

# Generate report
./weekly-review.sh
```

## Configuration

Edit `~/.hermes/security.conf`:

```bash
SECURITY_EMAIL="your-email@company.com"
SSRF_PROTECTION_ENABLED=true
AUDIT_LOG_RETENTION_DAYS=90
ALERT_THRESHOLD_BLOCKED=5
ALERT_WINDOW_MINUTES=5
IMMEDIATE_ALERT_PATTERNS="169.254.169.254,metadata.google.internal"
```

## Python Usage

```python
from security import SSRFValidator, safe_url

# Validate URL
is_valid, message = SSRFValidator.validate_url("https://api.github.com")
# Returns: (True, "URL is safe")

# Safe request wrapper
result = safe_url("https://api.github.com")
# Returns request response or None if blocked

# Will raise exception on blocked URL
from security import safe_request
response = safe_request("https://169.254.169.254")
# Raises: SecurityError("SSRF attempt blocked...")
```

## Security Log Format

```json
{
  "timestamp": "2026-04-09T18:54:34.807573Z",
  "event_type": "SSRF_BLOCKED",
  "severity": "WARNING",
  "details": {
    "url": "http://169.254.169.254/metadata",
    "reason": "URL contains blocked pattern",
    "source": "request_patch",
    "hostname": "169.254.169.254"
  }
}
```

## Testing

Run comprehensive test suite:

```bash
python3 test_ssrf.py
```

Tests include:
- Allowed domains (GitHub, model APIs)
- Blocked metadata APIs
- Blocked private IPs
- Blocked protocols
- URL encoding bypass attempts
- DNS rebinding protection

## Troubleshooting

**Issue:** Legitimate request blocked
**Fix:** Add domain to whitelist in `url_validator.py`

**Issue:** iptables not available (containers)
**Fix:** Application-layer protection is sufficient; iptables is additional hardening

**Issue:** Too many alerts
**Fix:** Adjust `ALERT_THRESHOLD_BLOCKED` in security.conf

## Files

| File | Purpose |
|------|---------|
| `__init__.py` | Module initialization |
| `url_validator.py` | Core SSRFValidator class |
| `web_search_secure.py` | Secure web search wrapper |
| `request_patch.py` | Global request interception |
| `audit_logger.py` | Security event logging |
| `test_ssrf.py` | Test suite |
| `iptables-setup.sh` | Firewall rules |
| `monitor.sh` | Real-time monitoring |
| `weekly-review.sh` | Security reports |
| `check-status.sh` | Status checker |
| `install.sh` | Installation script |
| `README.md` | Full documentation |
| `security.conf` | Configuration |

## References

- [OWASP SSRF Prevention](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html)
- [CWE-918: Server-Side Request Forgery](https://cwe.mitre.org/data/definitions/918.html)
- Cloud Metadata API documentation (AWS, Azure, GCP)
