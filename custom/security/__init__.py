"""
Hermes Agent Security Module
SSRF Protection and Egress Filtering
"""

from .url_validator import SSRFValidator, SSRFProtectionError, safe_url, validate_url
from .audit_logger import SecurityAuditor

__version__ = '1.0.0'
__all__ = ['SSRFValidator', 'SSRFProtectionError', 'safe_url', 'validate_url', 'SecurityAuditor']

# Auto-enable request patching if requested
import os
if os.getenv('HERMES_ENABLE_REQUEST_PATCH', 'true').lower() == 'true':
    from . import request_patch
