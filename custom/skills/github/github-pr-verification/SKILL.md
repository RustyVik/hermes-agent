---
name: github-pr-verification
description: Systematically verify that GitHub Pull Request code changes match the PR description claims. Extract diffs, compare against stated goals, and provide evidence-based verdict.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [GitHub, Code-Review, PR, Verification, Diff-Analysis]
    related_skills: [github-pr-workflow, github-code-review]
---

# GitHub PR Verification

Verify that Pull Request code changes accurately reflect the claims made in the PR description. This skill provides a systematic approach to validate PRs before approval.

## Prerequisites

- GitHub credentials configured (token in git-credentials or GITHUB_TOKEN env var)
- Access to the repository containing the PR

## Workflow

### Step 1: Fetch PR Details and Files

```python
import requests
import re
import os

# Get GitHub token from git-credentials
def get_github_token():
    with open('/root/.git-credentials', 'r') as f:
        creds = f.read().strip()
    match = re.search(r'https://[^:]+:([^@]+)@github\.com', creds)
    return match.group(1) if match else os.environ.get('GITHUB_TOKEN')

headers = {
    "Authorization": f"token {get_github_token()}",
    "Accept": "application/vnd.github.v3+json"
}

# PR API endpoints
pr_url = f"https://api.github.com/repos/{owner}/{repo}/pulls/{pr_number}"
files_url = f"{pr_url}/files"

# Fetch PR data
pr_response = requests.get(pr_url, headers=headers)
pr_data = pr_response.json()

# Fetch changed files (with patches)
files_response = requests.get(files_url, headers=headers, params={"per_page": 100})
files_data = files_response.json()
```

### Step 2: Parse PR Claims

Extract specific claims from the PR description:

```python
def parse_pr_claims(pr_body):
    """Extract verifiable claims from PR description."""
    claims = []
    
    # Look for common claim patterns
    patterns = [
        r'fix\w*\s+(.+?)(?:\n|$)',
        r'updat\w*\s+(.+?)(?:\n|$)',
        r'add\w*\s+(.+?)(?:\n|$)',
        r'remov\w*\s+(.+?)(?:\n|$)',
        r'refactor\w*\s+(.+?)(?:\n|$)',
        r'goal\w*:?\s*(.+?)(?:\n|$)',
    ]
    
    for pattern in patterns:
        matches = re.findall(pattern, pr_body, re.IGNORECASE)
        claims.extend(matches)
    
    # Look for bullet points (common in PR templates)
    lines = pr_body.split('\n')
    for line in lines:
        line = line.strip()
        if line.startswith('- ') or line.startswith('* ') or line.startswith('• '):
            claim = line[2:].strip()
            if len(claim) > 10:  # Filter out short items
                claims.append(claim)
    
    return claims

claims = parse_pr_claims(pr_data.get('body', ''))
print(f"Found {len(claims)} potential claims to verify:")
for i, claim in enumerate(claims, 1):
    print(f"  {i}. {claim[:80]}...")
```

### Step 3: Analyze File Changes by Category

```python
def categorize_files(files_data):
    """Group changed files by type/area."""
    categories = {}
    
    for f in files_data:
        path = f.get('filename', '')
        
        # Determine category from path
        if '.github/workflows' in path:
            cat = 'CI/CD'
        elif any(ext in path for ext in ['.yml', '.yaml']):
            cat = 'Configuration'
        elif 'test' in path.lower():
            cat = 'Tests'
        elif any(ext in path for ext in ['.md', '.txt', '.rst']):
            cat = 'Documentation'
        elif '/models/' in path or '/transformations/' in path:
            cat = 'Data Models'
        else:
            cat = 'Code'
        
        if cat not in categories:
            categories[cat] = []
        categories[cat].append(f)
    
    return categories

categories = categorize_files(files_data)
print("Files by category:")
for cat, files in categories.items():
    print(f"  {cat}: {len(files)} files")
```

### Step 4: Verify Specific Patterns

Check for specific code patterns mentioned in PR claims:

```python
def verify_pattern_in_diff(files_data, pattern, description):
    """Check if a specific pattern appears in any file's diff."""
    matches = []
    
    for f in files_data:
        patch = f.get('patch', '')
        if pattern in patch:
            matches.append({
                'file': f.get('filename'),
                'patch_excerpt': patch[:500]
            })
    
    return matches

# Example: Verify 'config:' nesting was added
config_nesting = verify_pattern_in_diff(files_data, 'config:', 'config nesting')
if config_nesting:
    print(f"✅ Found 'config:' in {len(config_nesting)} files")
else:
    print("❌ 'config:' pattern not found")

# Example: Verify 'enabled: false' was preserved
enabled_checks = verify_pattern_in_diff(files_data, 'enabled: false', 'disabled tests')
```

### Step 5: Extract Before/After Examples

