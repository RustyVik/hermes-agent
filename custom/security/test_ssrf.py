"""
SSRF Protection Test Suite

Run with: python -m pytest test_ssrf.py -v
Or: python test_ssrf.py
"""

import sys
import os

# Add parent directory to path for imports
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from url_validator import SSRFValidator, SSRFProtectionError, safe_url, validate_url


class TestSSRFProtection:
    """Test cases for SSRF protection."""
    
    def test_allows_github_api(self):
        """Should allow GitHub API."""
        assert SSRFValidator.validate_url('https://api.github.com/user')[0]
        assert SSRFValidator.validate_url('https://github.com/pricesmart/elysium-dm-code')[0]
        assert SSRFValidator.validate_url('https://raw.githubusercontent.com/pricesmart/elysium-dm-code/main/README.md')[0]
    
    def test_allows_model_apis(self):
        """Should allow model provider APIs."""
        assert SSRFValidator.validate_url('https://api.openai.com/v1/chat/completions')[0]
        assert SSRFValidator.validate_url('https://api.anthropic.com/v1/messages')[0]
        assert SSRFValidator.validate_url('https://openrouter.ai/api/v1/chat/completions')[0]
    
    def test_allows_snowflake(self):
        """Should allow Snowflake domains."""
        assert SSRFValidator.validate_url('https://pricesmart.snowflakecomputing.com')[0]
    
    def test_blocks_metadata_api(self):
        """Should block cloud metadata APIs."""
        blocked_urls = [
            'http://169.254.169.254/metadata',
            'http://169.254.169.254/latest/meta-data/',
            'https://169.254.169.254/metadata',
        ]
        for url in blocked_urls:
            result = SSRFValidator.validate_url(url)
            assert not result[0], f"Should block: {url}"
            assert '169.254' in result[1] or 'blocked' in result[1].lower()
    
    def test_blocks_localhost(self):
        """Should block localhost variants."""
        blocked = [
            'http://localhost/admin',
            'http://127.0.0.1/',
            'http://127.0.0.1:8080/',
            'http://127.1.1.1/',
            'http://0.0.0.0/',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_private_ips(self):
        """Should block private IP ranges."""
        blocked = [
            'http://10.0.0.1/',
            'http://10.255.255.255/',
            'http://192.168.1.1/',
            'http://192.168.255.255/',
            'http://172.16.0.1/',
            'http://172.31.255.255/',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_link_local(self):
        """Should block link-local addresses."""
        blocked = [
            'http://169.254.0.1/',
            'http://169.254.255.255/',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_file_protocol(self):
        """Should block file:// protocol."""
        blocked = [
            'file:///etc/passwd',
            'file:///C:/Windows/system32/drivers/etc/hosts',
            'file://localhost/etc/passwd',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_ftp(self):
        """Should block FTP protocols."""
        assert not SSRFValidator.validate_url('ftp://evil.com/data')[0]
        assert not SSRFValidator.validate_url('ftps://evil.com/data')[0]
    
    def test_blocks_other_dangerous_protocols(self):
        """Should block other dangerous protocols."""
        blocked = [
            'dict://localhost:11211/',
            'gopher://localhost/',
            'ldap://localhost/',
            'tftp://localhost/',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_url_encoding_bypass(self):
        """Should block URL encoding bypass attempts."""
        blocked = [
            'http://169.254.169.254/metadata',  # Direct
            'http://169%2e254%2e169%2e254/metadata',  # URL encoded dots
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_blocks_cloud_metadata_endpoints(self):
        """Should block cloud metadata endpoints."""
        blocked = [
            'http://metadata.google.internal/computeMetadata/',
            'http://instance-data/latest/meta-data/',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_allows_https(self):
        """Should allow HTTPS URLs to allowed domains."""
        assert SSRFValidator.validate_url('https://api.openai.com/v1')[0]
        assert SSRFValidator.validate_url('https://pypi.org/simple')[0]
    
    def test_validates_domain_whitelist(self):
        """Should reject unknown domains."""
        assert not SSRFValidator.validate_url('https://evil.com/')[0]
        assert not SSRFValidator.validate_url('https://attacker.com/malicious')[0]
    
    def test_allows_telegram(self):
        """Should allow Telegram API."""
        assert SSRFValidator.validate_url('https://api.telegram.org/bot123456:ABC-DEF1234ghIkl-zyx57W2v1u123ew11/getMe')[0]
    
    def test_allows_azure_blob(self):
        """Should allow Azure Blob Storage."""
        assert SSRFValidator.validate_url('https://pricesmart.blob.core.windows.net/container/blob')[0]
    
    def test_blocks_dangerous_characters(self):
        """Should block URLs with dangerous characters."""
        blocked = [
            'https://example.com/..',
            'https://example.com/<script>',
            'https://example.com/{data}',
        ]
        for url in blocked:
            assert not SSRFValidator.validate_url(url)[0], f"Should block: {url}"
    
    def test_handles_empty_url(self):
        """Should handle empty/invalid URLs."""
        assert not SSRFValidator.validate_url('')[0]
        assert not SSRFValidator.validate_url(None)[0]
    
    def test_handles_missing_scheme(self):
        """Should reject URLs without scheme."""
        assert not SSRFValidator.validate_url('example.com/path')[0]
    
    def test_convenience_functions(self):
        """Test convenience functions."""
        assert safe_url('https://github.com') == True
        assert safe_url('http://169.254.169.254') == False
        
        is_valid, error = validate_url('https://github.com')
        assert is_valid == True
        assert error is None
        
        is_valid, error = validate_url('http://169.254.169.254')
        assert is_valid == False
        assert error is not None
    
    def test_exception_raising(self):
        """Test that validate_and_raise raises exception."""
        try:
            SSRFValidator.validate_and_raise('http://169.254.169.254')
            assert False, "Should have raised exception"
        except SSRFProtectionError as e:
            assert '169.254' in str(e) or 'SSRF' in str(e)
    
    def test_allows_package_repositories(self):
        """Should allow package repositories."""
        assert SSRFValidator.validate_url('https://pypi.org/simple/requests/')[0]
        assert SSRFValidator.validate_url('https://files.pythonhosted.org/packages/...')[0]


def run_tests():
    """Run all tests manually."""
    test = TestSSRFProtection()
    
    tests = [
        test.test_allows_github_api,
        test.test_allows_model_apis,
        test.test_blocks_metadata_api,
        test.test_blocks_localhost,
        test.test_blocks_private_ips,
        test.test_blocks_file_protocol,
        test.test_blocks_ftp,
        test.test_validates_domain_whitelist,
        test.test_convenience_functions,
        test.test_exception_raising,
    ]
    
    passed = 0
    failed = 0
    
    for t in tests:
        try:
            t()
            print(f"✓ {t.__name__}")
            passed += 1
        except AssertionError as e:
            print(f"✗ {t.__name__}: {e}")
            failed += 1
        except Exception as e:
            print(f"✗ {t.__name__}: Exception - {e}")
            failed += 1
    
    print(f"\n{'='*50}")
    print(f"Results: {passed} passed, {failed} failed")
    
    return failed == 0


if __name__ == '__main__':
    success = run_tests()
    sys.exit(0 if success else 1)
