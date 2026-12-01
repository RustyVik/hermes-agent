#!/bin/bash
################################################################################
# Hermes Agent - Security Monitoring Script
#
# This script monitors for SSRF attempts and suspicious network activity.
# It can run as a daemon or be called periodically via cron.
#
# Usage:
#   ./monitor.sh [daemon|check|report|install-cron]
#
# Commands:
#   daemon       - Run continuously monitoring logs
#   check        - Single check of recent activity
#   report       - Generate security report
#   install-cron - Install cron job for periodic checks
#
################################################################################

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="${HOME}/.hermes/logs"
SECURITY_LOG="${LOG_DIR}/security.log"
ALERT_LOG="${LOG_DIR}/alerts.log"
MONITOR_PID_FILE="${LOG_DIR}/monitor.pid"
ALERT_EMAIL="${HERMES_SECURITY_EMAIL:-security@pricesmart.com}"
SLACK_WEBHOOK="${HERMES_SLACK_WEBHOOK:-}"

# Thresholds
BLOCK_THRESHOLD=5           # Alert after 5 blocked requests in window
BLOCK_WINDOW_MINUTES=5      # Time window for threshold
METADATA_ALERT_IMMEDIATE=1  # Immediate alert on metadata access attempt

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Ensure log directory exists
mkdir -p "$LOG_DIR"

# Logging function
log() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    echo -e "${timestamp} [${level}] ${message}" | tee -a "$SECURITY_LOG"
    
    # Also log to system
    logger -t hermes-security "[${level}] ${message}"
}

# Alert function
send_alert() {
    local severity="$1"
    local title="$2"
    local message="$3"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    # Log to alert log
    {
        echo "========================================"
        echo "Timestamp: $timestamp"
        echo "Severity: $severity"
        echo "Title: $title"
        echo "Message: $message"
        echo "========================================"
        echo ""
    } >> "$ALERT_LOG"
    
    # Email alert (if mail command available)
    if command -v mail &> /dev/null; then
        echo "$message" | mail -s "[HERMES SECURITY] $severity: $title" "$ALERT_EMAIL" || true
    fi
    
    # Slack alert (if webhook configured)
    if [[ -n "$SLACK_WEBHOOK" && -x "$(command -v curl)" ]]; then
        local payload
        payload=$(cat <<EOF
{
    "text": "Hermes Security Alert",
    "attachments": [
        {
            "color": "$([[ "$severity" == "CRITICAL" ]] && echo "danger" || echo "warning")",
            "title": "$title",
            "text": "$message",
            "footer": "Hermes Agent Security",
            "ts": $(date +%s)
        }
    ]
}
EOF
)
        curl -s -X POST -H 'Content-type: application/json' \
            --data "$payload" "$SLACK_WEBHOOK" > /dev/null || true
    fi
    
    # Console output
    echo -e "${RED}[ALERT] $severity: $title${NC}"
    echo "$message"
}

