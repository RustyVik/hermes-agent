#!/bin/bash
################################################################################
# Hermes Agent - SSRF Protection Firewall Rules
# 
# This script sets up strict egress filtering to prevent SSRF attacks.
# It blocks access to:
#   - Cloud metadata APIs (169.254.169.254, etc.)
#   - Private/internal IP ranges
#   - Dangerous protocols (FTP, Telnet, etc.)
#
# Usage:
#   sudo ./iptables-setup.sh [apply|test|reset|status]
#
# Commands:
#   apply  - Apply all security rules (default)
#   test   - Test mode (shows what would be applied)
#   reset  - Remove all custom rules
#   status - Show current rules
#
# Requirements:
#   - Root privileges
#   - iptables installed
################################################################################

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
HERMES_CHAIN="HERMES_SSRF_PROTECTION"
LOG_PREFIX="HERMES_EGRESS_BLOCKED: "

# Blocked networks (SSRF prevention)
BLOCKED_NETWORKS=(
    "169.254.0.0/16"      # Link-local (AWS/Azure/GCP metadata)
    "10.0.0.0/8"          # RFC1918 - Private
    "172.16.0.0/12"       # RFC1918 - Private
    "192.168.0.0/16"      # RFC1918 - Private
    "100.64.0.0/10"       # Carrier-grade NAT (AWS VPC DNS)
    "127.0.0.0/8"         # Loopback
    "192.0.0.0/24"        # IETF Protocol Assignments
    "192.0.2.0/24"        # TEST-NET-1
    "198.18.0.0/15"       # Benchmark testing
    "198.51.100.0/24"     # TEST-NET-2
    "203.0.113.0/24"      # TEST-NET-3
    "224.0.0.0/4"         # Multicast
    "240.0.0.0/4"         # Reserved
)

# Specific dangerous IPs
BLOCKED_IPS=(
    "169.254.169.254"     # AWS/Azure/GCP metadata API
    "169.254.170.2"       # AWS ECS metadata
    "192.0.0.1"           # AWS Lambda runtime API
    "100.64.0.1"          # AWS VPC DNS
    "0.0.0.0"             # Any/unspecified
)

# Dangerous ports to block
DANGEROUS_PORTS=(
    21      # FTP
    23      # Telnet
    25      # SMTP
    110     # POP3
    143     # IMAP
    445     # SMB/CIFS
    3389    # RDP
    5432    # PostgreSQL (if not needed)
    3306    # MySQL (if not needed)
    27017   # MongoDB (if not needed)
    6379    # Redis (if not needed)
    9200    # Elasticsearch (if not needed)
)

# Allowed ports
ALLOWED_PORTS=(
    53      # DNS
    80      # HTTP
    443     # HTTPS
    123     # NTP (time sync)
)

# Function to check if running as root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}Error: This script must be run as root${NC}"
        echo "Please run: sudo $0"
        exit 1
    fi
}

# Function to check if iptables is installed
check_iptables() {
    if ! command -v iptables &> /dev/null; then
        echo -e "${RED}Error: iptables is not installed${NC}"
        exit 1
    fi
}

# Function to print banner
print_banner() {
    echo "========================================"
    echo "  Hermes Agent - SSRF Protection Setup"
    echo "========================================"
    echo ""
}

# Function to show current status
show_status() {
    echo -e "${YELLOW}Current iptables OUTPUT chain:${NC}"
    iptables -L OUTPUT -n --line-numbers | head -20
    echo ""
    
    if iptables -L "$HERMES_CHAIN" &> /dev/null; then
        echo -e "${YELLOW}Hermes protection chain exists:${NC}"
        iptables -L "$HERMES_CHAIN" -n --line-numbers
    else
        echo -e "${YELLOW}Hermes protection chain not found${NC}"
    fi
}

# Function to reset (remove) all custom rules
reset_rules() {
    echo -e "${YELLOW}Removing all Hermes security rules...${NC}"
    
    # Remove reference from OUTPUT chain if exists
    if iptables -L OUTPUT -n | grep -q "$HERMES_CHAIN"; then
        # Find and delete the rule referencing our chain
        local line=$(iptables -L OUTPUT --line-numbers -n | grep "$HERMES_CHAIN" | awk '{print $1}')
        if [[ -n "$line" ]]; then
            iptables -D OUTPUT "$line"
            echo "✓ Removed reference from OUTPUT chain"
        fi
    fi
    
    # Flush and delete our chain if exists
    if iptables -L "$HERMES_CHAIN" &> /dev/null; then
        iptables -F "$HERMES_CHAIN" 2>/dev/null || true
        iptables -X "$HERMES_CHAIN" 2>/dev/null || true
        echo "✓ Removed $HERMES_CHAIN chain"
    fi
    
    echo -e "${GREEN}All Hermes security rules have been removed${NC}"
    echo ""
    echo "Note: Default iptables rules remain. To completely flush:"
    echo "  sudo iptables -F"
    echo "  sudo iptables -X"
}

