#!/bin/bash
################################################################################
# Hermes Agent - Weekly Security Review Script
#
# This script generates a weekly security report and emails it to the
# security team. Should be run via cron every Monday at 9 AM.
#
# Cron setup:
#   0 9 * * 1 /home/user/.hermes/security/weekly-review.sh
#
################################################################################

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMES_DIR="${HOME}/.hermes"
LOG_DIR="${HERMES_DIR}/logs"
REPORT_DIR="${HERMES_DIR}/reports"
REPORT_FILE="${REPORT_DIR}/weekly-security-report-$(date +%Y%m%d).txt"

today=$(date +%Y-%m-%d)
one_week_ago=$(date -d '7 days ago' +%Y-%m-%d 2>/dev/null || date -v-7d +%Y-%m-%d)

# Ensure directories exist
mkdir -p "$REPORT_DIR"

# Email recipients (update as needed)
EMAIL_RECIPIENTS="${HERMES_SECURITY_EMAIL:-v-vbandaru@pricesmart.com}"

# Colors for console output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "========================================"
echo "  Weekly Security Review"
echo "  Period: $one_week_ago to $today"
echo "========================================"
echo ""

# Function to get blocked count from security log
get_blocked_count() {
    if [[ -f "${LOG_DIR}/security.log" ]]; then
        grep -c "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null || echo "0"
    else
        echo "0"
    fi
}

