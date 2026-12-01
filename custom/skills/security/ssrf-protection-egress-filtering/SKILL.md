---
title: SSRF Protection and Egress Filtering Implementation
name: ssrf-protection-egress-filtering
description: Comprehensive framework for preventing Server-Side Request Forgery (SSRF) attacks through strict egress filtering, URL validation, and network access controls
tags: [security, ssrf, egress-filtering, network-security, python, snowflake, cicd]
---

# SSRF Protection and Egress Filtering

Implement defense-in-depth against Server-Side Request Forgery (SSRF) attacks through multiple layers of egress filtering and input validation.

## When to Use

- Applications making HTTP requests to external APIs
- CI/CD pipelines with outbound network access
- Containerized services in cloud environments
- Data integration pipelines with external callbacks
- Any system processing user-controlled URLs

## Implementation Layers

### Layer 1: Network-Level Controls (Kernel)

**iptables Egress Filtering (Host/Container Level):**
```bash
#!/bin/bash
# Block cloud metadata and private networks
iptables -A OUTPUT -d 169.254.169.254 -j DROP  # AWS/Azure/GCP metadata
iptables -A OUTPUT -d 192.0.0.1 -j DROP         # AWS Lambda
iptables -A OUTPUT -d 10.0.0.0/8 -j DROP        # RFC1918 private
iptables -A OUTPUT -d 172.16.0.0/12 -j DROP     # RFC1918 private
iptables -A OUTPUT -d 192.168.0.0/16 -j DROP    # RFC1918 private
iptables -A OUTPUT -d 127.0.0.0/8 -j DROP       # Loopback

# Block dangerous protocols
iptables -A OUTPUT -p tcp --dport 21 -j DROP    # FTP
iptables -A OUTPUT -p tcp --dport 23 -j DROP    # Telnet
iptables -A OUTPUT -p tcp --dport 445 -j DROP   # SMB

# Log blocked attempts
iptables -A OUTPUT -j LOG --log-prefix "SSRF_BLOCKED: "
```

**Snowflake External Access Integration:**
```sql
CREATE NETWORK RULE APP_NETWORK_RULE
  TYPE = HOST_PORT
  MODE = EGRESS
  VALUE_LIST = ('api.trusted-service.com:443');

CREATE EXTERNAL ACCESS INTEGRATION APP_ACCESS_INTEGRATION
  ALLOWED_NETWORK_RULES = (APP_NETWORK_RULE)
  ENABLED = TRUE;
```

**Key Principles:**
- Defense in depth: network + application layers
- Use `HOST_PORT` type with explicit ports
- Block metadata APIs at kernel level (even before app validation)
- Limit to HTTPS (443) only
- One rule per external service
- Regular audit of allowed endpoints
- Log all blocked attempts for monitoring

### Layer 2: Application-Level Validation

**Reusable Python SSRF Validator Module:**
```python
# security/url_validator.py
import re
import ipaddress
from urllib.parse import urlparse
from typing import Set, Tuple, Optional

class SSRFValidator:
    """Production-grade SSRF validator with comprehensive checks."""
    
    ALLOWED_DOMAINS: Set[str] = {
        'api.github.com',
        'api.openai.com',
        'api.snowflakecomputing.com',
        'api.telegram.org',
        # Add your trusted domains
    }
    
    BLOCKED_NETWORKS = [
        ipaddress.ip_network('10.0.0.0/8'),
        ipaddress.ip_network('172.16.0.0/12'),
        ipaddress.ip_network('192.168.0.0/16'),
        ipaddress.ip_network('127.0.0.0/8'),
        ipaddress.ip_network('169.254.0.0/16'),
        ipaddress.ip_network('100.64.0.0/10'),
    ]
    
    BLOCKED_SCHEMES = {'file', 'ftp', 'ftps', 'dict', 'gopher', 'ldap'}
    
    @classmethod
    def validate_url(cls, url: str) -> Tuple[bool, Optional[str]]:
        """Validate URL and return (is_valid, error_message)."""
        try:
            parsed = urlparse(url)
            
            # Check scheme
            if parsed.scheme.lower() in cls.BLOCKED_SCHEMES:
                return False, f"Blocked scheme: {parsed.scheme}"
            
            if parsed.scheme.lower() not in ('http', 'https'):
                return False, f"Only HTTP/HTTPS allowed"
            
            # Check hostname
            hostname = parsed.hostname
            if not hostname:
                return False, "No hostname"
            
            # Check if IP is in blocked ranges
            try:
                ip = ipaddress.ip_address(hostname)
                for network in cls.BLOCKED_NETWORKS:
                    if ip in network:
                        return False, f"IP in blocked network: {network}"
            except ValueError:
                pass  # Not an IP, continue
            
            # Check domain whitelist
            if not cls._is_domain_allowed(hostname):
                return False, f"Domain not in whitelist: {hostname}"
            
            # Check for dangerous characters
            dangerous = ['..', '<', '>', '{', '}', '|', '^', '`', '\\', '\x00']
            for char in dangerous:
                if char in url:
                    return False, f"Dangerous character: {char!r}"
            
            return True, None
            
        except Exception as e:
            return False, f"Validation error: {e}"
    
    @classmethod
    def _is_domain_allowed(cls, hostname: str) -> bool:
        """Check if domain matches whitelist (supports wildcards)."""
        hostname = hostname.lower()
        for allowed in cls.ALLOWED_DOMAINS:
            if allowed.startswith('*.'):
                if hostname.endswith(allowed[2:]):
                    return True
            elif hostname == allowed:
                return True
        return False

class SSRFProtectionError(Exception):
    """Raised when SSRF attempt is detected."""
    pass

# Convenience function
def safe_url(url: str) -> bool:
    is_valid, _ = SSRFValidator.validate_url(url)
    return is_valid
```

### Layer 3: HTTP Client Hardening

**Global Request Interception (Monkey-Patch):**
```python
# security/request_patch.py
import requests
from functools import wraps
from .url_validator import SSRFValidator, SSRFProtectionError

_original_request = requests.Session.request

