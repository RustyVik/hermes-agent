"""
Security Audit Logging for Hermes Agent

Logs all security-relevant events including blocked requests,
suspicious activity, and allowed requests for audit trails.
"""

import json
import logging
from datetime import datetime
from pathlib import Path
from typing import Optional, Dict, Any
import os


# Ensure log directory exists
LOG_DIR = Path.home() / '.hermes' / 'logs'
LOG_DIR.mkdir(parents=True, exist_ok=True)

SECURITY_LOG_FILE = LOG_DIR / 'security.log'


class SecurityAuditor:
    """
    Security audit logging singleton.
    
    Logs security events to both file and console for monitoring.
    """
    
    _instance = None
    _initialized = False
    
    def __new__(cls):
        if cls._instance is None:
            cls._instance = super(SecurityAuditor, cls).__new__(cls)
        return cls._instance
    
    def __init__(self):
        if SecurityAuditor._initialized:
            return
        
        SecurityAuditor._initialized = True
        
        # Create security logger
        self.logger = logging.getLogger('hermes.security')
        self.logger.setLevel(logging.INFO)
        self.logger.propagate = False
        
        # Clear existing handlers to avoid duplicates
        self.logger.handlers = []
        
        # File handler with rotation
        try:
            from logging.handlers import RotatingFileHandler
            file_handler = RotatingFileHandler(
                SECURITY_LOG_FILE,
                maxBytes=10*1024*1024,  # 10MB per file
                backupCount=5
            )
            file_format = logging.Formatter(
                '%(asctime)s - %(name)s - %(levelname)s - %(message)s',
                datefmt='%Y-%m-%d %H:%M:%S'
            )
            file_handler.setFormatter(file_format)
            file_handler.setLevel(logging.INFO)
            self.logger.addHandler(file_handler)
        except Exception as e:
            print(f"[SECURITY WARNING] Could not create file handler: {e}")
        
        # Console handler for immediate visibility
        console_handler = logging.StreamHandler()
        console_format = logging.Formatter(
            '[SECURITY] %(levelname)s: %(message)s'
        )
        console_handler.setFormatter(console_format)
        console_handler.setLevel(logging.WARNING)  # Only warnings+ to console
        self.logger.addHandler(console_handler)
    
    @staticmethod
    def _create_event(event_type: str, details: Dict[str, Any], severity: str = 'INFO') -> Dict[str, Any]:
        """Create standardized event structure."""
        return {
            'timestamp': datetime.utcnow().isoformat() + 'Z',
            'event_type': event_type,
            'severity': severity,
            'details': details
        }
    
    @classmethod
    def log_blocked_request(cls, url: str, reason: str, source: Optional[str] = None):
        """
        Log a blocked SSRF attempt.
        
        Args:
            url: The blocked URL
            reason: Why it was blocked
            source: Source of the request (e.g., 'web_search', 'api_call')
        """
        self = cls()
        
        event = cls._create_event(
            'SSRF_BLOCKED',
            {
                'url': url,
                'reason': reason,
                'source': source or 'unknown',
                'hostname': cls._extract_hostname(url)
            },
            severity='WARNING'
        )
        
        self.logger.warning(json.dumps(event))
        
        # Also print immediate alert for high-risk blocks
        if any(indicator in url.lower() for indicator in [
            '169.254.169.254', 'metadata', 'localhost', '127.0.0.1'
        ]):
            print(f"\n[SECURITY ALERT] Blocked suspicious request to: {url}")
            print(f"[SECURITY ALERT] Reason: {reason}")
    
    @classmethod
    def log_allowed_request(cls, url: str, context: Optional[str] = None):
        """
        Log allowed request for audit trail.
        
        Args:
            url: The allowed URL
            context: Context of the request
        """
        self = cls()
        
        # Only log in verbose mode to avoid spam
        if os.getenv('HERMES_LOG_ALL_REQUESTS', 'false').lower() != 'true':
            return
        
        event = cls._create_event(
            'REQUEST_ALLOWED',
            {
                'url': url,
                'context': context,
                'hostname': cls._extract_hostname(url)
            },
            severity='INFO'
        )
        
        self.logger.info(json.dumps(event))
    
    @classmethod
    def log_suspicious_activity(cls, details: Dict[str, Any]):
        """
        Log suspicious but not blocked activity.
        
        Args:
            details: Dictionary of activity details
        """
        self = cls()
        
        event = cls._create_event(
            'SUSPICIOUS_ACTIVITY',
            details,
            severity='WARNING'
        )
        
        self.logger.warning(json.dumps(event))
    
    @classmethod
    def log_security_event(cls, event_type: str, details: Dict[str, Any], severity: str = 'INFO'):
        """
        Generic security event logging.
        
        Args:
            event_type: Type of security event
            details: Event details
            severity: Event severity (DEBUG, INFO, WARNING, ERROR, CRITICAL)
        """
        self = cls()
        
        event = cls._create_event(event_type, details, severity)
        
        if severity == 'CRITICAL':
            self.logger.critical(json.dumps(event))
        elif severity == 'ERROR':
            self.logger.error(json.dumps(event))
        elif severity == 'WARNING':
            self.logger.warning(json.dumps(event))
        elif severity == 'DEBUG':
            self.logger.debug(json.dumps(event))
        else:
            self.logger.info(json.dumps(event))
    
    @staticmethod
    def _extract_hostname(url: str) -> Optional[str]:
        """Extract hostname from URL."""
        try:
            from urllib.parse import urlparse
            parsed = urlparse(url)
            return parsed.hostname
        except:
            return None
    
    @classmethod
    def get_recent_events(cls, event_type: Optional[str] = None, 
                         minutes: int = 60) -> list:
        """
        Get recent security events from log file.
        
        Args:
            event_type: Filter by event type (optional)
            minutes: How many minutes back to look
            
        Returns:
            List of event dictionaries
        """
        if not SECURITY_LOG_FILE.exists():
            return []
        
        events = []
        cutoff_time = datetime.utcnow().timestamp() - (minutes * 60)
        
        try:
            with open(SECURITY_LOG_FILE, 'r') as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    
                    try:
                        # Parse log line (format: timestamp - name - level - message)
                        parts = line.split(' - ', 3)
                        if len(parts) < 4:
                            continue
                        
                        message = parts[3]
                        event = json.loads(message)
                        
                        # Filter by time
                        event_time = datetime.fromisoformat(
                            event['timestamp'].replace('Z', '')
                        ).timestamp()
                        
                        if event_time < cutoff_time:
                            continue
                        
                        # Filter by type if specified
                        if event_type and event.get('event_type') != event_type:
                            continue
                        
                        events.append(event)
                        
                    except (json.JSONDecodeError, KeyError, ValueError):
                        continue
                        
        except Exception as e:
            print(f"[SECURITY] Error reading log file: {e}")
        
        return events
    
    @classmethod
    def get_blocked_count(cls, minutes: int = 60) -> int:
        """Get count of blocked requests in time window."""
        return len(cls.get_recent_events('SSRF_BLOCKED', minutes))
    
    @classmethod
    def generate_report(cls, minutes: int = 1440) -> Dict[str, Any]:
        """
        Generate security summary report.
        
        Args:
            minutes: Time window for report (default 24 hours)
            
        Returns:
            Dictionary with security metrics
        """
        events = cls.get_recent_events(minutes=minutes)
        
        blocked = [e for e in events if e['event_type'] == 'SSRF_BLOCKED']
        suspicious = [e for e in events if e['event_type'] == 'SUSPICIOUS_ACTIVITY']
        
        # Get unique blocked hosts
        blocked_hosts = set()
        for event in blocked:
            hostname = event.get('details', {}).get('hostname')
            if hostname:
                blocked_hosts.add(hostname)
        
        return {
            'time_window_minutes': minutes,
            'total_events': len(events),
            'blocked_requests': len(blocked),
            'suspicious_activities': len(suspicious),
            'unique_blocked_hosts': len(blocked_hosts),
            'blocked_hosts_list': list(blocked_hosts)[:10],  # Top 10
            'report_generated': datetime.utcnow().isoformat() + 'Z'
        }


# Convenience functions for quick logging
def log_blocked(url: str, reason: str, source: Optional[str] = None):
    """Quick log blocked request."""
    SecurityAuditor.log_blocked_request(url, reason, source)


def log_allowed(url: str, context: Optional[str] = None):
    """Quick log allowed request."""
    SecurityAuditor.log_allowed_request(url, context)


def log_suspicious(details: Dict[str, Any]):
    """Quick log suspicious activity."""
    SecurityAuditor.log_suspicious_activity(details)