```python
def extract_transformation_examples(files_data, target_pattern, max_examples=3):
    """Extract clear before/after examples for a pattern."""
    examples = []
    
    for f in files_data[:10]:  # Check first 10 files
        patch = f.get('patch', '')
        
        if target_pattern in patch:
            lines = patch.split('\n')
            for i, line in enumerate(lines):
                if target_pattern in line:
                    # Get context (2 lines before and after)
                    context_start = max(0, i - 3)
                    context_end = min(len(lines), i + 4)
                    context = '\n'.join(lines[context_start:context_end])
                    
                    examples.append({
                        'file': f.get('filename'),
                        'context': context
                    })
                    
                    if len(examples) >= max_examples:
                        return examples
    
    return examples

# Example: Get examples of config nesting
examples = extract_transformation_examples(files_data, 'config:', 2)
for ex in examples:
    print(f"\nFile: {ex['file']}")
    print(ex['context'])
```

### Step 6: Generate Verification Report

```python
def generate_verification_report(pr_data, files_data, claims_verified):
    """Generate structured verification report."""
    
    report = []
    report.append("=" * 70)
    report.append("PR VERIFICATION REPORT")
    report.append("=" * 70)
    report.append(f"PR: #{pr_data.get('number')} - {pr_data.get('title')}")
    report.append(f"Author: @{pr_data.get('user', {}).get('login')}")
    report.append(f"Status: {pr_data.get('state')}")
    report.append(f"Files Changed: {len(files_data)}")
    report.append("")
    
    # Summary stats
    total_additions = sum(f.get('additions', 0) for f in files_data)
    total_deletions = sum(f.get('deletions', 0) for f in files_data)
    report.append(f"Total Lines: +{total_additions}/-{total_deletions}")
    report.append("")
    
    # Verification results
    report.append("VERIFICATION RESULTS:")
    report.append("-" * 70)
    
    passed = 0
    failed = 0
    
    for claim, verified, evidence in claims_verified:
        status = "✅ PASS" if verified else "❌ FAIL"
        if verified:
            passed += 1
        else:
            failed += 1
        report.append(f"{status}: {claim[:60]}...")
        if evidence:
            report.append(f"   Evidence: {evidence[:100]}...")
    
    report.append("")
    report.append("=" * 70)
    report.append(f"SUMMARY: {passed} passed, {failed} failed out of {len(claims_verified)} claims")
    
    if failed == 0:
        report.append("✅ PR changes accurately reflect the description")
    elif failed < passed:
        report.append("⚠️  Most claims verified, some missing")
    else:
        report.append("❌ Significant discrepancies between claims and changes")
    
    return '\n'.join(report)

# Usage
claims_verified = [
    ("Fix config nesting", True, "Found in 15 files"),
    ("Update model names", True, "3 files renamed"),
    # ... more claims
]

print(generate_verification_report(pr_data, files_data, claims_verified))
```

## Common Verification Patterns

### YAML/Configuration Files
- Check for proper nesting (`config:` blocks)
- Verify boolean flags are preserved
- Validate indentation changes
- Check for deprecated syntax removal

### CI/CD Workflows
- Verify version updates
- Check for new steps added
- Validate syntax changes

### Code Refactoring
- Verify function/method renames
- Check import path updates
- Validate signature changes

## Example: Complete Verification

```python
# Complete example for a dbt YAML PR verification
import requests
import re

# Setup
headers = {"Authorization": f"token {get_github_token()}", "Accept": "application/vnd.github.v3+json"}
pr_url = "https://api.github.com/repos/pricesmart/elysium-dm-code/pulls/933"
files_url = f"{pr_url}/files"

pr_data = requests.get(pr_url, headers=headers).json()
files_data = requests.get(files_url, headers=headers, params={"per_page": 100}).json()

# Define claims from PR description
claims_to_verify = [
    {
        "claim": "Updated dbt YAML schema files to fix parsing errors",
        "check": lambda files: len([f for f in files if f['filename'].endswith('.yml')]) > 0,
        "evidence_key": "yaml_files"
    },
    {
        "claim": "Fixed deprecated generic-test syntax (config nesting)",
        "check": lambda files: any('config:' in f.get('patch', '') for f in files),
        "evidence_key": "config_nesting"
    },
    {
        "claim": "Aligned model names to SQL counterparts",
        "check": lambda files: any('name:' in f.get('patch', '') for f in files if 'yml' in f['filename']),
        "evidence_key": "name_changes"
    },
]

# Verify each claim
results = []
for claim_def in claims_to_verify:
    verified = claim_def["check"](files_data)
    results.append((claim_def["claim"], verified, claim_def["evidence_key"]))

# Generate report
print(generate_verification_report(pr_data, files_data, results))
```

## Output Format

The verification report should include:
1. PR summary (title, author, status)
2. Change statistics (files, lines)
3. Claim-by-claim verification with ✅/❌
4. Evidence excerpts for verified claims
5. Final verdict on PR accuracy
6. Recommendation (approve/request changes)

## Troubleshooting

**Empty patches**: Some files may show `patch: null` if they're too large. Use the `raw_url` to fetch full content.

**API limits**: For large PRs (>100 files), use pagination with `?page=N&per_page=100`.

**Binary files**: Skip files with `status: "modified"` but no patch (binary changes).

## References

- [GitHub PR Files API](https://docs.github.com/en/rest/pulls/pulls?apiVersion=2022-11-28#list-pull-requests-files)
- [GitHub PR API](https://docs.github.com/en/rest/pulls/pulls?apiVersion=2022-11-28#get-a-pull-request)