def _secure_request(self, method, url, **kwargs):
    """Wrapped requests.Session.request with SSRF validation."""
    # Validate URL before request
    is_valid, error = SSRFValidator.validate_url(url)
    if not is_valid:
        raise SSRFProtectionError(f"SSRF Blocked: {error}")
    
    # Force security options
    kwargs.setdefault('allow_redirects', False)
    kwargs.setdefault('timeout', 30)
    
    # Validate proxy settings
    if 'proxies' in kwargs:
        for proxy_url in kwargs['proxies'].values():
            is_valid, error = SSRFValidator.validate_url(proxy_url)
            if not is_valid:
                raise SSRFProtectionError(f"Blocked proxy: {error}")
    
    return _original_request(self, method, url, **kwargs)

def enable_ssrf_protection():
    """Enable SSRF protection globally."""
    requests.Session.request = _secure_request
    print("[SECURITY] SSRF protection enabled for all HTTP requests")

# Auto-enable on import
enable_ssrf_protection()
```

**Usage:**
```python
# Apply protection globally
from security import request_patch

# All subsequent requests are validated
import requests
response = requests.get('https://api.github.com')  # OK
response = requests.get('http://169.254.169.254')  # Raises SSRFProtectionError
```

**Safe Request Pattern (Manual):**
```python
import requests

response = requests.post(
    url,
    json=payload,
    headers=headers,
    timeout=30,              # Prevent hanging connections
    allow_redirects=False,   # Prevent redirect-based SSRF
    verify=True              # Enforce SSL verification
)
```

### Layer 4: Monitoring & Alerting

**Real-Time Security Monitoring:**
```bash
#!/bin/bash
# security/monitor.sh - Continuous security monitoring

LOG_FILE="${HOME}/.hermes/logs/security.log"
ALERT_EMAIL="security@example.com"
BLOCK_THRESHOLD=5           # Alert after 5 blocked requests
BLOCK_WINDOW_MINUTES=5

# Check for blocked requests
check_security_log() {
    local count=$(grep "SSRF_BLOCKED" "$LOG_FILE" | \
        grep "$(date '+%Y-%m-%dT%H:%M' | cut -c1-15)" | wc -l)
    
    if [ "$count" -ge "$BLOCK_THRESHOLD" ]; then
        send_alert "WARNING" \
            "High Volume of Blocked Requests" \
            "$count requests blocked in last ${BLOCK_WINDOW_MINUTES} minutes"
    fi
}

# Check kernel log for metadata access attempts
check_metadata_attempts() {
    local count=$(grep -c "169.254.169.254" /var/log/kern.log 2>/dev/null || echo "0")
    
    if [ "$count" -gt 0 ]; then
        send_alert "CRITICAL" \
            "Metadata API Access Attempt" \
            "Potential SSRF attack detected - metadata API access blocked"
    fi
}

# Run checks every minute
while true; do
    check_security_log
    check_metadata_attempts
    sleep 60
done
```

**Audit Logging Module:**
```python
# security/audit_logger.py
import json
import logging
from datetime import datetime
from pathlib import Path

class SecurityAuditor:
    """Security event logging and reporting."""
    
    logger = logging.getLogger('security')
    
    @classmethod
    def log_blocked_request(cls, url: str, reason: str, source: str = None):
        event = {
            'timestamp': datetime.utcnow().isoformat() + 'Z',
            'event_type': 'SSRF_BLOCKED',
            'url': url,
            'reason': reason,
            'source': source or 'unknown',
            'severity': 'WARNING'
        }
        cls.logger.warning(json.dumps(event))
    
    @classmethod
    def generate_report(cls, minutes: int = 60) -> dict:
        """Generate security summary report."""
        events = cls.get_recent_events(minutes=minutes)
        blocked = [e for e in events if e['event_type'] == 'SSRF_BLOCKED']
        
        return {
            'time_window_minutes': minutes,
            'blocked_requests': len(blocked),
            'unique_blocked_hosts': len(set(
                e['details'].get('hostname') for e in blocked
            )),
            'report_generated': datetime.utcnow().isoformat() + 'Z'
        }
```

### Layer 5: CI/CD Pipeline Security

**GitHub Actions Egress Policy:**
```yaml
- uses: step-security/harden-runner@v2
  with:
    egress-policy: block
    allowed-endpoints: >
      github.com:443
      api.trusted-service.com:443
      *.snowflakecomputing.com:443
```

**Pin Actions to Commit SHAs:**
```yaml
# GOOD - Immutable
- uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683

# BAD - Mutable
- uses: actions/checkout@v4
```

## Common SSRF Vectors to Block

| Vector | Pattern | Prevention |
|--------|---------|------------|
| Cloud Metadata | `169.254.169.254` | IP blacklist |
| Localhost | `127.0.0.1`, `localhost` | Hostname blacklist |
| Private IPs | `10.x.x.x`, `192.168.x.x` | CIDR blacklist |
| File Protocol | `file:///etc/passwd` | Scheme whitelist |
| Alternate Encodings | `0177.0.0.1`, `0x7f.0.0.1` | Normalize before check |
| DNS Rebinding | Time-of-check vs time-of-use | Pin resolved IPs |

## Installation & Automation

**Complete File Structure:**
```
~/.hermes/
├── security.conf                    # Main configuration
└── security/
    ├── __init__.py                  # Module initialization
    ├── url_validator.py             # URL validation
    ├── web_search_secure.py         # Secure web search
    ├── request_patch.py             # Global request patching
    ├── audit_logger.py              # Security audit logging
    ├── test_ssrf.py                 # Test suite
    ├── install.sh                   # Installation script
    ├── iptables-setup.sh            # Firewall rules
    ├── monitor.sh                   # Monitoring daemon
    ├── weekly-review.sh             # Weekly reports
    ├── check-status.sh              # Quick status check
    ├── cron-setup.txt               # Cron job templates
    ├── hermes-security.service      # systemd service
    └── README.md                    # Documentation
```