# Function to get top blocked hosts
get_top_blocked_hosts() {
    if [[ -f "${LOG_DIR}/security.log" ]]; then
        grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" 2>/dev/null | \
            grep -o '"hostname": "[^"]*"' | \
            cut -d'"' -f4 | \
            sort | uniq -c | sort -rn | head -10 || echo "No data"
    else
        echo "No security log found"
    fi
}

# Function to check metadata attempts
check_metadata_attempts() {
    local count=0
    if [[ -f "${LOG_DIR}/security.log" ]]; then
        count=$(grep -c "169.254.169.254" "${LOG_DIR}/security.log" 2>/dev/null || echo "0")
    fi
    echo "$count"
}

# Function to get log file sizes
get_log_sizes() {
    echo "Log File Sizes:"
    echo "---------------"
    for logfile in "${LOG_DIR}/security.log" "${LOG_DIR}/alerts.log"; do
        if [[ -f "$logfile" ]]; then
            local size
            size=$(stat -f%z "$logfile" 2>/dev/null || stat -c%s "$logfile" 2>/dev/null || echo "0")
            local size_human
            if [[ $size -gt 1048576 ]]; then
                size_human="$(echo "scale=2; $size / 1048576" | bc 2>/dev/null || echo "$((size / 1048576))") MB"
            elif [[ $size -gt 1024 ]]; then
                size_human="$((size / 1024)) KB"
            else
                size_human="${size} B"
            fi
            echo "  $(basename "$logfile"): $size_human"
        else
            echo "  $(basename "$logfile"): Not found"
        fi
    done
}

# Function to check system resources
check_system_resources() {
    echo "System Resources:"
    echo "-----------------"
    echo "  Disk Usage:"
    df -h "$HERMES_DIR" 2>/dev/null | tail -1 | awk '{print "    " $5 " used (" $3 "/" $2 ")"}'
    echo ""
    echo "  Memory:"
    free -h 2>/dev/null | grep "Mem:" | awk '{print "    " $3 "/" $2 " used"}' || echo "    N/A"
}

# Function to check recent alerts
check_recent_alerts() {
    echo "Recent Alerts (Last 7 Days):"
    echo "---------------------------"
    if [[ -f "${LOG_DIR}/alerts.log" ]]; then
        local alert_count
        alert_count=$(grep -c "$(date -d '7 days ago' '+%Y-%m-%d' 2>/dev/null || echo '')" "${LOG_DIR}/alerts.log" 2>/dev/null || echo "0")
        echo "  Total alerts: $alert_count"
        echo ""
        echo "  Recent critical alerts:"
        grep "CRITICAL" "${LOG_DIR}/alerts.log" | tail -5 || echo "    None"
    else
        echo "  No alerts.log found"
    fi
}

# Function to generate report
generate_report() {
    local blocked_count
    local metadata_attempts
    
    blocked_count=$(get_blocked_count)
    metadata_attempts=$(check_metadata_attempts)
    
    {
        echo "================================================================================"
        echo "                    HERMES AGENT - WEEKLY SECURITY REVIEW"
        echo "================================================================================"
        echo ""
        echo "Report Period: $one_week_ago to $today"
        echo "Generated: $(date)"
        echo "Hostname: $(hostname)"
        echo "User: $(whoami)"
        echo ""
        echo "================================================================================"
        echo "                              EXECUTIVE SUMMARY"
        echo "================================================================================"
        echo ""
        echo "  Total Blocked Requests: $blocked_count"
        echo "  Metadata API Attempts:  $metadata_attempts"
        echo ""
        
        if [[ $metadata_attempts -gt 0 ]]; then
            echo "  ⚠️  WARNING: Metadata API access attempts detected!"
            echo "      This could indicate SSRF attack attempts."
            echo ""
        fi
        
        if [[ $blocked_count -gt 100 ]]; then
            echo "  ⚠️  WARNING: High volume of blocked requests ($blocked_count)"
            echo "      Review configuration and investigate potential attacks."
            echo ""
        fi
        
        echo "================================================================================"
        echo "                            TOP BLOCKED DOMAINS"
        echo "================================================================================"
        echo ""
        get_top_blocked_hosts
        echo ""
        
        echo "================================================================================"
        echo "                              LOG FILE STATUS"
        echo "================================================================================"
        echo ""
        get_log_sizes
        echo ""
        
        echo "================================================================================"
        echo "                             SYSTEM RESOURCES"
        echo "================================================================================"
        echo ""
        check_system_resources
        echo ""
        
        echo "================================================================================"
        echo "                              RECENT ALERTS"
        echo "================================================================================"
        echo ""
        check_recent_alerts
        echo ""
        
        echo "================================================================================"
        echo "                            RECOMMENDATIONS"
        echo "================================================================================"
        echo ""
        
        if [[ $metadata_attempts -gt 0 ]]; then
            echo "  1. [CRITICAL] Investigate metadata API access attempts immediately."
            echo "     Review: ${LOG_DIR}/security.log"
            echo ""
        fi
        
        if [[ $blocked_count -gt 100 ]]; then
            echo "  2. [HIGH] High volume of blocks. Consider:"
            echo "     - Reviewing whitelist for missing legitimate domains"
            echo "     - Checking for misconfigured applications"
            echo "     - Investigating potential scanning activity"
            echo ""
        fi
        
        # Check log rotation
        local security_log_size
        security_log_size=$(stat -f%z "${LOG_DIR}/security.log" 2>/dev/null || stat -c%s "${LOG_DIR}/security.log" 2>/dev/null || echo "0")
        if [[ $security_log_size -gt 52428800 ]]; then  # 50MB
            echo "  3. [MEDIUM] Security log is large (${security_log_size} bytes)."
            echo "     Consider log rotation or cleanup."
            echo ""
        fi
        
        echo "  Standard Maintenance Tasks:"
        echo "    ✓ Review and update domain whitelist if needed"
        echo "    ✓ Verify iptables rules are active (if applicable)"
        echo "    ✓ Check monitoring daemon is running"
        echo "    ✓ Archive old logs beyond retention period"
        echo ""
        
        echo "================================================================================"
        echo "                              DETAILED LOGS"
        echo "================================================================================"
        echo ""
        echo "Recent Blocked Requests (Last 20):"
        echo "----------------------------------"
        if [[ -f "${LOG_DIR}/security.log" ]]; then
            grep "SSRF_BLOCKED" "${LOG_DIR}/security.log" | tail -20 || echo "None"
        else
            echo "No security log found"
        fi
        echo ""
        
        echo "================================================================================"
        echo "                              END OF REPORT"
        echo "================================================================================"
        echo ""
        echo "For questions or issues, contact: v-vbandaru@pricesmart.com"
        echo "Documentation: ~/.hermes/PSMT/docs/hermes-agent-ssrf-protection.md"
        
    } > "$REPORT_FILE"
    
    echo "Report saved to: $REPORT_FILE"
}

# Function to email report
email_report() {
    if command -v mail &> /dev/null; then
        cat "$REPORT_FILE" | mail -s "[Hermes Security] Weekly Review - $(date +%Y-%m-%d)" "$EMAIL_RECIPIENTS"
        echo "Report emailed to: $EMAIL_RECIPIENTS"
    else
        echo "Warning: 'mail' command not found. Report not emailed."
        echo "Install mailutils to enable email notifications."
    fi
}

# Function to archive old logs
archive_old_logs() {
    local retention_days="${HERMES_AUDIT_RETENTION_DAYS:-90}"
    local archive_dir="${LOG_DIR}/archive"
    
    mkdir -p "$archive_dir"
    
    echo "Archiving logs older than $retention_days days..."
    
    # Find and compress old logs
    find "$LOG_DIR" -name "*.log" -type f -mtime +30 -size +1M 2>/dev/null | while read -r logfile; do
        local basename
        basename=$(basename "$logfile")
        local archive_name="${archive_dir}/${basename%.log}-$(date +%Y%m%d).gz"
        
        echo "  Archiving: $basename -> $archive_name"
        gzip -c "$logfile" > "$archive_name" && : > "$logfile"
    done
    
    # Delete very old archives
    find "$archive_dir" -name "*.gz" -type f -mtime +"$retention_days" -delete 2>/dev/null || true
    
    echo "Archive maintenance complete."
}

# Main function
main() {
    echo "Starting weekly security review..."
    echo ""
    
    # Generate report
    generate_report
    
    # Email report
    echo ""
    email_report
    
    # Archive old logs
    echo ""
    archive_old_logs
    
    # Display summary
    echo ""
    echo "========================================"
    echo "  Weekly Review Complete"
    echo "========================================"
    echo ""
    echo "Actions performed:"
    echo "  ✓ Generated security report"
    echo "  ✓ Archived old logs"
    echo "  ✓ Sent email notification"
    echo ""
    echo "Report location: $REPORT_FILE"
    echo ""
    
    # Display report preview
    echo "Report Preview:"
    echo "---------------"
    head -50 "$REPORT_FILE"
    echo ""
    echo "... (see full report at $REPORT_FILE)"
}

# Run main function
main "$@"
