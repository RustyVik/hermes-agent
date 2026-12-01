---
title: Configure MCP Servers for GitHub, Jira, and Confluence
description: Step-by-step guide to setting up Model Context Protocol (MCP) servers for GitHub, Jira, and Confluence integration with Hermes Agent. Includes MCP-only enforcement.
name: mcp-servers-setup
triggers:
  - mcp setup
  - configure mcp
  - github mcp
  - jira mcp
  - confluence mcp
  - add mcp servers
  - disable http skills
---

# MCP Servers Setup Guide

## Prerequisites
- Node.js and npm installed (required for npx package execution)
- MCP SDK installed: `pip install mcp`
- GitHub personal access token
- Jira/Confluence API token (for Atlassian cloud instances)

## Step 1: Install Dependencies

```bash
# Install Node.js if not present
apt-get update && apt-get install -y nodejs npm

# Install MCP SDK
pip install mcp
```

## Step 2: Configure MCP Servers

Edit `~/.hermes/config.yaml`:

```yaml
mcp_servers:
  github:
    command: "npx"
    args: ["-y", "@missionsquad/mcp-github"]
    env:
      GITHUB_TOKEN: "${GITHUB_TOKEN}"
    timeout: 60
  
  jira:
    command: "npx"
    args: ["-y", "mcp-jira-cloud"]
    env:
      JIRA_URL: "${JIRA_URL}"
      JIRA_EMAIL: "${JIRA_EMAIL}"
      JIRA_API_TOKEN: "${JIRA_API_TOKEN}"
    timeout: 60
  
  confluence:
    command: "npx"
    args: ["-y", "@devpuccino/mcp-confluence"]
    env:
      CONFLUENCE_DOMAIN: "${CONFLUENCE_DOMAIN}"
      CONFLUENCE_EMAIL: "${CONFLUENCE_EMAIL}"
      CONFLUENCE_API_TOKEN: "${CONFLUENCE_API_TOKEN}"
    timeout: 60
```

**Environment Variables** (add to `~/.hermes/.env`):
```bash
# GitHub
export GITHUB_TOKEN="ghp_your_token_here"

# Jira
export JIRA_URL="https://your-domain.atlassian.net"
export JIRA_EMAIL="your-email@company.com"
export JIRA_API_TOKEN="your_api_token"

# Confluence (uses same credentials as Jira, but DOMAIN not URL)
export CONFLUENCE_DOMAIN="your-domain.atlassian.net"  # No https:// prefix!
export CONFLUENCE_EMAIL="your-email@company.com"
export CONFLUENCE_API_TOKEN="your_api_token"
```

**Note:** Confluence uses `CONFLUENCE_DOMAIN` (just the domain, no protocol), while Jira uses `JIRA_URL` (full URL).

## Step 3: Enforce MCP-Only Access (Disable HTTP Skills)

To prevent direct HTTP API usage and force MCP-only access, disable the HTTP-based skills:

```yaml
skills:
  external_dirs: []
  disabled:
    # GitHub - use MCP instead
    - github-pr-workflow
    - github-code-review
    - github-issues
    - github-repo-management
    - github-auth
    - github-pr-verification
    - codebase-inspection
    # Jira - use MCP instead
    - jira-operations
```

**Capabilities:**
- **GitHub**: 45 tools (repos, issues, PRs, releases, projects, gists, search)
- **Jira**: 91 tools (issues, sprints, boards, epics, worklogs, bulk operations)
- **Confluence**: 22 tools (pages, blog posts, spaces, comments, attachments)

## Server Selection Guide

### Jira: Atlassian Rovo vs mcp-jira-cloud

**Use `mcp-jira-cloud` for:**
- API token authentication (email + API token)
- 91 tools covering issues, sprints, boards, epics
- Full issue CRUD operations
- **Recommended** for most use cases

**Do NOT use Atlassian Rovo (`https://mcp.atlassian.com/v1/mcp`) for:**
- Direct API token auth (requires OAuth 2.0)
- Simple scripts or automation

**Use Atlassian Rovo only if:**
- You have OAuth 2.0 app credentials
- You need the official Atlassian-maintained tools
- You're building a production integration

## Step 4: Verify Configuration

Test MCP servers directly to ensure they work:

```python
import subprocess
import json
import os

# Set environment variables
os.environ['GITHUB_TOKEN'] = 'your_token'
os.environ['JIRA_URL'] = 'https://your-domain.atlassian.net'
os.environ['JIRA_EMAIL'] = 'your-email@company.com'
os.environ['JIRA_API_TOKEN'] = 'your_token'
os.environ['CONFLUENCE_DOMAIN'] = 'your-domain.atlassian.net'
os.environ['CONFLUENCE_EMAIL'] = 'your-email@company.com'
os.environ['CONFLUENCE_API_TOKEN'] = 'your_token'

def test_mcp_server(name, cmd, env_vars):
    process = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        env=env_vars
    )
    
    # Initialize
    init_request = {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {"name": "test", "version": "1.0"}
        }
    }
    
    process.stdin.write(json.dumps(init_request) + "\n")
    process.stdin.flush()
    
    # Read response
    import select
    readable, _, _ = select.select([process.stdout], [], [], 5)
    if readable:
        response = process.stdout.readline()
        data = json.loads(response)
        print(f"{name}: {data.get('result', {}).get('serverInfo', {})}")
    
    process.terminate()
    process.wait()

# Test all servers
test_mcp_server("GitHub", ["npx", "-y", "@missionsquad/mcp-github"], os.environ)
test_mcp_server("Jira", ["npx", "-y", "mcp-jira-cloud"], os.environ)
test_mcp_server("Confluence", ["npx", "-y", "@devpuccino/mcp-confluence"], os.environ)
```