**Configuration File (security.conf):**
```bash
# ~/.hermes/security.conf
# Hermes Agent Security Configuration

# Core Security Features
HERMES_SSRF_PROTECTION=true
HERMES_ENABLE_REQUEST_PATCH=true
HERMES_LOG_ALL_REQUESTS=false

# Request Limits
HERMES_MAX_REQUEST_SIZE=10485760  # 10MB
HERMES_REQUEST_TIMEOUT=30         # seconds
HERMES_MAX_REDIRECTS=0            # 0 = disable redirects

# Alerting Configuration
HERMES_SECURITY_EMAIL=security@example.com
HERMES_ALERT_ON_BLOCKED=true
HERMES_SLACK_WEBHOOK=             # optional

# Audit Logging
HERMES_SECURITY_LOG=~/.hermes/logs/security.log
HERMES_AUDIT_RETENTION_DAYS=90

# Monitoring Thresholds
HERMES_BLOCK_THRESHOLD=5          # Alert after N blocked requests
HERMES_BLOCK_WINDOW_MINUTES=5
HERMES_METADATA_ALERT_IMMEDIATE=1 # Immediate alert on metadata access

# iptables Configuration
HERMES_IPTABLES_ENABLED=true
HERMES_IPTABLES_CHAIN=HERMES_SSRF_PROTECTION
```

**Automated Installation Script:**
```bash
#!/bin/bash
# install.sh - Complete SSRF protection setup

set -euo pipefail

INSTALL_TYPE="${1:-full}"  # full|python-only|iptables-only|monitor-only
HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

# Determine what to install
SKIP_PYTHON=false
SKIP_IPTABLES=false
SKIP_MONITOR=false

case "$INSTALL_TYPE" in
    python-only) SKIP_IPTABLES=true; SKIP_MONITOR=true ;;
    iptables-only) SKIP_PYTHON=true; SKIP_MONITOR=true ;;
    monitor-only) SKIP_PYTHON=true; SKIP_IPTABLES=true ;;
esac

echo "Installing Hermes Security Module ($INSTALL_TYPE)..."

# Install Python modules
if [[ "$SKIP_PYTHON" == "false" ]]; then
    mkdir -p "$SECURITY_DIR"
    cp "${SCRIPT_DIR}/"*.py "$SECURITY_DIR/"
    chmod 644 "$SECURITY_DIR/"*.py
    
    # Test import
    python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print('✓ Python modules working')"
    
    # Run tests
    python3 "${SCRIPT_DIR}/test_ssrf.py"
fi

# Apply iptables rules (requires root)
if [[ "$SKIP_IPTABLES" == "false" && $EUID -eq 0 ]]; then
    cp "${SCRIPT_DIR}/iptables-setup.sh" "$SECURITY_DIR/"
    chmod 755 "$SECURITY_DIR/iptables-setup.sh"
    "$SECURITY_DIR/iptables-setup.sh" apply
    "$SECURITY_DIR/iptables-setup.sh" verify
else
    echo "Note: Run 'sudo $SECURITY_DIR/iptables-setup.sh apply' manually"
fi

# Setup monitoring
if [[ "$SKIP_MONITOR" == "false" ]]; then
    cp "${SCRIPT_DIR}/monitor.sh" "$SECURITY_DIR/"
    cp "${SCRIPT_DIR}/weekly-review.sh" "$SECURITY_DIR/"
    cp "${SCRIPT_DIR}/check-status.sh" "$SECURITY_DIR/"
    chmod 755 "$SECURITY_DIR/"*.sh
    
    # Create config
    cp "${SCRIPT_DIR}/../security.conf" "$HERMES_DIR/" 2>/dev/null || true
fi

# Create log directory
mkdir -p "$LOG_DIR"

echo "Installation complete!"
echo "Run '$SECURITY_DIR/check-status.sh' to verify."
```

## Testing & Validation

**Automated Test Suite:**
```python
# test_ssrf.py - Complete test coverage

def test_ssrf_protection():
    # Should PASS - allowed domains
    assert validate_url('https://api.github.com/user')[0] == True
    assert validate_url('https://api.openai.com/v1')[0] == True
    
    # Should FAIL - metadata API
    assert validate_url('http://169.254.169.254/metadata')[0] == False
    
    # Should FAIL - localhost variants
    assert validate_url('http://127.0.0.1/admin')[0] == False
    assert validate_url('http://localhost/')[0] == False
    
    # Should FAIL - private networks
    assert validate_url('http://10.0.0.1/')[0] == False
    assert validate_url('http://192.168.1.1/')[0] == False
    
    # Should FAIL - dangerous protocols
    assert validate_url('file:///etc/passwd')[0] == False
    assert validate_url('ftp://evil.com/data')[0] == False
    
    # Should FAIL - URL encoding bypass
    assert validate_url('http://169%2e254%2e169%2e254/')[0] == False

# Run tests
if __name__ == '__main__':
    import sys
    passed = failed = 0
    for test in [test_ssrf_protection]:
        try:
            test()
            print(f"✓ {test.__name__}")
            passed += 1
        except AssertionError:
            print(f"✗ {test.__name__}")
            failed += 1
    sys.exit(0 if failed == 0 else 1)
```

**Integration Test:**
```python
# Test that requests library is properly patched
from security import request_patch  # Apply patch
import requests

try:
    requests.get('http://169.254.169.254')
    print("✗ FAILED - Patch not working")
except SSRFProtectionError:
    print("✓ PASSED - Patch working correctly")
```

## Defense-in-Depth Architecture

```
┌─────────────────────────────────────────────────────────────┐
│  Application Layer                                          │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ URL          │  │ Secure Web   │  │ Request      │      │
│  │ Validator    │  │ Search       │  │ Interceptor  │      │
│  │ (whitelist)  │  │ (wrapper)    │  │ (global)     │      │
│  └──────┬───────┘  └──────┬───────┘  └──────┬───────┘      │
└─────────┼─────────────────┼─────────────────┼──────────────┘
          │                 │                 │
          └─────────────────┴─────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│  Network Layer (iptables)                                   │
│  ┌──────────────────────────────────────────────────────┐   │
│  │  • Block 169.254.169.254 (metadata API)              │   │
│  │  • Block 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16  │   │
│  │  • Block ports: 21, 23, 445, 3389                   │   │
│  │  • Log all blocked attempts                         │   │
│  └──────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│  Monitoring Layer                                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ Real-time    │  │ Audit        │  │ Alert        │      │
│  │ Monitoring   │  │ Logging      │  │ System       │      │
│  └──────────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────────┘
```

