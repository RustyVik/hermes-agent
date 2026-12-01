"""
SSRF Prevention URL Validator for Hermes Agent
"""

import re
import ipaddress
from urllib.parse import urlparse
from typing import Optional, Set, Tuple


class SSRFValidator:
    """Validates URLs to prevent SSRF attacks."""
    
    # Whitelist of allowed domains (strict allowlist approach)
    # NOTE: This is a security-critical list. Only add domains after review.
    ALLOWED_DOMAINS: Set[str] = {
        # ====================
        # Model Providers (Kimi/Moonshot Primary)
        # ====================
        'api.openai.com',
        'api.anthropic.com',
        'openrouter.ai',
        'api.moonshot.ai',
        'generativelanguage.googleapis.com',
        'api.groq.com',
        'api.together.xyz',
        'api.cohere.com',
        'api.perplexity.ai',
        'api.deepseek.com',
        'api.mistral.ai',
        'api.fireworks.ai',
        'api.elevenlabs.io',
        'api.replicate.com',
        'api.lemonfox.ai',
        
        # ====================
        # GitHub (Source Control)
        # ====================
        'github.com',
        'api.github.com',
        'raw.githubusercontent.com',
        'objects.githubusercontent.com',
        'codeload.github.com',
        'gist.github.com',
        
        # ====================
        # Atlassian (Jira, Confluence, etc.)
        # ====================
        'atlassian.com',
        '*.atlassian.com',
        '*.atlassian.net',
        
        # ====================
        # Snowflake (Data Warehouse)
        # ====================
        'app.snowflake.com',
        '*.snowflakecomputing.com',
        
        # ====================
        # Azure (State Storage)
        # ====================
        '*.blob.core.windows.net',
        '*.queue.core.windows.net',
        '*.table.core.windows.net',
        
        # ====================
        # Telegram (Messaging)
        # ====================
        'api.telegram.org',
        
        # ====================
        # Package Repositories
        # ====================
        'pypi.org',
        'files.pythonhosted.org',
        'pypi.python.org',
        
        # ====================
        # OS Package Mirrors
        # ====================
        'deb.debian.org',
        'archive.ubuntu.com',
        'security.ubuntu.com',
        'dl-cdn.alpinelinux.org',
        
        # ====================
        # Development Tools
        # ====================
        'git-scm.com',
        
        # ====================
        # CDNs (Limited)
        # ====================
        'cdn.jsdelivr.net',
        'unpkg.com',
        'cdnjs.cloudflare.com',
        
        # ====================
        # Search Engines (Read-only)
        # ====================
        'duckduckgo.com',
        'html.duckduckgo.com',
        'lite.duckduckgo.com',
    }
    
    # Blocked IP ranges (private/internal)
    BLOCKED_NETWORKS = [
        ipaddress.ip_network('10.0.0.0/8'),
        ipaddress.ip_network('172.16.0.0/12'),
        ipaddress.ip_network('192.168.0.0/16'),
        ipaddress.ip_network('127.0.0.0/8'),
        ipaddress.ip_network('169.254.0.0/16'),  # Link-local (metadata!)
        ipaddress.ip_network('100.64.0.0/10'),   # Carrier-grade NAT
        ipaddress.ip_network('198.18.0.0/15'),   # Benchmark testing
        ipaddress.ip_network('192.0.0.0/24'),    # IETF Protocol Assignments
        ipaddress.ip_network('192.0.2.0/24'),    # TEST-NET-1
        ipaddress.ip_network('198.51.100.0/24'), # TEST-NET-2
        ipaddress.ip_network('203.0.113.0/24'),  # TEST-NET-3
        ipaddress.ip_network('224.0.0.0/4'),     # Multicast
        ipaddress.ip_network('240.0.0.0/4'),     # Reserved
        ipaddress.ip_network('::1/128'),         # IPv6 loopback
        ipaddress.ip_network('fc00::/7'),        # IPv6 unique local
        ipaddress.ip_network('fe80::/10'),       # IPv6 link-local
    ]
    
    # Blocked schemes
    BLOCKED_SCHEMES = {
        'file', 'ftp', 'ftps', 'dict', 'gopher', 'ldap', 'ldaps', 
        'tftp', 'imap', 'imaps', 'pop3', 'pop3s', 'smtp', 'smtps',
        'telnet', 'ssh', 'svn', 'git', 'data', 'javascript', 'vbscript'
    }
    
    # Blocked URL patterns
    BLOCKED_PATTERNS = [
        r'169\.254\.169\.254',           # AWS/Azure/GCP metadata
        r'metadata\.google\.internal',
        r'instance-data',
        r'169\.254\.170\.2',             # AWS ECS
        r'100\.64\.0\.',                 # AWS VPC DNS
        r'localhost',
        r'127\.\d+\.\d+\.\d+',
        r'0\.0\.0\.0',
        r'\[::1\]',
        r'\blocal\b',
        r'\.internal\b',
        r'\.local\b',
        r'\.lan\b',
        r'\.corp\b',
        r'\.home\b',
    ]
    
    @classmethod
    def validate_url(cls, url: str, context: Optional[str] = None) -> Tuple[bool, Optional[str]]:
        """
        Validate URL for SSRF prevention.
        
        Args:
            url: URL to validate
            context: Optional context for logging (e.g., 'web_search', 'api_call')
            
        Returns:
            (is_valid, error_message)
        """
        try:
            # Handle empty URLs
            if not url or not isinstance(url, str):
                return False, "Empty or invalid URL"
            
            # Strip whitespace
            url = url.strip()
            
            parsed = urlparse(url)
            
            # Must have a scheme
            if not parsed.scheme:
                return False, "URL must have a scheme (http/https)"
            
            # Check scheme
            scheme_lower = parsed.scheme.lower()
            if scheme_lower in cls.BLOCKED_SCHEMES:
                return False, f"Blocked scheme: {parsed.scheme}"
            
            if scheme_lower not in ('http', 'https'):
                return False, f"Only HTTP/HTTPS allowed, got: {parsed.scheme}"
            
            # Check for blocked patterns
            url_lower = url.lower()
            for pattern in cls.BLOCKED_PATTERNS:
                if re.search(pattern, url_lower, re.IGNORECASE):
                    return False, f"URL contains blocked pattern: {pattern}"
            
            # Get hostname
            hostname = parsed.hostname
            if not hostname:
                return False, "No hostname in URL"
            
            # Normalize hostname
            hostname = hostname.lower().strip()
            
            # Check if hostname is IP address
            try:
                ip = ipaddress.ip_address(hostname)
                # Check against blocked networks
                for network in cls.BLOCKED_NETWORKS:
                    if ip in network:
                        return False, f"IP {ip} is in blocked network {network}"
            except ValueError:
                # Not an IP, continue with domain checks
                pass
            
            # Validate against allowed domains
            if not cls._is_domain_allowed(hostname):
                return False, f"Domain {hostname} not in whitelist"
            
            # Check for dangerous characters
            dangerous = ['..', '<', '>', '{', '}', '|', '^', '`', '\\', '\x00', '\r', '\n']
            for char in dangerous:
                if char in url:
                    return False, f"URL contains dangerous character: {char!r}"
            
            # Check for URL encoding tricks
            decoded_url = url_lower.replace('%2e', '.').replace('%2f', '/')
            if '169.254.169.254' in decoded_url or '127.0.0.1' in decoded_url:
                return False, "URL encoding bypass attempt detected"
            
            return True, None
            
        except Exception as e:
            return False, f"URL validation error: {e}"
    
    @classmethod
    def _is_domain_allowed(cls, hostname: str) -> bool:
        """Check if domain is in whitelist (supports wildcards)."""
        hostname_lower = hostname.lower()
        
        # Exact match
        if hostname_lower in cls.ALLOWED_DOMAINS:
            return True
        
        # Check wildcards
        for allowed in cls.ALLOWED_DOMAINS:
            if allowed.startswith('*.'):
                suffix = allowed[2:]
                if hostname_lower.endswith(suffix):
                    return True
            elif allowed.startswith('*.') == False:
                # Check if it's a suffix match for subdomains
                if allowed in hostname_lower:
                    # Ensure it's a proper subdomain
                    if hostname_lower.endswith(allowed) or f".{allowed}" in hostname_lower:
                        return True
        
        return False
    
    @classmethod
    def validate_and_raise(cls, url: str, context: Optional[str] = None) -> None:
        """Validate URL and raise exception if invalid."""
        is_valid, error = cls.validate_url(url, context)
        if not is_valid:
            raise SSRFProtectionError(f"SSRF Blocked: {error} for URL: {url}")
    
    @classmethod
    def is_safe(cls, url: str, context: Optional[str] = None) -> bool:
        """Quick check if URL is safe (returns bool only)."""
        is_valid, _ = cls.validate_url(url, context)
        return is_valid


class SSRFProtectionError(Exception):
    """Raised when SSRF attempt is detected."""
    pass


# Convenience functions
def safe_url(url: str, context: Optional[str] = None) -> bool:
    """Quick check if URL is safe."""
    return SSRFValidator.is_safe(url, context)


def validate_url(url: str, context: Optional[str] = None) -> Tuple[bool, Optional[str]]:
    """Validate URL and return result."""
    return SSRFValidator.validate_url(url, context)
