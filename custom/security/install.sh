#!/bin/bash
################################################################################
# Hermes Agent Security Module - Installation Script
#
# This script installs and configures SSRF protection for the Hermes Agent.
#
# Usage:
#   ./install.sh [full|python-only|iptables-only|monitor-only]
#
# Installation Types:
#   full          - Install everything (default)
#   python-only   - Install only Python security modules
#   iptables-only - Install only iptables firewall rules
#   monitor-only  - Install only monitoring scripts
#
################################################################################

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMES_DIR="${HOME}/.hermes"
SECURITY_DIR="${HERMES_DIR}/security"
LOG_DIR="${HERMES_DIR}/logs"

# Parse arguments
INSTALL_TYPE="${1:-full}"
SKIP_IPTABLES=false
SKIP_PYTHON=false
SKIP_MONITOR=false

case "$INSTALL_TYPE" in
    python-only)
        SKIP_IPTABLES=true
        SKIP_MONITOR=true
        ;;
    iptables-only)
        SKIP_PYTHON=true
        SKIP_MONITOR=true
        ;;
    monitor-only)
        SKIP_PYTHON=true
        SKIP_IPTABLES=true
        ;;
    full)
        ;;
    *)
        echo -e "${RED}Unknown installation type: $INSTALL_TYPE${NC}"
        echo "Use: full, python-only, iptables-only, or monitor-only"
        exit 1
        ;;
esac

# Print banner
print_banner() {
    echo "========================================"
    echo "  Hermes Agent Security Setup"
    echo "========================================"
    echo ""
    echo "Installation type: $INSTALL_TYPE"
    echo ""
}

# Check prerequisites
check_prerequisites() {
    echo -e "${BLUE}Checking prerequisites...${NC}"
    
    # Check Python
    if ! command -v python3 &> /dev/null; then
        echo -e "${RED}Error: Python 3 is required${NC}"
        exit 1
    fi
    echo "✓ Python 3 found"
    
    # Check iptables (optional for python-only)
    if [[ "$SKIP_IPTABLES" == "false" ]]; then
        if ! command -v iptables &> /dev/null; then
            echo -e "${YELLOW}Warning: iptables not found. Firewall rules will be skipped.${NC}"
            SKIP_IPTABLES=true
        else
            echo "✓ iptables found"
        fi
    fi
    
    # Create directories
    mkdir -p "$LOG_DIR"
    echo "✓ Log directory created"
    
    echo ""
}

# Install Python modules
install_python() {
    if [[ "$SKIP_PYTHON" == "true" ]]; then
        return
    fi
    
    echo -e "${BLUE}Installing Python security modules...${NC}"
    
    # Check if security module files exist
    local required_files=(
        "__init__.py"
        "url_validator.py"
        "web_search_secure.py"
        "request_patch.py"
        "audit_logger.py"
    )
    
    for file in "${required_files[@]}"; do
        if [[ ! -f "${SCRIPT_DIR}/${file}" ]]; then
            echo -e "${RED}Error: Missing required file: $file${NC}"
            exit 1
        fi
    done
    
    # Ensure security directory exists
    mkdir -p "$SECURITY_DIR"
    
    # Copy Python modules
    cp "${SCRIPT_DIR}/"*.py "$SECURITY_DIR/"
    echo "✓ Python modules installed to $SECURITY_DIR"
    
    # Set permissions
    chmod 644 "$SECURITY_DIR/"*.py
    
    # Create __init__.py if not exists
    if [[ ! -f "$SECURITY_DIR/__init__.py" ]]; then
        touch "$SECURITY_DIR/__init__.py"
    fi
    
    # Test import
    echo "Testing Python module import..."
    if python3 -c "import sys; sys.path.insert(0, '$HERMES_DIR'); from security import SSRFValidator; print('Module loaded successfully')" 2>/dev/null; then
        echo "✓ Python modules working"
    else
        echo -e "${YELLOW}Warning: Could not verify Python module import${NC}"
    fi
    
    # Run tests
    echo "Running security tests..."
    if python3 "${SCRIPT_DIR}/test_ssrf.py" 2>/dev/null; then
        echo "✓ All security tests passed"
    else
        echo -e "${YELLOW}Warning: Some tests failed${NC}"
    fi
    
    echo ""
}

# Install iptables rules
install_iptables() {
    if [[ "$SKIP_IPTABLES" == "true" ]]; then
        return
    fi
    
    echo -e "${BLUE}Installing iptables firewall rules...${NC}"
    
    if [[ ! -f "${SCRIPT_DIR}/iptables-setup.sh" ]]; then
        echo -e "${RED}Error: iptables-setup.sh not found${NC}"
        exit 1
    fi
    
    # Copy script
    cp "${SCRIPT_DIR}/iptables-setup.sh" "$SECURITY_DIR/"
    chmod 755 "$SECURITY_DIR/iptables-setup.sh"
    echo "✓ iptables script installed"
    
    # Check if running as root for iptables
    if [[ $EUID -eq 0 ]]; then
        echo "Applying iptables rules..."
        "$SECURITY_DIR/iptables-setup.sh" apply || {
            echo -e "${YELLOW}Warning: Could not apply iptables rules${NC}"
        }
    else
        echo -e "${YELLOW}Note: Not running as root. iptables rules will not be applied.${NC}"
        echo "To apply rules manually, run:"
        echo "  sudo $SECURITY_DIR/iptables-setup.sh apply"
    fi
    
    echo ""
}