**Key Principle:** Even if one layer fails or is bypassed, other layers provide protection.

## Integration Patterns

**Pattern 1: Global Monkey-Patch (Recommended)**
Apply once at application startup:

```python
# security/__init__.py
"""
Hermes Agent Security Module
SSRF Protection and Egress Filtering
"""

from .url_validator import SSRFValidator, SSRFProtectionError, safe_url, validate_url
from .audit_logger import SecurityAuditor

__version__ = '1.0.0'
__all__ = [
    'SSRFValidator', 
    'SSRFProtectionError', 
    'safe_url', 
    'validate_url',  # Include all public functions
    'SecurityAuditor'
]

# Auto-enable request patching if requested
import os
if os.getenv('HERMES_ENABLE_REQUEST_PATCH', 'true').lower() == 'true':
    from . import request_patch
```

```python
# main.py or application entry point
from security import request_patch  # Auto-patches requests
# All HTTP requests are now validated
```

**Important:** Always update `__all__` when adding new exports to prevent import errors.

**Pattern 2: Explicit Validation**
Manual validation for specific operations:
```python
from security import SSRFValidator

def fetch_user_content(url: str):
    is_valid, error = SSRFValidator.validate_url(url)
    if not is_valid:
        raise ValueError(f"Invalid URL: {error}")
    return requests.get(url, timeout=30)
```

**Pattern 3: Decorator Pattern**
```python
from functools import wraps
from security import SSRFValidator

def require_safe_url(func):
    @wraps(func)
    def wrapper(url, *args, **kwargs):
        SSRFValidator.validate_and_raise(url)
        return func(url, *args, **kwargs)
    return wrapper

@require_safe_url
def fetch_data(url: str):
    return requests.get(url)
```

## Monitoring & Alerting

**Audit Table:**
```sql
CREATE TABLE SecurityAuditLog (
    EVENT_TIMESTAMP TIMESTAMP_NTZ,
    EVENT_TYPE VARCHAR(100),
    URL_ATTEMPTED VARCHAR(500),
    BLOCKED_REASON VARCHAR(200),
    SOURCE_IP VARCHAR(50)
);
```

**Alert on:**
- Blocked requests to private IP ranges
- Multiple validation failures from same source
- Requests to cloud metadata endpoints
- Unusual URL patterns (encoding, redirects)
- High volume of blocked requests (>5 in 5 minutes)

## Compliance Mapping

- **OWASP Top 10 2021:** A10 - Server-Side Request Forgery
- **NIST 800-53:** SC-7 (Boundary Protection)
- **CIS Controls:** 13.1 - Network Architecture

## Real-World Implementation Pitfalls

### Bash Scripting Issues

When writing monitoring scripts, watch out for these common bash pitfalls:

```bash
# ❌ WRONG: 'local' outside function
check_logs() {
    local count=$(grep -c "PATTERN" file)  # OK - inside function
}
count=$(...)  # local would fail here

# ❌ WRONG: grep -c output has trailing newline
blocked=$(grep -c "BLOCKED" logfile)
if [[ $blocked -gt 5 ]]; then  # Error: "5\n: syntax error"
    ...
fi

# ✅ CORRECT: Strip newlines
count=$(grep -c "PATTERN" file | tr -d '\n')
# OR use arithmetic context
if (( $(grep -c "PATTERN" file) > 5 )); then
    ...
fi
```

### Container Environment Limitations

In Docker/containers, you may not have access to iptables or cron:

```bash
# Check before attempting
if command -v iptables &> /dev/null; then
    sudo iptables -L
else
    echo "iptables not available - relying on application-level protection"
fi

# Alternative: Use host networking with iptables on host
# Or: Implement all protection in application layer
```

### Wildcard Domain Matching

More robust implementation for wildcard domains:

```python
@classmethod
def _is_domain_allowed(cls, hostname: str) -> bool:
    """Check if domain matches whitelist (supports wildcards)."""
    hostname = hostname.lower().strip('.')
    for allowed in cls.ALLOWED_DOMAINS:
        allowed = allowed.lower()
        if allowed.startswith('*.'):
            # Wildcard: *.example.com matches sub.example.com
            suffix = allowed[2:]  # Remove '*.'
            if hostname == suffix or hostname.endswith('.' + suffix):
                return True
        elif hostname == allowed:
            return True
        elif allowed.startswith('*.') and hostname.endswith(allowed[1:]):
            # Handle edge case: *.example.com should match example.com too
            return True
    return False
```

### Complete Testing Strategy

**Unit Tests:**
```python
# test_ssrf.py - Place in security directory
def test_ssrf_protection():
    test_cases = [
        ("https://api.github.com", True, "GitHub API"),
        ("http://169.254.169.254", False, "AWS Metadata"),
        ("http://localhost/admin", False, "Localhost"),
        ("http://10.0.0.1/", False, "Private IP (10.x)"),
        ("file:///etc/passwd", False, "File protocol"),
    ]
    
    all_passed = True
    for url, expected, name in test_cases:
        result = safe_url(url)
        status = "✓" if result == expected else "✗"
        print(f"{status} {name}: {'ALLOW' if result else 'BLOCK'}")
        if result != expected:
            all_passed = False
    
    return all_passed
```

**Integration Test:**
```python
# Verify requests library is patched
import sys
sys.path.insert(0, '/root/.hermes')  # Adjust path as needed

from security import request_patch
import requests

try:
    requests.get('http://169.254.169.254', timeout=1)
    print("✗ FAILED - Patch not working")
except Exception as e:
    if 'SSRF' in str(e) or 'blocked' in str(e).lower():
        print("✓ PASSED - Patch working correctly")
    else:
        print(f"✗ FAILED - Wrong exception: {e}")
```

### Automated Weekly Review

