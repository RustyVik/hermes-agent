"""
Secure Web Search Module with SSRF Protection
"""

import re
import html
from typing import List, Dict, Optional
from urllib.parse import urljoin, urlparse, quote_plus
import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

from .url_validator import SSRFValidator, SSRFProtectionError
from .audit_logger import SecurityAuditor


class SecureWebSearcher:
    """Web search with SSRF protection."""
    
    def __init__(self, timeout: int = 10, max_size: int = 5*1024*1024):
        """
        Initialize secure web searcher.
        
        Args:
            timeout: Request timeout in seconds
            max_size: Maximum response size in bytes (default 5MB)
        """
        self.timeout = timeout
        self.max_size = max_size
        
        # Create session with security settings
        self.session = requests.Session()
        
        # Disable redirects completely
        self.session.max_redirects = 0
        
        # Configure retries only for connection errors (not redirects)
        retry_strategy = Retry(
            total=2,
            backoff_factor=1,
            status_forcelist=[429, 500, 502, 503, 504],
            allowed_methods=["HEAD", "GET", "OPTIONS"]
        )
        adapter = HTTPAdapter(max_retries=retry_strategy)
        self.session.mount("http://", adapter)
        self.session.mount("https://", adapter)
        
        # Security headers
        self.session.headers.update({
            'User-Agent': 'HermesAgent/1.0 (Security-Validated; Contact: security@pricesmart.com)',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,text/plain;q=0.8,*/*;q=0.7',
            'Accept-Language': 'en-US,en;q=0.5',
            'Accept-Encoding': 'gzip, deflate, br',
            'DNT': '1',
            'Connection': 'close',
        })
    
    def fetch(self, url: str, allow_text: bool = True) -> str:
        """
        Fetch URL content with strict validation.
        
        Args:
            url: URL to fetch
            allow_text: If True, returns text content; if False, returns raw bytes
            
        Returns:
            Response content (text or bytes based on allow_text)
            
        Raises:
            SSRFProtectionError: If URL is blocked
            requests.RequestException: On network errors
        """
        # Validate URL before request
        SSRFValidator.validate_and_raise(url, context='web_fetch')
        
        # Log the attempt
        SecurityAuditor.log_allowed_request(url, context='web_fetch')
        
        try:
            response = self.session.get(
                url,
                timeout=self.timeout,
                allow_redirects=False,  # Prevent redirect-based SSRF
                stream=True,
            )
            
            # Check for redirect attempts
            if response.status_code in (301, 302, 303, 307, 308):
                location = response.headers.get('Location', '')
                SecurityAuditor.log_suspicious_activity({
                    'type': 'redirect_attempt',
                    'original_url': url,
                    'redirect_target': location,
                    'status_code': response.status_code
                })
                raise SSRFProtectionError(
                    f"Redirect detected to {location}. "
                    f"Manual follow required with validation."
                )
            
            # Raise for other HTTP errors
            response.raise_for_status()
            
            # Limit response size (stream to check size)
            content = b''
            for chunk in response.iter_content(chunk_size=8192):
                content += chunk
                if len(content) > self.max_size:
                    SecurityAuditor.log_suspicious_activity({
                        'type': 'oversized_response',
                        'url': url,
                        'max_size': self.max_size
                    })
                    raise requests.RequestException(
                        f"Response exceeds maximum size of {self.max_size} bytes"
                    )
            
            # Check content type
            content_type = response.headers.get('Content-Type', '').lower()
            
            # Block executable content
            dangerous_types = [
                'application/javascript',
                'application/x-javascript',
                'text/javascript',
                'application/x-shockwave-flash',
                'application/java-archive',
            ]
            for dtype in dangerous_types:
                if dtype in content_type:
                    raise SSRFProtectionError(f"Blocked content type: {content_type}")
            
            if allow_text:
                # Try to decode as text
                try:
                    return content.decode('utf-8', errors='replace')
                except UnicodeDecodeError:
                    # Try other encodings
                    for encoding in ['latin-1', 'cp1252', 'iso-8859-1']:
                        try:
                            return content.decode(encoding, errors='replace')
                        except:
                            continue
                    return content.decode('utf-8', errors='ignore')
            else:
                return content
                
        except requests.exceptions.Timeout:
            SecurityAuditor.log_suspicious_activity({
                'type': 'request_timeout',
                'url': url,
                'timeout': self.timeout
            })
            raise requests.RequestException("Request timeout - possible SSRF attempt or slow endpoint")
            
        except requests.exceptions.ConnectionError as e:
            error_str = str(e).lower()
            # Check for attempts to access internal resources
            if any(x in error_str for x in ['169.254', 'localhost', '127.0.0.1', 'connection refused']):
                SecurityAuditor.log_blocked_request(url, f"Connection error to internal resource: {e}", 'web_fetch')
                raise SSRFProtectionError(f"Blocked connection to internal resource: {e}")
            raise
    
    def search_duckduckgo(self, query: str, max_results: int = 5) -> List[Dict[str, str]]:
        """
        Search DuckDuckGo and return results with metadata.
        
        LIMITATION: Returns search result metadata only.
        Does NOT automatically fetch content from result URLs.
        
        Args:
            query: Search query
            max_results: Maximum number of results (default 5, max 10)
            
        Returns:
            List of dicts with keys: title, url, snippet
        """
        if not query or not isinstance(query, str):
            return []
        
        # Limit max results
        max_results = min(max(1, max_results), 10)
        
        # Sanitize query
        query = query.strip()[:500]  # Limit query length
        
        # Build DuckDuckGo HTML search URL
        search_url = f"https://html.duckduckgo.com/html/?q={quote_plus(query)}"
        
        try:
            html_content = self.fetch(search_url)
            return self._parse_duckduckgo_results(html_content, max_results)
        except Exception as e:
            SecurityAuditor.log_suspicious_activity({
                'type': 'search_error',
                'query': query,
                'error': str(e)
            })
            return []
    
    def _parse_duckduckgo_results(self, html_content: str, max_results: int) -> List[Dict[str, str]]:
        """Parse DuckDuckGo HTML results."""
        results = []
        
        # Simple regex-based parsing (robust enough for this use case)
        # Look for result blocks
        result_blocks = re.findall(
            r'<div class="result__body">(.*?)</div>\s*</div>',
            html_content,
            re.DOTALL
        )
        
        for block in result_blocks[:max_results]:
            result = {}
            
            # Extract URL
            url_match = re.search(r'<a[^>]+href="([^"]+)"[^>]*class="result__a"', block)
            if url_match:
                href = url_match.group(1)
                # DuckDuckGo uses redirects - extract actual URL
                if href.startswith('//'):
                    result['url'] = 'https:' + href
                elif href.startswith('/'):
                    result['url'] = 'https://duckduckgo.com' + href
                else:
                    result['url'] = href
            else:
                continue
            
            # Validate URL before including
            is_valid, _ = SSRFValidator.validate_url(result['url'])
            if not is_valid:
                continue
            
            # Extract title
            title_match = re.search(r'<a[^>]+class="result__a"[^>]*>(.*?)</a>', block, re.DOTALL)
            if title_match:
                title = title_match.group(1)
                title = re.sub(r'<[^>]+>', '', title)  # Strip HTML
                result['title'] = html.unescape(title).strip()
            else:
                result['title'] = 'No title'
            
            # Extract snippet
            snippet_match = re.search(r'<a[^>]+class="result__snippet"[^>]*>(.*?)</a>', block, re.DOTALL)
            if snippet_match:
                snippet = snippet_match.group(1)
                snippet = re.sub(r'<[^>]+>', '', snippet)  # Strip HTML
                result['snippet'] = html.unescape(snippet).strip()
            else:
                result['snippet'] = ''
            
            results.append(result)
        
        return results
    
    def fetch_with_validation(self, url: str, max_length: int = 100000) -> str:
        """
        Fetch and return content with additional safety checks.
        
        This is the RECOMMENDED method for fetching web content.
        
        Args:
            url: URL to fetch
            max_length: Maximum content length to return
            
        Returns:
            Text content (truncated to max_length if needed)
        """
        content = self.fetch(url)
        
        # Additional safety: scan for sensitive patterns
        sensitive_patterns = [
            r'password\s*=\s*["\'][^"\']+["\']',
            r'api[_-]?key\s*=\s*["\'][^"\']+["\']',
            r'secret\s*=\s*["\'][^"\']+["\']',
            r'BEGIN (RSA |DSA |EC |OPENSSH )?PRIVATE KEY',
            r'BEGIN CERTIFICATE',
        ]
        
        for pattern in sensitive_patterns:
            if re.search(pattern, content, re.IGNORECASE):
                SecurityAuditor.log_suspicious_activity({
                    'type': 'potential_credential_exposure',
                    'url': url,
                    'pattern': pattern
                })
        
        # Truncate if too long
        if len(content) > max_length:
            content = content[:max_length] + f"\n\n[Content truncated at {max_length} characters]"
        
        return content


# Convenience function for quick searches
def safe_search(query: str, max_results: int = 5) -> List[Dict[str, str]]:
    """
    Perform a safe web search.
    
    Args:
        query: Search query string
        max_results: Maximum results to return (1-10)
        
    Returns:
        List of search results with title, url, snippet
    """
    searcher = SecureWebSearcher()
    return searcher.search_duckduckgo(query, max_results)
