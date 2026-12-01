# Hermes Agent Security Module

SSRF (Server-Side Request Forgery) protection and egress filtering for the Hermes Agent.

## Overview

This security module provides multiple layers of protection against SSRF attacks:

1. **Network Layer (iptables)** - Kernel-level blocking of private IPs and metadata APIs
2. **Application Layer (Python)** - URL validation and request interception
3. **Monitoring Layer (Bash)** - Real-time detection and alerting

## Quick Start

```bash
# Install everything
./install.sh

# Or install specific components
./install.sh python-only
./install.sh iptables-only
./install.sh monitor-only
```

## Components

### 1. URL Validator (`url_validator.py`)

Validates all URLs against a strict whitelist and blocks:
- Cloud metadata APIs (169.254.169.254)
- Private IP ranges (10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16)
- Localhost and loopback addresses
- Dangerous protocols (file://, ftp://, etc.)
- URL encoding bypass attempts

**Usage:**
```python
from security import SSRFValidator, SSRFProtectionError

# Validate URL
is_valid, error = SSRFValidator.validate_url('https://github.com')
if not is_valid:
    print(f"Blocked: {error}")

# Or use convenience function
if safe_url('http://169.254.169.254'):
    # URL is safe
    pass
```

### 2. Secure Web Search (`web_search_secure.py`)

Web search functionality with SSRF protection:
- Disables redirects
- Validates all URLs
- Limits response sizes
- Blocks dangerous content types

**Usage:**
```python
from security.web_search_secure import SecureWebSearcher, safe_search

# Search (returns metadata only, doesn't auto-fetch)
results = safe_search("python programming", max_results=5)
for result in results:
    print(f"{result['title']}: {result['url']}")

# Fetch specific URL (with validation)
searcher = SecureWebSearcher()
content = searcher.fetch('https://example.com')
```

### 3. Request Patch (`request_patch.py`)

Monkey-patches Python's `requests` library to enforce SSRF protection globally:

```python
# Auto-patches on import
from security import request_patch

# All requests are now validated
import requests
response = requests.get('https://api.github.com')  # OK
response = requests.get('http://169.254.169.254')  # Raises SSRFProtectionError
```

### 4. Audit Logger (`audit_logger.py`)

Logs all security events:

```python
from security import SecurityAuditor

# Log blocked request
SecurityAuditor.log_blocked_request(url, reason, source)

# Log suspicious activity
SecurityAuditor.log_suspicious_activity({
    'type': 'redirect_attempt',
    'url': url,
    'target': redirect_target
})

# Generate report
report = SecurityAuditor.generate_report(minutes=60)
```

### 5. iptables Firewall (`iptables-setup.sh`)

Kernel-level egress filtering:

```bash
# Apply rules
sudo ./iptables-setup.sh apply

# Test mode (preview changes)
sudo ./iptables-setup.sh test

# Check status
sudo ./iptables-setup.sh status

# Remove rules
sudo ./iptables-setup.sh reset

# Verify protection
sudo ./iptables-setup.sh verify
```

**Blocks:**
- 169.254.169.254 (AWS/Azure/GCP metadata)
- All RFC1918 private networks
- Dangerous ports (21, 23, 25, 445, 3389, etc.)
- Non-HTTP(S) protocols

### 6. Monitoring (`monitor.sh`)

Real-time security monitoring:

```bash
# Run daemon
./monitor.sh daemon

# Single check
./monitor.sh check

# Generate report
./monitor.sh report 1440  # Last 24 hours

# Show status
./monitor.sh status

# Install cron job
./monitor.sh install-cron
```

## Allowed Domains (Whitelist)

The following domains are permitted by default:

### Model Providers
- api.openai.com
- api.anthropic.com
- openrouter.ai
- api.moonshot.cn
- api.groq.com
- api.together.xyz
- api.cohere.com
- api.perplexity.ai
- api.deepseek.com
- api.mistral.ai

### GitHub
- github.com
- api.github.com
- raw.githubusercontent.com

### Snowflake
- *.snowflakecomputing.com

### Azure
- *.blob.core.windows.net

### Telegram
- api.telegram.org

### Package Repositories
- pypi.org
- files.pythonhosted.org

**To add domains:** Edit `url_validator.py` and add to `ALLOWED_DOMAINS`.

## Testing

Run the test suite:

```bash
python3 test_ssrf.py
```

Or with pytest:

```bash
pytest test_ssrf.py -v
```

## Configuration

Edit `~/.hermes/security.conf`:

```bash
# Enable/disable features
HERMES_SSRF_PROTECTION=true
HERMES_ENABLE_REQUEST_PATCH=true
HERMES_LOG_ALL_REQUESTS=false

# Request limits
HERMES_MAX_REQUEST_SIZE=10485760
HERMES_REQUEST_TIMEOUT=30
HERMES_MAX_REDIRECTS=0

# Alerting
HERMES_SECURITY_EMAIL=security@pricesmart.com
HERMES_ALERT_ON_BLOCKED=true

# Audit logging
HERMES_SECURITY_LOG=~/.hermes/logs/security.log
HERMES_AUDIT_RETENTION_DAYS=90
```

## Logs

Security logs are stored in:
- `~/.hermes/logs/security.log` - All security events
- `~/.hermes/logs/alerts.log` - Alert history

View recent blocked requests:

```bash
# Python module events
grep "SSRF_BLOCKED" ~/.hermes/logs/security.log | tail -20

# Kernel events (requires root)
sudo grep "HERMES_EGRESS_BLOCKED" /var/log/kern.log | tail -20
```

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                      Application Layer                       │
│  ┌─────────────┐  ┌─────────────┐  ┌──────────────────┐    │
│  │ URL         │  │ Secure Web  │  │ Request Patch    │    │
│  │ Validator   │  │ Search      │  │ (monkey-patch)   │    │
│  └─────────────┘  └─────────────┘  └──────────────────┘    │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                      Network Layer                           │
│  ┌──────────────────────────────────────────────────────┐   │
│  │  iptables Rules                                       │   │
│  │  - Block 169.254.169.254 (metadata API)              │   │
│  │  - Block private networks (10.0.0.0/8, etc.)         │   │
│  │  - Block dangerous ports (21, 23, 445, etc.)         │   │
│  │  - Allow only 80, 443, 53                            │   │
│  └──────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                      Monitoring Layer                        │
│  ┌─────────────┐  ┌─────────────┐  ┌──────────────────┐    │
│  │ Real-time   │  │ Alert       │  │ Audit Logging    │    │
│  │ Monitoring  │  │ System      │  │                  │    │
│  └─────────────┘  └─────────────┘  └──────────────────┘    │
└─────────────────────────────────────────────────────────────┘
```

## Security Best Practices

1. **Keep whitelist minimal** - Only add domains that are absolutely necessary
2. **Monitor logs regularly** - Review blocked requests for attack patterns
3. **Test after changes** - Run `test_ssrf.py` after modifying validators
4. **Keep rules persistent** - iptables rules should survive reboots
5. **Alert on anomalies** - Set up notifications for suspicious activity

## Troubleshooting

### "iptables: Permission denied"
Run with sudo: `sudo ./iptables-setup.sh apply`

### "ModuleNotFoundError: No module named 'security'"
Ensure the security directory is in Python path:
```python
import sys
sys.path.insert(0, os.path.expanduser('~/.hermes'))
from security import SSRFValidator
```

### "SSRF validation too strict"
Check if domain is in whitelist in `url_validator.py`. Add if legitimate:
```python
ALLOWED_DOMAINS = {
    # ... existing domains ...
    'your-new-domain.com',
}
```

### "Legitimate requests being blocked"
Check logs for specific errors:
```bash
# Application layer
tail -f ~/.hermes/logs/security.log | grep BLOCKED

# Network layer
sudo tail -f /var/log/kern.log | grep HERMES
```

## Incident Response

If SSRF attempt is detected:

1. **Immediate**
   ```bash
   # Check logs
   sudo grep "169.254.169.254" /var/log/kern.log
   grep "SSRF_BLOCKED" ~/.hermes/logs/security.log | tail -20
   
   # Generate report
   ./monitor.sh report 60
   ```

2. **Contain**
   ```bash
   # If needed, temporarily block specific IPs
   sudo iptables -A HERMES_SSRF_PROTECTION -s <ATTACKER_IP> -j DROP
   ```

3. **Investigate**
   - Review what data was accessed
   - Check for credential exposure
   - Audit all outbound connections

4. **Report**
   - Document the incident
   - Notify security team
   - Update threat intelligence

## License

Proprietary - PriceSmart, Inc.

## Contact

Security Team: security@pricesmart.com