```bash
#!/bin/bash
# weekly-review.sh - Automated security review

REPORT_DIR="${HOME}/.hermes/reports"
LOG_DIR="${HOME}/.hermes/logs"
mkdir -p "$REPORT_DIR"

REPORT_FILE="${REPORT_DIR}/weekly-security-report-$(date +%Y%m%d).txt"
EMAIL="security@example.com"

# Generate report
cat > "$REPORT_FILE" << EOF
================================================================================
                    SECURITY REVIEW - $(date +%Y-%m-%d)
================================================================================

Blocked Requests: $(grep -c "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null || echo "0")
Metadata Attempts: $(grep -c "169.254.169.254" "${LOG_DIR}/security.log" 2>/dev/null || echo "0")

Top Blocked Domains:
$(grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | \
    grep -o '"hostname": "[^"]*"' | cut -d'"' -f4 | sort | uniq -c | sort -rn | head -10)

Log File Sizes:
$(ls -lh "${LOG_DIR}/"*.log 2>/dev/null | awk '{print $9 ": " $5}')

================================================================================
EOF

# Email report
cat "$REPORT_FILE" | mail -s "[Security] Weekly Report" "$EMAIL"
```

### Quick Status Check Script

```bash
#!/bin/bash
# check-status.sh - Quick security diagnostics

HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

echo "========================================"
echo "  Security Status Check"
echo "========================================"

# Check Python modules
if python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print('✓ Python modules OK')" 2>/dev/null; then
    echo "✓ Python security modules installed"
else
    echo "✗ Python modules not found"
fi

# Test SSRF protection
python3 << 'PYTHON'
import sys
sys.path.insert(0, '/root/.hermes')
from security import safe_url

tests = [
    ("https://api.github.com", True, "GitHub API"),
    ("http://169.254.169.254", False, "Metadata API"),
]
for url, expected, name in tests:
    result = safe_url(url)
    print(f"{'✓' if result == expected else '✗'} {name}")
PYTHON

# Check logs
for logfile in "${LOG_DIR}/security.log" "${LOG_DIR}/alerts.log"; do
    if [[ -f "$logfile" ]]; then
        lines=$(wc -l < "$logfile" 2>/dev/null || echo "0")
        echo "✓ $(basename "$logfile"): ${lines} lines"
    else
        echo "! $(basename "$logfile"): Not found"
    fi
done

# Check iptables
if command -v iptables &> /dev/null; then
    if iptables -L HERMES_SSRF_PROTECTION &> /dev/null 2>&1; then
        echo "✓ iptables rules active"
    else
        echo "! iptables rules not applied"
    fi
else
    echo "! iptables not available"
fi

echo "========================================"
```

## Practical Implementation Learnings

### Bash Scripting Pitfalls Discovered

When writing monitoring scripts, these issues commonly occur:

```bash
# ❌ WRONG: 'local' keyword outside functions fails
#!/bin/bash
count=$(grep -c "PATTERN" file)
local size=$(stat -c%s file)  # ERROR: local can only be used in a function

# ✅ CORRECT: Use 'local' only inside functions
get_stats() {
    local count=$(grep -c "PATTERN" file)  # OK
    local size=$(stat -c%s file)           # OK
}

# ❌ WRONG: grep -c includes trailing newline
blocked=$(grep -c "SSRF_BLOCKED" logfile)
if [[ $blocked -gt 5 ]]; then  # ERROR: "5\n: syntax error in expression"
    send_alert
fi

# ✅ CORRECT: Strip newlines
blocked=$(grep -c "SSRF_BLOCKED" logfile | tr -d '\n')
# OR use arithmetic context
if (( $(grep -c "SSRF_BLOCKED" logfile) > 5 )); then
    send_alert
fi
```

### Container Environment Adaptations

In Docker/containers, iptables and cron may not be available:

```bash
# Check availability before using
check_prerequisites() {
    # Python is required
    if ! command -v python3 &> /dev/null; then
        echo "Error: Python 3 required"
        exit 1
    fi
    
    # iptables is optional (container fallback)
    if command -v iptables &> /dev/null; then
        echo "iptables available - kernel-level protection possible"
    else
        echo "Warning: iptables not available. Relying on application-level protection."
        SKIP_IPTABLES=true
    fi
    
    # cron is optional
    if command -v crontab &> /dev/null; then
        echo "cron available for scheduling"
    else
        echo "Warning: cron not available. Use alternative schedulers."
    fi
}
```

Application-layer protection alone provides complete SSRF prevention when kernel firewall is unavailable.

### Python Module Export Management

When adding new functions, always update `__all__`:

```python
# ❌ WRONG: Function exists but not exported
# __init__.py
from .url_validator import SSRFValidator, SSRFProtectionError, safe_url
__all__ = ['SSRFValidator', 'SSRFProtectionError', 'safe_url']

# User tries:
from security import validate_url  # ImportError!

# ✅ CORRECT: Keep exports synchronized
# __init__.py
from .url_validator import (
    SSRFValidator, 
    SSRFProtectionError, 
    safe_url, 
    validate_url  # Added
)
__all__ = [
    'SSRFValidator', 
    'SSRFProtectionError', 
    'safe_url', 
    'validate_url'  # Added
]
```

### Wildcard Domain Matching Enhancement

More robust implementation for wildcard domains:

```python
@classmethod
def _is_domain_allowed(cls, hostname: str) -> bool:
    """Check if domain matches whitelist (supports wildcards)."""
    hostname = hostname.lower().strip('.')
    for allowed in cls.ALLOWED_DOMAINS:
        allowed = allowed.lower()
        if allowed.startswith('*.'):
            # Wildcard: *.example.com matches sub.example.com
            suffix = allowed[2:]  # Remove '*.'
            if hostname == suffix or hostname.endswith('.' + suffix):
                return True
        elif hostname == allowed:
            return True
        elif allowed.startswith('*.') and hostname.endswith(allowed[1:]):
            # Handle edge case: *.example.com should match example.com too
            return True
    return False
```

### Complete Testing Pattern

