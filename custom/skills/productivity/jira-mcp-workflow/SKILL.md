---
name: jira-mcp-workflow
title: Jira MCP Integration Workflow
description: Connect to Jira using mcp-jira-cloud MCP server with API token authentication
triggers:
  - jira tickets
  - fetch jira
  - jira mcp
  - list jira issues
---

# Jira MCP Integration Workflow

## Overview
Use mcp-jira-cloud MCP server to interact with Jira via Model Context Protocol.

## Prerequisites
- Jira API token from https://id.atlassian.com/manage-profile/security/api-tokens
- Credentials stored in ~/.hermes/.env:
  ```
  JIRA_URL=https://<company>.atlassian.net
  JIRA_EMAIL=<email>
  JIRA_API_TOKEN=<token>
  ```

## MCP Server Configuration
Add to ~/.hermes/config.yaml:
```yaml
mcp:
  servers:
    jira:
      command: npx
      args:
        - -y
        - mcp-jira-cloud
      env:
        JIRA_URL: https://pricesmart.atlassian.net
        JIRA_EMAIL: v-vbandaru@pricesmart.com
        JIRA_API_TOKEN: ${JIRA_API_TOKEN}
```

## Important Notes
- **Use mcp-jira-cloud**, NOT Atlassian Rovo MCP server
- Atlassian Rovo requires OAuth and doesn't work with API tokens
- mcp-jira-cloud provides 91 Jira tools including:
  - jira_search_jql
  - jira_get_issue
  - jira_create_issue
  - jira_transition_issue
  - jira_add_comment

## Common Queries

### List assigned tickets
```python
# Use jira_search_jql tool
jql = "assignee = currentUser() AND status NOT IN (Done, Closed) ORDER BY updated DESC"
```

### Get issue details
```python
# Use jira_get_issue tool
issue_key = "ELSM-1824"
```

### Search by project
```python
# Use jira_search_jql tool  
jql = "project = ELSM AND status = 'In Progress'"
```

## Troubleshooting
- If "invalid_token": Check JIRA_API_TOKEN is set in environment
- If 404 errors: Verify JIRA_URL format (include https://)
- Server not found: Ensure mcp-jira-cloud is installed (`npm install -g mcp-jira-cloud`)