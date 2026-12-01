---
name: jira-operations
description: Connect to Jira, query issues, check permissions, and perform ticket operations via REST API. Works with Jira Cloud and extracts credentials from environment variables.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [Jira, Project-Management, Ticketing, API]
    related_skills: []
---

# Jira Operations

Connect to Jira Cloud, check access permissions, query issues, and perform ticket operations programmatically via the REST API.

## Prerequisites

Jira credentials must be configured as environment variables:
- `JIRA_URL` — Your Jira instance URL (e.g., `https://company.atlassian.net`)
- `JIRA_EMAIL` — Your Jira email address
- `JIRA_API_TOKEN` — Your Jira API token (create at https://id.atlassian.com/manage-profile/security/api-tokens)

## Quick Start

```python
import requests
import os

# Get credentials from environment
jira_url = os.environ.get('JIRA_URL')
jira_email = os.environ.get('JIRA_EMAIL')
jira_token = os.environ.get('JIRA_API_TOKEN')

auth = (jira_email, jira_token)
headers = {"Accept": "application/json", "Content-Type": "application/json"}

# Test connection
response = requests.get(f"{jira_url}/rest/api/3/myself", auth=auth, headers=headers)
if response.status_code == 200:
    print(f"Connected as: {response.json()['displayName']}")
```

## 1. Checking Permissions

Before performing operations, verify your access level:

```bash
# Check permissions
curl -s -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  "$JIRA_URL/rest/api/3/mypermissions" | python3 -c "
import json, sys
data = json.load(sys.stdin)
perms = data.get('permissions', {})

key_perms = ['BROWSE_PROJECTS', 'CREATE_ISSUES', 'EDIT_ISSUES', 
             'ASSIGN_ISSUES', 'TRANSITION_ISSUES']
for p in key_perms:
    have = perms.get(p, {}).get('havePermission', False)
    print(f\"{'✅' if have else '❌'} {p}\")
"
```

**Permission Levels:**
- `BROWSE_PROJECTS` — Required to view issues in projects
- `CREATE_ISSUES` — Required to create tickets
- `EDIT_ISSUES` — Required to update ticket fields
- `TRANSITION_ISSUES` — Required to change ticket status

If you lack `BROWSE_PROJECTS`, you won't see any issues assigned to you. Contact your Jira admin to request access.

## 2. Listing Accessible Projects

```python
import requests
import os

jira_url = os.environ.get('JIRA_URL')
auth = (os.environ.get('JIRA_EMAIL'), os.environ.get('JIRA_API_TOKEN'))
headers = {"Accept": "application/json"}

response = requests.get(f"{jira_url}/rest/api/3/project", auth=auth, headers=headers)
projects = response.json()

print(f"Accessible Projects ({len(projects)}):")
for p in projects:
    print(f"  {p['key']}: {p['name']} ({p['projectTypeKey']})")
```

**With curl:**

```bash
curl -s -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  "$JIRA_URL/rest/api/3/project" | python3 -c "
import json, sys
for p in json.load(sys.stdin):
    print(f\"{p['key']}: {p['name']}\")
"
```

## 3. Querying Issues

### Search for Issues (JQL)

```python
import requests
import urllib.parse

jira_url = os.environ.get('JIRA_URL')
auth = (os.environ.get('JIRA_EMAIL'), os.environ.get('JIRA_API_TOKEN'))

# Build JQL query
jql = "assignee = currentUser() AND status != Done"
encoded_jql = urllib.parse.quote(jql)

search_url = f"{jira_url}/rest/api/3/search/jql?jql={encoded_jql}&maxResults=20"
response = requests.get(search_url, auth=auth, headers={"Accept": "application/json"})

data = response.json()
issues = data.get('issues', [])
total = data.get('total', 0)

print(f"Found {len(issues)} of {total} issues:")
for issue in issues:
    key = issue['key']
    fields = issue['fields']
    summary = fields.get('summary', 'No summary')
    status = fields.get('status', {}).get('name', 'Unknown')
    print(f"  {key}: {status} - {summary}")
```

### Common JQL Queries

| Query | Description |
|-------|-------------|
| `assignee = currentUser() AND status != Done` | Your open tickets |
| `project = PROJ AND assignee = currentUser()` | Your tickets in a project |
| `text ~ "search term"` | Search in summary/description |
| `updated >= -7d` | Updated in last 7 days |
| `priority = Highest` | High priority tickets |

### Get Specific Issue Details

```bash
# Get full details for a ticket
curl -s -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  "$JIRA_URL/rest/api/3/issue/PROJ-123" | python3 -c "
import json, sys
data = json.load(sys.stdin)
fields = data['fields']
print(f\"Key: {data['key']}\")
print(f\"Summary: {fields['summary']}\")
print(f\"Status: {fields['status']['name']}\")
print(f\"Assignee: {fields.get('assignee', {}).get('displayName', 'Unassigned')}\")
print(f\"Priority: {fields.get('priority', {}).get('name', 'None')}\")
print(f\"Created: {fields['created'][:10]}\")
"
```

## 4. Transitioning Issues (Changing Status)

### Step 1: Get Available Transitions

```bash
# List available status transitions for a ticket
curl -s -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  "$JIRA_URL/rest/api/3/issue/PROJ-123/transitions" | python3 -c "
import json, sys
data = json.load(sys.stdin)
for t in data.get('transitions', []):
    print(f\"ID: {t['id']} -> {t['to']['name']} ({t['name']})\")
"
```

### Step 2: Perform Transition

```bash
# Move ticket to "In Progress" (transition ID 31)
curl -s -X POST -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"transition": {"id": "31"}}' \
  "$JIRA_URL/rest/api/3/issue/PROJ-123/transitions"

# Verify the change
curl -s -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  "$JIRA_URL/rest/api/3/issue/PROJ-123?fields=status" | python3 -c "
import json, sys
data = json.load(sys.stdin)
print(f\"New status: {data['fields']['status']['name']}\")
"
```

### Common Transition IDs (varies by project)

Typical workflow transitions:
- `11` → Backlog
- `21` → Selected for Development
- `31` → In Progress
- `41` → Done
- `51` → Inbox

**Always fetch transitions first** — IDs vary by project configuration.

## 5. Creating Issues

```python
import requests
import json

jira_url = os.environ.get('JIRA_URL')
auth = (os.environ.get('JIRA_EMAIL'), os.environ.get('JIRA_API_TOKEN'))

payload = {
    "fields": {
        "project": {"key": "PROJ"},
        "summary": "New feature request",
        "description": {
            "type": "doc",
            "version": 1,
            "content": [
                {"type": "paragraph", "content": [{"type": "text", "text": "Description here"}]}
            ]
        },
        "issuetype": {"name": "Task"},
        "priority": {"name": "Medium"}
    }
}

response = requests.post(
    f"{jira_url}/rest/api/3/issue",
    auth=auth,
    headers={"Content-Type": "application/json"},
    json=payload
)

if response.status_code == 201:
    print(f"Created: {response.json()['key']}")
else:
    print(f"Error: {response.status_code}")
    print(response.text)
```

## 6. Adding Comments

```bash
# Add a comment to an issue
curl -s -X POST -u "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "body": {
      "type": "doc",
      "version": 1,
      "content": [
        {"type": "paragraph", "content": [{"type": "text", "text": "This is a comment"}]}
      ]
    }
  }' \
  "$JIRA_URL/rest/api/3/issue/PROJ-123/comment"
```

## Troubleshooting

### "No issues found" but project exists
You likely lack `BROWSE_PROJECTS` permission. Check permissions with the mypermissions endpoint.

### 401 Authentication errors
- Verify your API token hasn't expired
- Check that `JIRA_EMAIL` matches the email used to create the token
- Ensure `JIRA_URL` includes `https://` and no trailing slash

### 403 Forbidden
You don't have permission to perform that operation (e.g., transitioning a ticket you don't own).