# Function to create the protection rules
apply_rules() {
    local test_mode=${1:-false}
    
    if [[ "$test_mode" == "true" ]]; then
        echo -e "${YELLOW}TEST MODE - Showing what would be applied:${NC}"
        echo ""
    else
        echo -e "${YELLOW}Applying SSRF protection rules...${NC}"
    fi
    
    # Commands array for test mode
    local cmds=()
    
    # Create or flush custom chain
    if ! iptables -L "$HERMES_CHAIN" &> /dev/null; then
        cmds+=("iptables -N $HERMES_CHAIN")
    else
        cmds+=("iptables -F $HERMES_CHAIN")
    fi
    
    # Add reference to OUTPUT chain if not exists
    if ! iptables -L OUTPUT -n | grep -q "$HERMES_CHAIN"; then
        # Insert at position 1 (after any established connections)
        cmds+=("iptables -I OUTPUT 1 -j $HERMES_CHAIN")
    fi
    
    # Block specific dangerous IPs first
    for ip in "${BLOCKED_IPS[@]}"; do
        cmds+=("iptables -A $HERMES_CHAIN -d $ip -j DROP -m comment --comment 'SSRF: Block metadata/internal IP'")
    done
    
    # Block private networks
    for network in "${BLOCKED_NETWORKS[@]}"; do
        cmds+=("iptables -A $HERMES_CHAIN -d $network -j DROP -m comment --comment 'SSRF: Block private network $network'")
    done
    
    # Block dangerous ports
    for port in "${DANGEROUS_PORTS[@]}"; do
        cmds+=("iptables -A $HERMES_CHAIN -p tcp --dport $port -j DROP -m comment --comment 'SSRF: Block dangerous port $port'")
        cmds+=("iptables -A $HERMES_CHAIN -p udp --dport $port -j DROP -m comment --comment 'SSRF: Block dangerous port $port'")
    done
    
    # Allow DNS
    cmds+=("iptables -A $HERMES_CHAIN -p udp --dport 53 -j ACCEPT -m comment --comment 'Allow DNS'")
    cmds+=("iptables -A $HERMES_CHAIN -p tcp --dport 53 -j ACCEPT -m comment --comment 'Allow DNS'")
    
    # Allow HTTP/HTTPS
    cmds+=("iptables -A $HERMES_CHAIN -p tcp --dport 80 -j ACCEPT -m comment --comment 'Allow HTTP'")
    cmds+=("iptables -A $HERMES_CHAIN -p tcp --dport 443 -j ACCEPT -m comment --comment 'Allow HTTPS'")
    
    # Allow NTP (time sync)
    cmds+=("iptables -A $HERMES_CHAIN -p udp --dport 123 -j ACCEPT -m comment --comment 'Allow NTP'")
    
    # Log dropped packets (optional but recommended)
    cmds+=("iptables -A $HERMES_CHAIN -j LOG --log-prefix '$LOG_PREFIX' --log-level 4 -m limit --limit 10/min -m comment --comment 'Log blocked packets'")
    
    # Execute or print commands
    if [[ "$test_mode" == "true" ]]; then
        echo "Commands that would be executed:"
        echo "================================"
        for cmd in "${cmds[@]}"; do
            echo "$cmd"
        done
    else
        for cmd in "${cmds[@]}"; do
            eval "$cmd"
            echo "✓ $cmd"
        done
        
        # Save rules (for persistence across reboots)
        save_rules
        
        echo ""
        echo -e "${GREEN}SSRF protection rules applied successfully!${NC}"
        echo ""
        echo "Blocked networks:"
        for network in "${BLOCKED_NETWORKS[@]}"; do
            echo "  - $network"
        done
        echo ""
        echo "Blocked ports:"
        for port in "${DANGEROUS_PORTS[@]}"; do
            echo "  - $port"
        done
        echo ""
        echo "To verify: sudo iptables -L $HERMES_CHAIN -n"
    fi
}

