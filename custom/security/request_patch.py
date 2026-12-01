"""
Monkey-patch requests library to enforce SSRF protection globally.

This module automatically patches Python's requests library to validate
all outbound URLs through the SSRF validator.

Usage:
    # This module auto-patches on import
    from hermes.security import request_patch
    
    # Or manually enable
    from hermes.security.request_patch import enable_ssrf_protection
    enable_ssrf_protection()
"""

import requests
from functools import wraps
from typing import Optional
import os

from .url_validator import SSRFValidator, SSRFProtectionError
from .audit_logger import SecurityAuditor


# Store original request method
_original_request = requests.Session.request
_patch_applied = False


@wraps(_original_request)
def _secure_request(self, method, url, **kwargs):
    """
    Wrapped requests.Session.request with SSRF validation.
    
    This function intercepts all HTTP requests and validates them
    against the SSRF whitelist before allowing them to proceed.
    """
    # Validate the main URL
    is_valid, error = SSRFValidator.validate_url(url)
    if not is_valid:
        SecurityAuditor.log_blocked_request(url, error, 'request_patch')
        raise SSRFProtectionError(f"SSRF Blocked: {error} for URL: {url}")
    
    # Force security options unless explicitly overridden
    # Don't allow redirects by default
    if 'allow_redirects' not in kwargs:
        kwargs['allow_redirects'] = False
    
    # Set reasonable timeout if not specified
    if 'timeout' not in kwargs:
        kwargs['timeout'] = 30
    
    # Validate proxy settings if present
    if 'proxies' in kwargs and kwargs['proxies']:
        for proxy_type, proxy_url in kwargs['proxies'].items():
            if proxy_url:
                is_valid, error = SSRFValidator.validate_url(proxy_url)
                if not is_valid:
                    SecurityAuditor.log_blocked_request(
                        proxy_url, f"Blocked proxy: {error}", 'request_patch'
                    )
                    raise SSRFProtectionError(
                        f"SSRF Blocked in proxy setting: {error} for proxy: {proxy_url}"
                    )
    
    # Validate headers to prevent header injection
    if 'headers' in kwargs and kwargs['headers']:
        headers = kwargs['headers']
        # Block attempts to override Host header to internal addresses
        host_header = headers.get('Host', headers.get('host', ''))
        if host_header:
            # Check if Host header points to internal address
            blocked_hosts = ['169.254.169.254', 'localhost', '127.0.0.1', '0.0.0.0']
            if any(bh in host_header.lower() for bh in blocked_hosts):
                raise SSRFProtectionError(f"Blocked dangerous Host header: {host_header}")
    
    # Log the request
    SecurityAuditor.log_allowed_request(url, context=f'request_patch:{method}')
    
    # Make the request
    try:
        response = _original_request(self, method, url, **kwargs)
        
        # Check for redirects in response (even with allow_redirects=False)
        if response.status_code in (301, 302, 303, 307, 308):
            location = response.headers.get('Location', '')
            SecurityAuditor.log_suspicious_activity({
                'type': 'redirect_response',
                'original_url': url,
                'redirect_location': location,
                'status_code': response.status_code
            })
        
        return response
        
    except requests.exceptions.ConnectionError as e:
        # Check if this looks like an attempt to access internal resources
        error_str = str(e).lower()
        internal_indicators = [
            '169.254', 'localhost', '127.0.0.1', '0.0.0.0',
            'connection refused', 'no route to host'
        ]
        if any(indicator in error_str for indicator in internal_indicators):
            SecurityAuditor.log_blocked_request(
                url, f"Connection to internal resource blocked: {e}", 'request_patch'
            )
            raise SSRFProtectionError(f"Blocked connection to internal resource: {e}")
        raise


def enable_ssrf_protection():
    """
    Enable SSRF protection globally by patching requests.Session.request.
    
    This should be called once at application startup.
    """
    global _patch_applied
    
    if _patch_applied:
        return
    
    requests.Session.request = _secure_request
    _patch_applied = True
    
    # Log that protection is enabled
    SecurityAuditor.log_suspicious_activity({
        'type': 'security_feature_enabled',
        'feature': 'ssrf_request_patch',
        'allowed_domains_count': len(SSRFValidator.ALLOWED_DOMAINS)
    })
    
    print("[SECURITY] SSRF protection enabled for all HTTP requests")
    print(f"[SECURITY] Whitelist contains {len(SSRFValidator.ALLOWED_DOMAINS)} allowed domains")


def disable_ssrf_protection():
    """
    Disable SSRF protection (restore original requests behavior).
    
    WARNING: Only use this for debugging or specific trusted operations.
    """
    global _patch_applied
    
    requests.Session.request = _original_request
    _patch_applied = False
    
    SecurityAuditor.log_suspicious_activity({
        'type': 'security_feature_disabled',
        'feature': 'ssrf_request_patch'
    })
    
    print("[SECURITY WARNING] SSRF protection DISABLED")


def is_protection_enabled() -> bool:
    """Check if SSRF protection is currently enabled."""
    return _patch_applied


# Auto-enable on import if environment variable is set
if os.getenv('HERMES_ENABLE_REQUEST_PATCH', 'true').lower() == 'true':
    enable_ssrf_protection()
