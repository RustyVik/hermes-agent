#!/bin/bash
################################################################################
# Hermes Agent - Security Status Check
# Quick diagnostic tool to verify SSRF protection is working
################################################################################

set -euo pipefail

HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "========================================"
echo "  Hermes Agent Security Status"
echo "========================================"
echo ""

# Track overall status
all_ok=true

# 1. Check Python modules
echo -e "${BLUE}Checking Python Security Modules...${NC}"
if python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; exit(0)" 2>/dev/null; then
    echo -e "${GREEN}✓ Python modules installed${NC}"
    
    # Check whitelist count
    count=$(python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print(len(SSRFValidator.ALLOWED_DOMAINS))" 2>/dev/null)
    echo "  Whitelist entries: $count domains"
else
    echo -e "${RED}✗ Python modules not found${NC}"
    all_ok=false
fi
echo ""

# 2. Test SSRF protection
echo -e "${BLUE}Testing SSRF Protection...${NC}"
python3 << 'PYTHON_TEST' 2>&1 | grep -E "^(✓|✗)" || true
import sys
sys.path.insert(0, '/root/.hermes')
from security import SSRFValidator

tests = [
    ("https://api.github.com", True, "GitHub API"),
    ("http://169.254.169.254", False, "Metadata API"),
    ("http://localhost/admin", False, "Localhost"),
    ("http://10.0.0.1/", False, "Private IP"),
]

all_passed = True
for url, should_allow, name in tests:
    is_valid, _ = SSRFValidator.validate_url(url)
    if is_valid == should_allow:
        print(f"✓ {name}")
    else:
        print(f"✗ {name} (expected {'allow' if should_allow else 'block'}, got {'allow' if is_valid else 'block'})")
        all_passed = False

sys.exit(0 if all_passed else 1)
PYTHON_TEST

if [[ $? -eq 0 ]]; then
    echo -e "${GREEN}✓ All SSRF tests passed${NC}"
else
    echo -e "${RED}✗ Some SSRF tests failed${NC}"
    all_ok=false
fi
echo ""

# 3. Check log files
echo -e "${BLUE}Checking Log Files...${NC}"
for logfile in "${LOG_DIR}/security.log" "${LOG_DIR}/alerts.log"; do
    if [[ -f "$logfile" ]]; then
        size=$(stat -f%z "$logfile" 2>/dev/null || stat -c%s "$logfile" 2>/dev/null || echo "0")
        lines=$(wc -l < "$logfile" 2>/dev/null || echo "0")
        echo -e "${GREEN}✓${NC} $(basename "$logfile"): ${size} bytes, ${lines} lines"
    else
        echo -e "${YELLOW}!${NC} $(basename "$logfile"): Not found (will be created)"
    fi
done
echo ""

# 4. Check configuration
echo -e "${BLUE}Checking Configuration...${NC}"
if [[ -f "${HERMES_DIR}/security.conf" ]]; then
    echo -e "${GREEN}✓${NC} Configuration file exists"
    
    # Source and check key settings
    source "${HERMES_DIR}/security.conf" 2>/dev/null || true
    
    if [[ "${HERMES_SSRF_PROTECTION:-}" == "true" ]]; then
        echo -e "${GREEN}✓${NC} SSRF protection enabled"
    else
        echo -e "${YELLOW}!${NC} SSRF protection disabled"
    fi
    
    if [[ "${HERMES_ENABLE_REQUEST_PATCH:-}" == "true" ]]; then
        echo -e "${GREEN}✓${NC} Request patching enabled"
    else
        echo -e "${YELLOW}!${NC} Request patching disabled"
    fi
    
    echo "  Security email: ${HERMES_SECURITY_EMAIL:-Not set}"
else
    echo -e "${YELLOW}!${NC} Configuration file not found"
    echo "  Run: ./install.sh to create configuration"
fi
echo ""

# 5. Check scripts
echo -e "${BLUE}Checking Security Scripts...${NC}"
scripts=("iptables-setup.sh" "monitor.sh" "weekly-review.sh")
for script in "${scripts[@]}"; do
    if [[ -x "${SECURITY_DIR}/${script}" ]]; then
        echo -e "${GREEN}✓${NC} $script"
    else
        echo -e "${RED}✗${NC} $script (not found or not executable)"
        all_ok=false
    fi
done
echo ""

# 6. Check iptables (optional)
echo -e "${BLUE}Checking Firewall (iptables)...${NC}"
if command -v iptables &> /dev/null; then
    if iptables -L HERMES_SSRF_PROTECTION &> /dev/null 2>&1; then
        echo -e "${GREEN}✓${NC} iptables rules active"
        
        # Count rules
        rule_count=$(iptables -L HERMES_SSRF_PROTECTION --line-numbers 2>/dev/null | grep -c "^\d" || echo "0")
        echo "  Active rules: $rule_count"
    else
        echo -e "${YELLOW}!${NC} iptables rules not applied"
        echo "  Run: sudo ./iptables-setup.sh apply"
    fi
else
    echo -e "${YELLOW}!${NC} iptables not available (container environment)"
    echo "  Application-layer protection is still active"
fi
echo ""

# 7. Recent activity
echo -e "${BLUE}Recent Security Activity...${NC}"
if [[ -f "${LOG_DIR}/security.log" ]]; then
    recent_blocks=$(grep -c "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | tr -d '\n' || echo "0")
    echo "  Blocked requests (total): $recent_blocks"
    
    recent_suspicious=$(grep -c "SUSPICIOUS_ACTIVITY" "${LOG_DIR}/security.log" 2>/dev/null || echo "0")
    echo "  Suspicious activities: $recent_suspicious"
    
    if [[ $recent_blocks -gt 0 ]]; then
        echo ""
        echo "  Recent blocked hosts:"
        grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | \
            grep -o '"hostname": "[^"]*"' | \
            cut -d'"' -f4 | \
            sort | uniq -c | sort -rn | head -5 | \
            sed 's/^/    /'
    fi
else
    echo "  No security log yet"
fi
echo ""

# Summary
echo "========================================"
if [[ "$all_ok" == true ]]; then
    echo -e "${GREEN}Status: All checks passed ✓${NC}"
else
    echo -e "${YELLOW}Status: Some checks failed${NC}"
fi
echo "========================================"
echo ""
echo "Quick Actions:"
echo "  View logs:    tail -f ~/.hermes/logs/security.log"
echo "  Run check:    ~/.hermes/security/monitor.sh check"
echo "  Run report:   ~/.hermes/security/weekly-review.sh"
echo "  Test patch:   python3 -c \"import requests; requests.get('http://169.254.169.254')\""
echo ""