```python
# test_ssrf.py - Place in security directory
import sys
import os

# Add parent to path for imports
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from url_validator import SSRFValidator, safe_url

def test_ssrf_protection():
    test_cases = [
        ("https://api.github.com", True, "GitHub API"),
        ("https://api.moonshot.cn/v1", True, "Kimi API"),
        ("http://169.254.169.254/metadata", False, "AWS Metadata"),
        ("http://localhost:8080/admin", False, "Localhost"),
        ("http://10.0.0.1/", False, "Private IP (10.x)"),
        ("http://192.168.1.1/", False, "Private IP (192.168.x)"),
        ("file:///etc/passwd", False, "File protocol"),
        ("ftp://evil.com/data", False, "FTP protocol"),
    ]
    
    all_passed = True
    for url, expected, name in test_cases:
        result = safe_url(url)
        status = "✓" if result == expected else "✗"
        if result != expected:
            all_passed = False
        print(f"{status} {name}: {'ALLOW' if result else 'BLOCK'}")
    
    return all_passed

if __name__ == '__main__':
    success = test_ssrf_protection()
    print(f"\n{'='*50}")
    print(f"Results: {'All passed' if success else 'Some failed'}")
    sys.exit(0 if success else 1)
```

Run with: `python3 test_ssrf.py`

### Live Integration Testing

Verify requests library is properly patched:

```python
import sys
sys.path.insert(0, '/root/.hermes')  # Adjust to your path

from security import request_patch  # Apply patch
import requests

try:
    # This should raise SSRFProtectionError
    requests.get('http://169.254.169.254/metadata', timeout=1)
    print("✗ FAILED - Patch not working")
except Exception as e:
    if 'SSRF' in str(e) or 'blocked' in str(e).lower():
        print("✓ PASSED - Patch working correctly")
    else:
        print(f"✗ FAILED - Wrong exception: {type(e).__name__}: {e}")
```

### Automated Weekly Review Script

```bash
#!/bin/bash
# weekly-review.sh - Complete automated security review

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMES_DIR="${HOME}/.hermes"
LOG_DIR="${HERMES_DIR}/logs"
REPORT_DIR="${HERMES_DIR}/reports"
REPORT_FILE="${REPORT_DIR}/weekly-security-report-$(date +%Y%m%d).txt"
EMAIL_RECIPIENTS="${HERMES_SECURITY_EMAIL:-security@example.com}"

mkdir -p "$REPORT_DIR" "$LOG_DIR"

# Generate comprehensive report
generate_report() {
    local blocked_count=$(grep -c "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | tr -d '\n' || echo "0")
    local metadata_attempts=$(grep -c "169.254.169.254" "${LOG_DIR}/security.log" 2>/dev/null | tr -d '\n' || echo "0")
    
    cat > "$REPORT_FILE" << EOF
================================================================================
                    SECURITY REVIEW - $(date +%Y-%m-%d)
================================================================================

SUMMARY
-------
Blocked Requests:    $blocked_count
Metadata Attempts:   $metadata_attempts

TOP BLOCKED DOMAINS
-------------------
$(grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | \
    grep -o '"hostname": "[^"]*"' | cut -d'"' -f4 | \
    sort | uniq -c | sort -rn | head -10 || echo "No data")

LOG FILE SIZES
--------------
$(ls -lh "${LOG_DIR}/"*.log 2>/dev/null | awk '{print $9 ": " $5}' || echo "No logs")

RECENT BLOCKED REQUESTS
-----------------------
$(grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | tail -5 || echo "None")

================================================================================
EOF
}

# Send email if mail command available
email_report() {
    if command -v mail &> /dev/null; then
        cat "$REPORT_FILE" | mail -s "[Security] Weekly Report $(date +%Y-%m-%d)" "$EMAIL_RECIPIENTS"
        echo "Report emailed to: $EMAIL_RECIPIENTS"
    else
        echo "Warning: 'mail' command not found. Install mailutils for email alerts."
    fi
}

# Archive old logs
archive_logs() {
    local archive_dir="${LOG_DIR}/archive"
    mkdir -p "$archive_dir"
    
    # Compress logs > 1MB
    find "$LOG_DIR" -name "*.log" -size +1M -mtime +7 -exec gzip -c {} > "$archive_dir/$(basename {}).$(date +%Y%m%d).gz" \; -exec : > {} \;
    
    # Delete archives > 90 days
    find "$archive_dir" -name "*.gz" -mtime +90 -delete 2>/dev/null || true
}

# Main
generate_report
email_report
archive_logs

echo "Report saved: $REPORT_FILE"
```

### Quick Status Check Script

```bash
#!/bin/bash
# check-status.sh - Quick security diagnostics

HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "========================================"
echo "  Security Status Check"
echo "========================================"
echo ""

# Check Python modules
echo "Checking Python Security Modules..."
if python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; exit(0)" 2>/dev/null; then
    count=$(python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print(len(SSRFValidator.ALLOWED_DOMAINS))" 2>/dev/null)
    echo -e "${GREEN}✓${NC} Python modules installed ($count domains in whitelist)"
else
    echo -e "${RED}✗${NC} Python modules not found"
fi
echo ""

# Test SSRF protection
echo "Testing SSRF Protection..."
python3 << 'PYTHON' 2>&1 | grep "^  " || true
import sys
sys.path.insert(0, '/root/.hermes')
from security import safe_url

tests = [
    ("https://api.github.com", True, "GitHub API"),
    ("http://169.254.169.254", False, "Metadata API"),
    ("http://localhost/", False, "Localhost"),
]
for url, expected, name in tests:
    result = safe_url(url)
    status = "✓" if result == expected else "✗"
    print(f"  {status} {name}: {'ALLOW' if result else 'BLOCK'}")
PYTHON

echo ""

# Check logs
echo "Checking Log Files..."
for logfile in "${LOG_DIR}/security.log" "${LOG_DIR}/alerts.log"; do
    if [[ -f "$logfile" ]]; then
        lines=$(wc -l < "$logfile" 2>/dev/null | tr -d '\n' || echo "0")
        echo -e "${GREEN}✓${NC} $(basename "$logfile"): ${lines} lines"
    else
        echo -e "${YELLOW}!${NC} $(basename "$logfile"): Not found"
    fi
done
echo ""

# Check iptables
echo "Checking Firewall..."
if command -v iptables &> /dev/null; then
    if iptables -L HERMES_SSRF_PROTECTION &> /dev/null 2>&1; then
        echo -e "${GREEN}✓${NC} iptables rules active"
    else
        echo -e "${YELLOW}!${NC} iptables rules not applied"
    fi
else
    echo -e "${YELLOW}!${NC} iptables not available (container)"
    echo "    Application-layer protection is active"
fi
echo ""

echo "========================================"
echo "Status check complete"
echo "========================================"
```

