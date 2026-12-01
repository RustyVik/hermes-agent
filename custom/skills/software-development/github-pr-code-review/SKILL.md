---
name: github-pr-code-review
description: Fetch GitHub pull requests and perform code reviews using GitHub API with credentials from ~/.hermes/.env
added: 2026-05-11
---

# GitHub PR Code Review

Fetch pull requests and perform code reviews using the GitHub REST API with credentials stored in `~/.hermes/.env`.

## Prerequisites

- GitHub token stored in `~/.hermes/.env` as `GITHUB_TOKEN`
- OR token in `~/.git-credentials` (extract from URL format: `https://user:token@github.com`)
- Repository access permissions

## Quick Start

### 1. Load Credentials from Env File

```python
import os

def load_env_file(path):
    env_vars = {}
    with open(os.path.expanduser(path), 'r') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                key, value = line.split('=', 1)
                env_vars[key] = value
    return env_vars

env_vars = load_env_file("~/.hermes/.env")
github_token = env_vars.get('GITHUB_TOKEN')
```

### Alternative: Extract from Git Credentials

```python
import re

# ~/.git-credentials format: https://user:token@github.com
with open(os.path.expanduser('~/.git-credentials'), 'r') as f:
    creds = f.read()
    token_match = re.search(r'https://[^:]+:([^@]+)@github\.com', creds)
    github_token = token_match.group(1) if token_match else None
```

### 2. List Pull Requests

```python
import requests

headers = {
    "Accept": "application/vnd.github.v3+json",
    "Authorization": f"token {github_token}"
}

repo = "owner/repo-name"
url = f"https://api.github.com/repos/{repo}/pulls?state=all&per_page=10&sort=created&direction=desc"
response = requests.get(url, headers=headers, timeout=10)
prs = response.json()
```

### 3. Get PR Details and Files

```python
# PR details
pr_url = f"https://api.github.com/repos/{repo}/pulls/{pr_number}"
pr = requests.get(pr_url, headers=headers, timeout=10).json()

# Files changed
files_url = f"https://api.github.com/repos/{repo}/pulls/{pr_number}/files"
files = requests.get(files_url, headers=headers, timeout=10).json()
```

### 4. Code Review Template

Structure your review with:
- **Strengths** - What's done well
- **Issues & Recommendations** - Table with severity (🔴 High / 🟡 Medium / 🟢 Low)
- **Suggested Improvements** - Code snippets
- **Overall Assessment** - Ratings table
- **Action Items** - Checklist

## Finding the Correct Repository

If unsure of exact org/repo name:
1. Check local clones: `git remote -v` in the repo directory
2. Try GitHub API: `curl -s https://api.github.com/orgs/{org}/repos`

## Pitfalls

- **Private repos require auth** - Unauthenticated requests return 404 for private repos
- **Token permissions** - Token needs `repo` scope for private repositories
- **Rate limits** - Authenticated: 5,000 requests/hour
- **Large diffs** - API truncates large patches; may need to fetch raw file content separately

## Example: Complete PR Review Script

```python
import requests
from datetime import datetime

def review_pr(repo, pr_number, token):
    headers = {"Authorization": f"token {token}"}
    
    # Fetch PR and files
    pr = requests.get(f"https://api.github.com/repos/{repo}/pulls/{pr_number}", 
                      headers=headers).json()
    files = requests.get(f"https://api.github.com/repos/{repo}/pulls/{pr_number}/files",
                         headers=headers).json()
    
    # Output review structure
    print(f"## PR #{pr['number']}: {pr['title']}")
    print(f"Author: @{pr['user']['login']}")
    print(f"Files changed: {len(files)}")
    
    for f in files:
        print(f"\n### {f['filename']}")
        print(f"```diff\n{f.get('patch', 'No diff available')[:3000]}\n```")
```