# Check kernel log for blocked egress attempts
check_kernel_log() {
    local since_minutes="${1:-5}"
    local count=0
    
    if [[ -f /var/log/kern.log ]]; then
        # Count blocked attempts in time window
        count=$(grep "HERMES_EGRESS_BLOCKED" /var/log/kern.log 2>/dev/null | \
            tail -100 | \
            awk -v since="$since_minutes" '
                BEGIN { cutoff = systime() - since * 60 }
                {
                    # Parse syslog date (simplified)
                    if ($0 ~ /Blocked/) count++
                }
                END { print count+0 }
            ')
    fi
    
    # Check dmesg as fallback
    if [[ $count -eq 0 ]] && command -v dmesg &> /dev/null; then
        count=$(dmesg | grep "HERMES_EGRESS_BLOCKED" | tail -50 | wc -l)
    fi
    
    echo "$count"
}

# Check security log for blocked requests
check_security_log() {
    local since_minutes="${1:-5}"
    local cutoff_time
    cutoff_time=$(date -d "${since_minutes} minutes ago" '+%Y-%m-%dT%H:%M' 2>/dev/null || echo "")
    
    if [[ -z "$cutoff_time" ]]; then
        # macOS date command compatibility
        cutoff_time=$(date -v-${since_minutes}M '+%Y-%m-%dT%H:%M' 2>/dev/null || echo "")
    fi
    
    if [[ -f "$SECURITY_LOG" && -n "$cutoff_time" ]]; then
        grep "SSRF_BLOCKED" "$SECURITY_LOG" | \
            grep -c "^${cutoff_time}" 2>/dev/null || echo "0"
    else
        echo "0"
    fi
}

# Check for metadata access attempts
check_metadata_attempts() {
    local count=0
    
    # Check kernel log
    if [[ -f /var/log/kern.log ]]; then
        count=$(grep -c "169.254.169.254" /var/log/kern.log 2>/dev/null || echo "0")
    fi
    
    # Check security log
    if [[ -f "$SECURITY_LOG" ]]; then
        local sec_count
        sec_count=$(grep -c "169.254.169.254" "$SECURITY_LOG" 2>/dev/null || echo "0")
        count=$((count + sec_count))
    fi
    
    echo "$count"
}

# Single security check
run_check() {
    log "INFO" "Running security check..."
    
    local blocked_kernel
    local blocked_app
    local metadata_attempts
    local alerts_triggered=0
    
    blocked_kernel=$(check_kernel_log)
    blocked_app=$(check_security_log)
    metadata_attempts=$(check_metadata_attempts)
    
    local total_blocked=$((blocked_kernel + blocked_app))
    
    echo -e "${BLUE}Security Check Results:${NC}"
    echo "  Kernel-level blocks (last 5 min): $blocked_kernel"
    echo "  Application-level blocks (last 5 min): $blocked_app"
    echo "  Total blocks: $total_blocked"
    echo "  Metadata API attempts (total): $metadata_attempts"
    
    # Check thresholds
    if [[ $metadata_attempts -ge $METADATA_ALERT_IMMEDIATE ]]; then
        send_alert "CRITICAL" \
            "Metadata API Access Attempt Detected" \
            "One or more attempts to access cloud metadata API (169.254.169.254) were detected.\n\nThis is a potential SSRF attack. Review logs immediately:\n  - /var/log/kern.log\n  - $SECURITY_LOG"
        ((alerts_triggered++))
    fi
    
    if [[ $total_blocked -ge $BLOCK_THRESHOLD ]]; then
        send_alert "WARNING" \
            "High Volume of Blocked Requests" \
            "$total_blocked requests were blocked in the last ${BLOCK_WINDOW_MINUTES} minutes.\n\nThis may indicate:\n  - SSRF attack attempts\n  - Misconfigured application\n  - Scanner activity\n\nReview logs for details."
        ((alerts_triggered++))
    fi
    
    if [[ $alerts_triggered -eq 0 ]]; then
        echo -e "${GREEN}✓ No security alerts triggered${NC}"
    else
        echo -e "${RED}! $alerts_triggered alert(s) triggered${NC}"
    fi
    
    return $alerts_triggered
}

# Generate security report
generate_report() {
    local minutes="${1:-60}"
    local report_file
    report_file="${LOG_DIR}/security-report-$(date +%Y%m%d-%H%M%S).txt"
    
    echo "Generating security report for last $minutes minutes..."
    
    {
        echo "========================================"
        echo "Hermes Agent Security Report"
        echo "Generated: $(date)"
        echo "Time Window: Last $minutes minutes"
        echo "========================================"
        echo ""
        
        # Summary
        local blocked_kernel blocked_app metadata_attempts
        blocked_kernel=$(check_kernel_log "$minutes")
        blocked_app=$(check_security_log "$minutes")
        metadata_attempts=$(check_metadata_attempts)
        
        echo "SUMMARY"
        echo "-------"
        echo "Total blocked requests (kernel): $blocked_kernel"
        echo "Total blocked requests (application): $blocked_app"
        echo "Metadata API attempts: $metadata_attempts"
        echo ""
        
        # Recent blocks
        echo "RECENT BLOCKED REQUESTS"
        echo "-----------------------"
        if [[ -f "$SECURITY_LOG" ]]; then
            grep "SSRF_BLOCKED" "$SECURITY_LOG" | tail -20 || echo "No recent blocked requests"
        else
            echo "Security log not found"
        fi
        echo ""
        
        # Top blocked hosts
        echo "TOP BLOCKED HOSTS"
        echo "-----------------"
        if [[ -f "$SECURITY_LOG" ]]; then
            grep "SSRF_BLOCKED" "$SECURITY_LOG" | \
                grep -o '"hostname": "[^"]*"' | \
                cut -d'"' -f4 | \
                sort | uniq -c | sort -rn | head -10 || echo "No data"
        fi
        echo ""
        
        # iptables status
        echo "IPTABLES STATUS"
        echo "---------------"
        if command -v iptables &> /dev/null; then
            iptables -L HERMES_SSRF_PROTECTION -n 2>/dev/null || echo "Hermes chain not found"
            echo ""
            echo "Block count by rule:"
            iptables -L HERMES_SSRF_PROTECTION -v -n 2>/dev/null | grep -E "DROP|REJECT" | head -10 || echo "N/A"
        else
            echo "iptables not available"
        fi
        echo ""
        
        # System info
        echo "SYSTEM INFORMATION"
        echo "------------------"
        echo "Hostname: $(hostname)"
        echo "Date: $(date)"
        echo "Uptime: $(uptime 2>/dev/null || echo 'N/A')"
        echo ""
        
        echo "========================================"
        echo "End of Report"
        echo "========================================"
    } > "$report_file"
    
    echo -e "${GREEN}Report saved to: $report_file${NC}"
    
    # Display report
    cat "$report_file"
}

# Daemon mode - continuous monitoring
run_daemon() {
    log "INFO" "Starting security monitoring daemon"
    
    # Check if already running
    if [[ -f "$MONITOR_PID_FILE" ]]; then
        local old_pid
        old_pid=$(cat "$MONITOR_PID_FILE")
        if ps -p "$old_pid" > /dev/null 2>&1; then
            echo -e "${YELLOW}Monitor already running (PID: $old_pid)${NC}"
            exit 1
        fi
    fi
    
    # Save PID
    echo $$ > "$MONITOR_PID_FILE"
    
    # Cleanup on exit
    trap 'rm -f "$MONITOR_PID_FILE"; log "INFO" "Monitor stopped"; exit 0' EXIT INT TERM
    
    log "INFO" "Monitor started (PID: $$)"
    
    local check_count=0
    
    while true; do
        # Run check every minute
        run_check > /dev/null 2>&1 || true
        
        # Generate report every 60 checks (roughly hourly)
        ((check_count++))
        if [[ $check_count -ge 60 ]]; then
            generate_report 60 > "${LOG_DIR}/hourly-report-$(date +%H).txt" 2>/dev/null || true
            check_count=0
        fi
        
        sleep 60
    done
}

# Install cron job
install_cron() {
    local cron_entry
    cron_entry="*/5 * * * * $SCRIPT_DIR/monitor.sh check > /dev/null 2>&1"
    
    # Check if already installed
    if crontab -l 2>/dev/null | grep -q "monitor.sh"; then
        echo -e "${YELLOW}Cron job already installed${NC}"
        return 0
    fi
    
    # Add to crontab
    (
        crontab -l 2>/dev/null || echo ""
        echo "# Hermes Agent security monitoring"
        echo "$cron_entry"
    ) | crontab -
    
    echo -e "${GREEN}Cron job installed. Security check will run every 5 minutes.${NC}"
    echo "To remove: crontab -e and delete the monitor.sh line"
}

# Show status
show_status() {
    echo -e "${BLUE}Hermes Security Monitor Status${NC}"
    echo "================================"
    echo ""
    
    # Check if daemon is running
    if [[ -f "$MONITOR_PID_FILE" ]]; then
        local pid
        pid=$(cat "$MONITOR_PID_FILE")
        if ps -p "$pid" > /dev/null 2>&1; then
            echo -e "${GREEN}Daemon Status: Running (PID: $pid)${NC}"
        else
            echo -e "${RED}Daemon Status: Stale PID file${NC}"
            rm -f "$MONITOR_PID_FILE"
        fi
    else
        echo -e "${YELLOW}Daemon Status: Not running${NC}"
    fi
    
    # Check cron
    if crontab -l 2>/dev/null | grep -q "monitor.sh"; then
        echo -e "${GREEN}Cron Job: Installed${NC}"
    else
        echo -e "${YELLOW}Cron Job: Not installed${NC}"
    fi
    
    echo ""
    echo "Log Files:"
    echo "  Security log: $SECURITY_LOG"
    echo "  Alert log: $ALERT_LOG"
    
    if [[ -f "$SECURITY_LOG" ]]; then
        echo "  Security log size: $(stat -f%z "$SECURITY_LOG" 2>/dev/null || stat -c%s "$SECURITY_LOG" 2>/dev/null || echo "unknown") bytes"
    fi
    
    echo ""
    echo "Recent Alerts:"
    if [[ -f "$ALERT_LOG" ]]; then
        tail -20 "$ALERT_LOG"
    else
        echo "  No alerts yet"
    fi
}

# Main function
main() {
    local command="${1:-status}"
    
    case "$command" in
        daemon)
            run_daemon
            ;;
        check)
            run_check
            ;;
        report)
            generate_report "${2:-60}"
            ;;
        install-cron)
            install_cron
            ;;
        status)
            show_status
            ;;
        stop)
            if [[ -f "$MONITOR_PID_FILE" ]]; then
                local pid
                pid=$(cat "$MONITOR_PID_FILE")
                kill "$pid" 2>/dev/null || true
                rm -f "$MONITOR_PID_FILE"
                echo -e "${GREEN}Monitor stopped${NC}"
            else
                echo -e "${YELLOW}Monitor not running${NC}"
            fi
            ;;
        help|--help|-h)
            echo "Hermes Agent Security Monitor"
            echo ""
            echo "Usage: $0 [command]"
            echo ""
            echo "Commands:"
            echo "  daemon       - Run continuous monitoring daemon"
            echo "  check        - Single security check"
            echo "  report [min] - Generate report (default: last 60 min)"
            echo "  install-cron - Install cron job for periodic checks"
            echo "  status       - Show monitor status"
            echo "  stop         - Stop monitoring daemon"
            echo "  help         - Show this help"
            echo ""
            echo "Examples:"
            echo "  $0 daemon              # Start monitoring"
            echo "  $0 check               # Run single check"
            echo "  $0 report 1440         # Generate 24-hour report"
            echo "  $0 install-cron        # Setup cron job"
            ;;
        *)
            echo -e "${RED}Unknown command: $command${NC}"
            echo "Use '$0 help' for usage information"
            exit 1
            ;;
    esac
}

# Run main
main "$@"