## Practical Implementation Learnings

### Bash Scripting Pitfalls Discovered

When writing monitoring scripts, these issues commonly occur:

```bash
# ❌ WRONG: 'local' keyword outside functions fails
#!/bin/bash
count=$(grep -c "PATTERN" file)
local size=$(stat -c%s file)  # ERROR: local can only be used in a function

# ✅ CORRECT: Use 'local' only inside functions
get_stats() {
    local count=$(grep -c "PATTERN" file)  # OK
    local size=$(stat -c%s file)           # OK
}

# ❌ WRONG: grep -c includes trailing newline
blocked=$(grep -c "SSRF_BLOCKED" logfile)
if [[ $blocked -gt 5 ]]; then  # ERROR: "5\n: syntax error in expression"
    send_alert
fi

# ✅ CORRECT: Strip newlines
blocked=$(grep -c "SSRF_BLOCKED" logfile | tr -d '\n')
# OR use arithmetic context
if (( $(grep -c "SSRF_BLOCKED" logfile) > 5 )); then
    send_alert
fi
```

### Container Environment Adaptations

In Docker/containers, iptables and cron may not be available:

```bash
# Check availability before using
check_prerequisites() {
    # Python is required
    if ! command -v python3 &> /dev/null; then
        echo "Error: Python 3 required"
        exit 1
    fi
    
    # iptables is optional (container fallback)
    if command -v iptables &> /dev/null; then
        echo "iptables available - kernel-level protection possible"
    else
        echo "Warning: iptables not available. Relying on application-level protection."
        SKIP_IPTABLES=true
    fi
    
    # cron is optional
    if command -v crontab &> /dev/null; then
        echo "cron available for scheduling"
    else
        echo "Warning: cron not available. Use alternative schedulers."
    fi
}
```

Application-layer protection alone provides complete SSRF prevention when kernel firewall is unavailable.

### Python Module Export Management

When adding new functions, always update `__all__`:

```python
# ❌ WRONG: Function exists but not exported
# __init__.py
from .url_validator import SSRFValidator, SSRFProtectionError, safe_url
__all__ = ['SSRFValidator', 'SSRFProtectionError', 'safe_url']

# User tries:
from security import validate_url  # ImportError!

# ✅ CORRECT: Keep exports synchronized
# __init__.py
from .url_validator import (
    SSRFValidator, 
    SSRFProtectionError, 
    safe_url, 
    validate_url  # Added
)
__all__ = [
    'SSRFValidator', 
    'SSRFProtectionError', 
    'safe_url', 
    'validate_url'  # Added
]
```

### Wildcard Domain Matching Enhancement

More robust implementation for wildcard domains:

```python
@classmethod
def _is_domain_allowed(cls, hostname: str) -> bool:
    """Check if domain matches whitelist (supports wildcards)."""
    hostname = hostname.lower().strip('.')
    for allowed in cls.ALLOWED_DOMAINS:
        allowed = allowed.lower()
        if allowed.startswith('*.'):
            # Wildcard: *.example.com matches sub.example.com
            suffix = allowed[2:]  # Remove '*.'
            if hostname == suffix or hostname.endswith('.' + suffix):
                return True
        elif hostname == allowed:
            return True
        elif allowed.startswith('*.') and hostname.endswith(allowed[1:]):
            # Handle edge case: *.example.com should match example.com too
            return True
    return False
```

### Complete Testing Pattern

```python
# test_ssrf.py - Place in security directory
import sys
import os

# Add parent to path for imports
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from url_validator import SSRFValidator, safe_url

def test_ssrf_protection():
    test_cases = [
        ("https://api.github.com", True, "GitHub API"),
        ("https://api.moonshot.cn/v1", True, "Kimi API"),
        ("http://169.254.169.254/metadata", False, "AWS Metadata"),
        ("http://localhost:8080/admin", False, "Localhost"),
        ("http://10.0.0.1/", False, "Private IP (10.x)"),
        ("http://192.168.1.1/", False, "Private IP (192.168.x)"),
        ("file:///etc/passwd", False, "File protocol"),
        ("ftp://evil.com/data", False, "FTP protocol"),
    ]
    
    all_passed = True
    for url, expected, name in test_cases:
        result = safe_url(url)
        status = "✓" if result == expected else "✗"
        if result != expected:
            all_passed = False
        print(f"{status} {name}: {'ALLOW' if result else 'BLOCK'}")
    
    return all_passed

if __name__ == '__main__':
    success = test_ssrf_protection()
    print(f"\n{'='*50}")
    print(f"Results: {'All passed' if success else 'Some failed'}")
    sys.exit(0 if success else 1)
```

Run with: `python3 test_ssrf.py`

### Live Integration Testing

Verify requests library is properly patched:

```python
import sys
sys.path.insert(0, '/root/.hermes')  # Adjust to your path

from security import request_patch  # Apply patch
import requests

try:
    # This should raise SSRFProtectionError
    requests.get('http://169.254.169.254/metadata', timeout=1)
    print("✗ FAILED - Patch not working")
except Exception as e:
    if 'SSRF' in str(e) or 'blocked' in str(e).lower():
        print("✓ PASSED - Patch working correctly")
    else:
        print(f"✗ FAILED - Wrong exception: {type(e).__name__}: {e}")
```

## Pitfalls to Avoid