# Function to save rules for persistence
save_rules() {
    echo ""
    echo -e "${YELLOW}Saving rules for persistence...${NC}"
    
    # Try different methods based on OS
    if command -v netfilter-persistent &> /dev/null; then
        # Debian/Ubuntu
        netfilter-persistent save
        echo "✓ Rules saved with netfilter-persistent"
    elif command -v iptables-save &> /dev/null; then
        # Generic - save to file
        mkdir -p /etc/iptables
        iptables-save > /etc/iptables/rules.v4
        echo "✓ Rules saved to /etc/iptables/rules.v4"
        
        # Create restore script if it doesn't exist
        if [[ ! -f /etc/network/if-pre-up.d/iptables ]]; then
            cat > /etc/network/if-pre-up.d/iptables << 'EOF'
#!/bin/bash
iptables-restore < /etc/iptables/rules.v4
EOF
            chmod +x /etc/network/if-pre-up.d/iptables
            echo "✓ Created restore script"
        fi
    fi
}

# Function to test the rules
test_rules() {
    echo -e "${YELLOW}Testing SSRF protection rules...${NC}"
    echo ""
    
    local tests_passed=0
    local tests_failed=0
    
    # Test 1: Metadata API should be unreachable
    echo "Test 1: Metadata API (169.254.169.254) should be blocked"
    if timeout 2 curl -s -m 1 http://169.254.169.254/ 2>&1 | grep -q "timeout\|refused\|No route\|error"; then
        echo -e "${GREEN}  ✓ PASSED - Metadata API blocked${NC}"
        ((tests_passed++))
    else
        echo -e "${RED}  ✗ FAILED - Metadata API accessible${NC}"
        ((tests_failed++))
    fi
    
    # Test 2: localhost should be unreachable
    echo "Test 2: localhost (127.0.0.1) should be blocked"
    if timeout 2 curl -s -m 1 http://127.0.0.1:8080/ 2>&1 | grep -q "timeout\|refused\|No route\|error"; then
        echo -e "${GREEN}  ✓ PASSED - localhost blocked${NC}"
        ((tests_passed++))
    else
        echo -e "${RED}  ✗ FAILED - localhost accessible${NC}"
        ((tests_failed++))
    fi
    
    # Test 3: External HTTPS should work
    echo "Test 3: External HTTPS (github.com) should work"
    if curl -s -m 5 -I https://github.com | grep -q "HTTP"; then
        echo -e "${GREEN}  ✓ PASSED - External HTTPS working${NC}"
        ((tests_passed++))
    else
        echo -e "${RED}  ✗ FAILED - External HTTPS blocked${NC}"
        ((tests_failed++))
    fi
    
    # Test 4: DNS resolution should work
    echo "Test 4: DNS resolution should work"
    if nslookup github.com > /dev/null 2>&1; then
        echo -e "${GREEN}  ✓ PASSED - DNS working${NC}"
        ((tests_passed++))
    else
        echo -e "${RED}  ✗ FAILED - DNS blocked${NC}"
        ((tests_failed++))
    fi
    
    echo ""
    echo "================================"
    echo "Test Results: $tests_passed passed, $tests_failed failed"
    
    if [[ $tests_failed -gt 0 ]]; then
        echo -e "${YELLOW}Warning: Some tests failed. Review the rules.${NC}"
        return 1
    else
        echo -e "${GREEN}All tests passed!${NC}"
        return 0
    fi
}

# Main function
main() {
    print_banner
    
    # Check requirements
    check_root
    check_iptables
    
    # Parse command
    local command="${1:-apply}"
    
    case "$command" in
        apply)
            apply_rules false
            echo ""
            test_rules
            ;;
        test)
            apply_rules true
            ;;
        reset)
            reset_rules
            ;;
        status)
            show_status
            ;;
        verify)
            test_rules
            ;;
        help|--help|-h)
            echo "Usage: $0 [apply|test|reset|status|verify|help]"
            echo ""
            echo "Commands:"
            echo "  apply   - Apply all SSRF protection rules (default)"
            echo "  test    - Show what rules would be applied (dry run)"
            echo "  reset   - Remove all Hermes security rules"
            echo "  status  - Show current iptables status"
            echo "  verify  - Test that protection is working"
            echo "  help    - Show this help message"
            echo ""
            echo "Examples:"
            echo "  sudo $0 apply    # Apply protection"
            echo "  sudo $0 test     # Preview changes"
            echo "  sudo $0 reset    # Remove protection"
            ;;
        *)
            echo -e "${RED}Unknown command: $command${NC}"
            echo "Use '$0 help' for usage information"
            exit 1
            ;;
    esac
}

# Run main function
main "$@"