### API version mismatch
Jira Cloud uses API v3. Jira Server/Data Center may use v2. Adjust URLs accordingly (`/rest/api/2/` vs `/rest/api/3/`).

## Full Example: Your Open Tickets

```python
import requests
import os

jira_url = os.environ.get('JIRA_URL')
jira_email = os.environ.get('JIRA_EMAIL')
jira_token = os.environ.get('JIRA_API_TOKEN')

if not all([jira_url, jira_email, jira_token]):
    print("Error: Jira credentials not configured")
    exit(1)

auth = (jira_email, jira_token)
headers = {"Accept": "application/json"}

# Get your open tickets
search_url = f"{jira_url}/rest/api/3/search/jql"
params = {
    "jql": "assignee = currentUser() AND status != Done ORDER BY updated DESC",
    "maxResults": 20,
    "fields": "summary,status,priority,updated"
}

response = requests.get(search_url, auth=auth, headers=headers, params=params)
data = response.json()

issues = data.get('issues', [])
print(f"Your Open Tickets ({len(issues)} of {data.get('total', 0)}):")
print("=" * 60)

for issue in issues:
    key = issue['key']
    fields = issue['fields']
    summary = fields.get('summary', 'No summary')
    status = fields.get('status', {}).get('name', 'Unknown')
    priority = fields.get('priority', {}).get('name', 'None')
    
    status_icon = '✅' if status in ['Done', 'Closed'] else '🟡' if status in ['In Progress'] else '🟢'
    print(f"{status_icon} {key} | {status} | {priority}")
    print(f"   {summary}\n")
```

## References

- [Jira REST API Documentation](https://developer.atlassian.com/cloud/jira/platform/rest/v3/)
- [JQL Reference](https://support.atlassian.com/jira-software-cloud/docs/advanced-search-reference-jql-fields/)
- [Creating API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)