Or use the Hermes CLI:
```bash
hermes mcp list
hermes mcp test github
hermes mcp test jira
hermes mcp test confluence
```

## Troubleshooting

### "Could not find package" errors
- Package names changed: Use `@missionsquad/mcp-github` (not official @modelcontextprotocol)
- For Jira: Use `mcp-jira-cloud` (actively maintained)
- For Confluence: Use `@devpuccino/mcp-confluence`

### "Missing required environment variables: CONFLUENCE_DOMAIN"
The Confluence MCP server uses `CONFLUENCE_DOMAIN` (just the domain) not `CONFLUENCE_URL`:
```yaml
# ❌ Wrong
CONFLUENCE_URL: "${CONFLUENCE_URL}"  # https://domain.atlassian.net

# ✅ Correct  
CONFLUENCE_DOMAIN: "${CONFLUENCE_DOMAIN}"  # domain.atlassian.net
```

### Permission denied / 401 errors
- Verify tokens are valid and have required scopes
- For GitHub: Token needs `repo`, `read:org`, `read:project` scopes
- For Jira/Confluence: Use API token (not account password) from https://id.atlassian.com/manage-profile/security/api-tokens
- Ensure JIRA_URL includes `https://` prefix

### Atlassian Rovo MCP authentication failures
The **Atlassian Rovo MCP Server** (`https://mcp.atlassian.com/v1/mcp`) requires **OAuth 2.0 authentication**, not API tokens. While API tokens can initialize the connection, tool calls fail with session errors. Use **`mcp-jira-cloud`** instead for API token authentication.

### mcp-jira-cloud "unauthorized" errors
The `mcp-jira-cloud` server requires **explicit authentication** before use. Environment variables alone are not sufficient:

```python
# Required authentication flow
1. Connect to MCP server
2. Call `_internal_jira_set_auth` with camelCase parameters:
   - baseUrl (not base_url)
   - email
   - apiToken (not api_token)
3. Then use other tools
```

**Example authentication:**
```python
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
import asyncio

async def auth_jira():
    server = StdioServerParameters(
        command="npx",
        args=["-y", "mcp-jira-cloud"],
        env={"JIRA_URL": "...", "JIRA_EMAIL": "...", "JIRA_API_TOKEN": "..."}
    )
    
    async with stdio_client(server) as (read, write):
        async with ClientSession(read, write) as session:
            await session.initialize()
            
            # REQUIRED: Explicit auth with camelCase params
            await session.call_tool("_internal_jira_set_auth", {
                "baseUrl": "https://your-domain.atlassian.net",
                "email": "your-email@company.com",
                "apiToken": "your-api-token"
            })
            
            # Now tools work
            result = await session.call_tool("jira_get_my_open_issues", {})
```

**Key points:**
- Parameter names are **camelCase**: `baseUrl`, `apiToken` (not snake_case)
- Auth persists for the session
- Use `jira_auth_status` to verify authentication
- 91 tools available after auth

### HTTP skills still being used instead of MCP
If the agent still tries to use `curl` or direct API calls, verify:
1. Skills are properly disabled in config
2. MCP servers are connected (check startup logs)
3. Tool names use `mcp_` prefix (e.g., `mcp_github_create_issue`)

### MCP SDK not found
```bash
pip install mcp
# or
pip3 install mcp
```

### Node.js/npm not found
```bash
# Ubuntu/Debian
apt-get install -y nodejs npm

# Or use nvm for version management
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.0/install.sh | bash
nvm install node
```

## Usage Examples

After setup, MCP tools are available with the `mcp_{server}_{tool}` naming pattern:

### GitHub (45 tools)
- `mcp_github_create_issue` - Create GitHub issue
- `mcp_github_search_issues` - Search issues
- `mcp_github_create_pull_request` - Create PR
- `mcp_github_get_file_contents` - Read files
- `mcp_github_push_files` - Commit multiple files

### Jira (91 tools)
**Note:** Requires explicit authentication via `_internal_jira_set_auth` before use (see Troubleshooting section).

**Auth tools:**
- `_internal_jira_set_auth` - Set credentials (required first step)
- `jira_auth_status` - Check authentication status
- `jira_whoami` - Get current user info

**Issue tools:**
- `jira_create_issue` - Create Jira ticket
- `jira_get_issue` - Get issue details
- `jira_search_issues` - Search with JQL
- `jira_get_my_open_issues` - Get assigned open issues
- `jira_search_issues_summary` - Search with summary output
- `jira_resolve` - Resolve an issue

**Workflow tools:**
- `jira_transition_issue` - Change status
- `jira_add_comment` - Add comments
- `jira_get_transitions` - List available transitions

**Agile tools:**
- `jira_get_board_sprints` - List sprints
- `jira_get_sprint_issues` - Get sprint issues
- `jira_create_sprint` - Create new sprint
- `jira_add_issues_to_sprint` - Add issues to sprint

### Confluence (22 tools)
- `mcp_confluence_create_page` - Create page
- `mcp_confluence_get_page` - Read page content
- `mcp_confluence_update_page` - Edit page
- `mcp_confluence_list_pages` - List pages in space
- `mcp_confluence_create_blog_post` - Create blog post

## References

- MCP GitHub Server: https://www.npmjs.com/package/@missionsquad/mcp-github
- MCP Jira Cloud: https://www.npmjs.com/package/mcp-jira-cloud
- MCP Confluence: https://www.npmjs.com/package/@devpuccino/mcp-confluence
- Atlassian API Tokens: https://id.atlassian.com/manage-profile/security/api-tokens
