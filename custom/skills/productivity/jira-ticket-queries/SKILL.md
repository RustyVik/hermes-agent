---
title: Query Jira Tickets via REST API
description: Fetch Jira tickets assigned to you or matching JQL queries using the Jira REST API v3. Handles credential loading from .env files and API version compatibility.
name: jira-ticket-queries
triggers:
  - jira tickets assigned to me
  - my jira tickets
  - fetch jira issues
  - jql query
  - get jira tickets
---

# Jira Ticket Queries

Query Jira tickets using the REST API v3. This approach is more reliable than MCP servers for Jira Cloud when environment variable passthrough is inconsistent.

## Prerequisites

- Jira Cloud instance with API token
- Credentials stored in `~/.hermes/.env`:
  ```bash
  JIRA_URL=https://your-domain.atlassian.net
  JIRA_EMAIL=your-email@company.com
  JIRA_API_TOKEN=your_api_token
  ```

## Approach

### 1. Load Credentials from .env File

MCP servers often fail to pick up environment variables. Load them explicitly:

```python
def load_env_file(filepath):
    env_vars = {}
    try:
        with open(filepath, 'r') as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith('#') and '=' in line:
                    key, value = line.split('=', 1)
                    env_vars[key] = value
    except FileNotFoundError:
        pass
    return env_vars

# Load from ~/.hermes/.env
env_path = os.path.expanduser('~/.hermes/.env')
env_vars = load_env_file(env_path)

jira_url = env_vars.get('JIRA_URL')
email = env_vars.get('JIRA_EMAIL')
api_token = env_vars.get('JIRA_API_TOKEN')
```

### 2. Use Jira API v3 (v2 is Deprecated)

**Important:** Jira API v2 endpoints like `/rest/api/2/search` return HTTP 410 (Gone). Use v3:

```python
# ❌ Deprecated - returns 410
GET /rest/api/2/search?jql=...

# ✅ Correct - use v3 with POST
POST /rest/api/3/search/jql
```

### 3. Execute Query

```python
import requests

jql = "assignee = currentUser() AND statusCategory != Done ORDER BY priority DESC, updated DESC"

response = requests.post(
    f"{jira_url}/rest/api/3/search/jql",
    auth=(email, api_token),
    headers={'Content-Type': 'application/json'},
    json={
        'jql': jql,
        'maxResults': 20,
        'fields': ['summary', 'status', 'priority', 'issuetype', 'updated', 'project']
    },
    timeout=30
)

data = response.json()
issues = data.get('issues', [])
```

## Common JQL Queries

| Query | JQL |
|-------|-----|
| My open tickets | `assignee = currentUser() AND statusCategory != Done` |
| Tickets in specific project | `project = PROJECTKEY AND status != Done` |
| High priority tickets | `priority = High AND assignee = currentUser()` |
| Recently updated | `updated >= -7d AND assignee = currentUser()` |
| Tickets I'm watching | `watcher = currentUser()` |

## Pitfalls

- **Identity and completeness:** Verify `/rest/api/3/myself` before treating `currentUser()` as the requester. Follow `nextPageToken` until `isLast` is true or no next token remains; report totals only after collecting all pages.
- **Open status filtering:** Use `statusCategory != Done` instead of excluding named statuses; workflows can use other completion names.
- **Profile-safe credentials:** Resolve `.env` under `$HERMES_HOME`, falling back to `~/.hermes`. Parse with `dotenv_values`, allow environment overrides, and never print secret values.
- **Endpoint deprecation scope:** The legacy `/rest/api/2/search` and `/rest/api/3/search` endpoints are retired; use `/rest/api/3/search/jql`. This does not mean the entire Jira REST API v2 is deprecated.

1. **MCP credential issues**: MCP servers may not pick up env vars even when configured. Load credentials explicitly from .env file.

2. **API v2 deprecation**: Atlassian removed API v2 search endpoint. Always use v3 with POST.

3. **Authentication**: Use email + API token (not password). Generate token at: https://id.atlassian.com/manage-profile/security/api-tokens

4. **Cloud vs Server**: This approach is for Jira Cloud. On-premise/Data Center instances may use different endpoints.

## Full Example

```python
import requests
import json
import os

def get_my_jira_tickets():
    # Load credentials
    env_path = os.path.expanduser('~/.hermes/.env')
    env_vars = {}
    with open(env_path, 'r') as f:
        for line in f:
            if line.strip() and not line.startswith('#') and '=' in line:
                key, value = line.split('=', 1)
                env_vars[key] = value
    
    jira_url = env_vars.get('JIRA_URL')
    email = env_vars.get('JIRA_EMAIL')
    api_token = env_vars.get('JIRA_API_TOKEN')
    
    jql = "assignee = currentUser() AND statusCategory != Done ORDER BY priority DESC, updated DESC"
    
    response = requests.post(
        f"{jira_url}/rest/api/3/search/jql",
        auth=(email, api_token),
        headers={'Content-Type': 'application/json'},
        json={
            'jql': jql,
            'maxResults': 20,
            'fields': ['summary', 'status', 'priority', 'issuetype', 'updated', 'project']
        }
    )
    
    return response.json().get('issues', [])
```

## References

- Jira REST API v3 docs: https://developer.atlassian.com/cloud/jira/platform/rest/v3/
- Atlassian API tokens: https://id.atlassian.com/manage-profile/security/api-tokens