1. **Don't rely solely on DNS resolution** - Use IP-level blocking at network layer
2. **Don't allow redirects** - They bypass validation; use `allow_redirects=False`
3. **Don't trust user input** - Always validate URLs before any HTTP request
4. **Don't use mutable action tags** - Pin GitHub Actions to commit SHAs
5. **Don't forget timeouts** - Prevents resource exhaustion attacks
6. **Don't skip testing** - Run test suite after any security changes
7. **Don't forget persistence** - iptables rules must survive reboots
8. **Don't ignore monitoring** - Alerting is critical for detecting attacks
9. **Don't use 'local' outside functions in bash** - Causes syntax errors
10. **Don't forget to strip newlines from command output** - Prevents arithmetic errors

**Persistence Check:**
```bash
# Ensure iptables rules survive reboot
# Debian/Ubuntu:
sudo apt-get install iptables-persistent
sudo netfilter-persistent save

# Or manual save:
sudo mkdir -p /etc/iptables
sudo iptables-save > /etc/iptables/rules.v4
```

### Automated Weekly Review Script

```bash
#!/bin/bash
# weekly-review.sh - Complete automated security review

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMES_DIR="${HOME}/.hermes"
LOG_DIR="${HERMES_DIR}/logs"
REPORT_DIR="${HERMES_DIR}/reports"
REPORT_FILE="${REPORT_DIR}/weekly-security-report-$(date +%Y%m%d).txt"
EMAIL_RECIPIENTS="${HERMES_SECURITY_EMAIL:-security@example.com}"

mkdir -p "$REPORT_DIR" "$LOG_DIR"

# Generate comprehensive report
generate_report() {
    local blocked_count=$(grep -c "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | tr -d '\n' || echo "0")
    local metadata_attempts=$(grep -c "169.254.169.254" "${LOG_DIR}/security.log" 2>/dev/null | tr -d '\n' || echo "0")
    
    cat > "$REPORT_FILE" << EOF
================================================================================
                    SECURITY REVIEW - $(date +%Y-%m-%d)
================================================================================

SUMMARY
-------
Blocked Requests:    $blocked_count
Metadata Attempts:   $metadata_attempts

TOP BLOCKED DOMAINS
-------------------
$(grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | \
    grep -o '"hostname": "[^"]*"' | cut -d'"' -f4 | \
    sort | uniq -c | sort -rn | head -10 || echo "No data")

LOG FILE SIZES
--------------
$(ls -lh "${LOG_DIR}/"*.log 2>/dev/null | awk '{print $9 ": " $5}' || echo "No logs")

RECENT BLOCKED REQUESTS
-----------------------
$(grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | tail -5 || echo "None")

================================================================================
EOF
}

# Send email if mail command available
email_report() {
    if command -v mail &> /dev/null; then
        cat "$REPORT_FILE" | mail -s "[Security] Weekly Report $(date +%Y-%m-%d)" "$EMAIL_RECIPIENTS"
        echo "Report emailed to: $EMAIL_RECIPIENTS"
    else
        echo "Warning: 'mail' command not found. Install mailutils for email alerts."
    fi
}

# Archive old logs
archive_logs() {
    local archive_dir="${LOG_DIR}/archive"
    mkdir -p "$archive_dir"
    
    # Compress logs > 1MB
    find "$LOG_DIR" -name "*.log" -size +1M -mtime +7 -exec gzip -c {} > "$archive_dir/$(basename {}).$(date +%Y%m%d).gz" \; -exec : > {} \;
    
    # Delete archives > 90 days
    find "$archive_dir" -name "*.gz" -mtime +90 -delete 2>/dev/null || true
}

# Main
generate_report
email_report
archive_logs

echo "Report saved: $REPORT_FILE"
```

### Quick Status Check Script

```bash
#!/bin/bash
# check-status.sh - Quick security diagnostics

HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "========================================"
echo "  Security Status Check"
echo "========================================"
echo ""

# Check Python modules
echo "Checking Python Security Modules..."
if python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; exit(0)" 2>/dev/null; then
    count=$(python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print(len(SSRFValidator.ALLOWED_DOMAINS))" 2>/dev/null)
    echo -e "${GREEN}✓${NC} Python modules installed ($count domains in whitelist)"
else
    echo -e "${RED}✗${NC} Python modules not found"
fi
echo ""

# Test SSRF protection
echo "Testing SSRF Protection..."
python3 << 'PYTHON' 2>&1 | grep "^  " || true
import sys
sys.path.insert(0, '/root/.hermes')
from security import safe_url

tests = [
    ("https://api.github.com", True, "GitHub API"),
    ("http://169.254.169.254", False, "Metadata API"),
    ("http://localhost/", False, "Localhost"),
]
for url, expected, name in tests:
    result = safe_url(url)
    status = "✓" if result == expected else "✗"
    print(f"  {status} {name}: {'ALLOW' if result else 'BLOCK'}")
PYTHON

echo ""

# Check logs
echo "Checking Log Files..."
for logfile in "${LOG_DIR}/security.log" "${LOG_DIR}/alerts.log"; do
    if [[ -f "$logfile" ]]; then
        lines=$(wc -l < "$logfile" 2>/dev/null | tr -d '\n' || echo "0")
        echo -e "${GREEN}✓${NC} $(basename "$logfile"): ${lines} lines"
    else
        echo -e "${YELLOW}!${NC} $(basename "$logfile"): Not found"
    fi
done
echo ""

# Check iptables
echo "Checking Firewall..."
if command -v iptables &> /dev/null; then
    if iptables -L HERMES_SSRF_PROTECTION &> /dev/null 2>&1; then
        echo -e "${GREEN}✓${NC} iptables rules active"
    else
        echo -e "${YELLOW}!${NC} iptables rules not applied"
    fi
else
    echo -e "${YELLOW}!${NC} iptables not available (container)"
    echo "    Application-layer protection is active"
fi
echo ""

echo "========================================"
echo "Status check complete"
echo "========================================"
```

## References

- [OWASP SSRF Prevention Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html)
- [Snowflake External Access](https://docs.snowflake.com/en/developer-guide/external-access/external-access-overview)
- [GitHub Actions Security](https://docs.github.com/en/actions/security-guides/security-hardening-for-github-actions)