# Install monitoring
install_monitor() {
    if [[ "$SKIP_MONITOR" == "true" ]]; then
        return
    fi
    
    echo -e "${BLUE}Installing monitoring scripts...${NC}"
    
    if [[ ! -f "${SCRIPT_DIR}/monitor.sh" ]]; then
        echo -e "${RED}Error: monitor.sh not found${NC}"
        exit 1
    fi
    
    # Copy script
    cp "${SCRIPT_DIR}/monitor.sh" "$SECURITY_DIR/"
    chmod 755 "$SECURITY_DIR/monitor.sh"
    echo "✓ Monitoring script installed"
    
    # Create systemd service file (optional)
    if command -v systemctl &> /dev/null && [[ -d /etc/systemd/system ]]; then
        echo "Creating systemd service..."
        
        cat > /tmp/hermes-security-monitor.service << EOF
[Unit]
Description=Hermes Agent Security Monitor
After=network.target

[Service]
Type=simple
User=$USER
ExecStart=$SECURITY_DIR/monitor.sh daemon
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
        
        echo "Systemd service created at /tmp/hermes-security-monitor.service"
        echo "To install:"
        echo "  sudo cp /tmp/hermes-security-monitor.service /etc/systemd/system/"
        echo "  sudo systemctl enable hermes-security-monitor"
        echo "  sudo systemctl start hermes-security-monitor"
    fi
    
    echo ""
}

# Create configuration
create_config() {
    echo -e "${BLUE}Creating configuration...${NC}"
    
    local config_file="${HERMES_DIR}/security.conf"
    
    cat > "$config_file" << 'EOF'
# Hermes Agent Security Configuration
# This file is sourced by the security modules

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
EOF
    
    echo "✓ Configuration file created: $config_file"
    
    # Add to shell profile for auto-loading
    local profile_file=""
    if [[ -f "${HOME}/.bashrc" ]]; then
        profile_file="${HOME}/.bashrc"
    elif [[ -f "${HOME}/.zshrc" ]]; then
        profile_file="${HOME}/.zshrc"
    fi
    
    if [[ -n "$profile_file" ]]; then
        if ! grep -q "hermes/security.conf" "$profile_file" 2>/dev/null; then
            echo "" >> "$profile_file"
            echo "# Hermes Agent Security Configuration" >> "$profile_file"
            echo "source ${HERMES_DIR}/security.conf 2>/dev/null || true" >> "$profile_file"
            echo "✓ Added to $profile_file"
        fi
    fi
    
    echo ""
}

# Print summary
print_summary() {
    echo "========================================"
    echo -e "${GREEN}Installation Complete!${NC}"
    echo "========================================"
    echo ""
    echo "Installed components:"
    
    if [[ "$SKIP_PYTHON" == "false" ]]; then
        echo "  ✓ Python security modules"
        echo "    Location: $SECURITY_DIR"
        echo "    Files:"
        ls -1 "$SECURITY_DIR/"*.py 2>/dev/null | sed 's/^/      - /'
        echo ""
    fi
    
    if [[ "$SKIP_IPTABLES" == "false" ]]; then
        echo "  ✓ iptables firewall script"
        echo "    Location: $SECURITY_DIR/iptables-setup.sh"
        echo "    Usage: sudo $SECURITY_DIR/iptables-setup.sh [apply|test|reset|status]"
        echo ""
    fi
    
    if [[ "$SKIP_MONITOR" == "false" ]]; then
        echo "  ✓ Monitoring script"
        echo "    Location: $SECURITY_DIR/monitor.sh"
        echo "    Usage: $SECURITY_DIR/monitor.sh [daemon|check|report|status]"
        echo ""
    fi
    
    echo "Configuration:"
    echo "  File: ${HERMES_DIR}/security.conf"
    echo "  Logs: $LOG_DIR"
    echo ""
    echo "Next steps:"
    
    if [[ "$SKIP_IPTABLES" == "false" && $EUID -ne 0 ]]; then
        echo "  1. Apply iptables rules (requires root):"
        echo "     sudo $SECURITY_DIR/iptables-setup.sh apply"
        echo ""
    fi
    
    echo "  2. Test the protection:"
    echo "     python3 -c \"from security import SSRFValidator; print(SSRFValidator.validate_url('http://169.254.169.254'))\""
    echo ""
    
    echo "  3. Start monitoring (optional):"
    echo "     $SECURITY_DIR/monitor.sh daemon"
    echo ""
    
    echo "  4. Verify installation:"
    if [[ "$SKIP_IPTABLES" == "false" ]]; then
        echo "     sudo $SECURITY_DIR/iptables-setup.sh verify"
    fi
    echo "     $SECURITY_DIR/monitor.sh check"
    echo ""
    
    echo "Documentation:"
    echo "  ~/.hermes/PSMT/docs/hermes-agent-ssrf-protection.md"
    echo ""
}

# Main installation
main() {
    print_banner
    check_prerequisites
    install_python
    install_iptables
    install_monitor
    create_config
    print_summary
}

# Run installation
main "$@"
