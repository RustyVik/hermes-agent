---
title: Timesheet Generator from OLM Calendar + Jira
description: Generate Excel timesheets for PriceSmart by parsing OLM calendar exports and fetching assigned Jira tasks. Matches archive format exactly.
name: timesheet-olm-jira-generator
triggers:
  - Generate timesheet from calendar
  - Create timesheet for week
  - OLM to timesheet
  - Jira timesheet
requires:
  - Python with openpyxl
  - Jira MCP server configured or mcporter CLI
  - Access to Timesheets folder and Archive subfolder
---

# Timesheet Generator: OLM Calendar + Jira Integration

Generate Excel timesheets for PriceSmart by combining calendar events with Jira assigned tasks.

## Prerequisites

1. **Timesheet Archive**: `~/.hermes/PSMT/Timesheets/Archive/` contains reference files
2. **Latest OLM file**: Calendar export from Outlook (typically in `~/.hermes/PSMT/Timesheets/`)
3. **Jira Access**: MCP server configured in `~/.hermes/config.yaml` or mcporter CLI
4. **Output Location**: `~/.hermes/PSMT/Timesheets/`

## Format Requirements (From Archive)

The output must match this exact structure:
- **Sheet name**: "Sheet" (not "Timesheet")
- **Columns**: Clocked In (datetime), Clocked Out (datetime), Duration (numeric), Comment (text)
- **Header**: Bold text
- **Datetime format**: `YYYY-MM-DD HH:MM:SS` (datetime objects, not time strings)
- **Duration**: Numeric hours (e.g., 0.5, 1.0, 8.0)
- **Standard widths**: Col A=20, Col B=13, Col C=10, Col D=69

## Workflow Steps

### 1. Locate Files

Find latest files in timesheet directory:
```bash
cd ~/.hermes/PSMT/Timesheets
ls -la *.olm *.xlsx 2>/dev/null
ls -la Archive/*.xlsx | tail -5
```

### 2. Parse OLM Calendar

Extract events and apply timezone adjustment (-7 hours for Central America to Pacific):

```python
# Key logic:
# - OLM events are in Central America timezone (UTC-6 or UTC-7)
# - Subtract 7 hours to convert to Pacific (San Diego)
# - Filter events for target week (Monday-Friday)
# - Skip "No Meetings" and similar placeholder events
```

### 3. Fetch Jira Tasks

Query assigned tasks in current active sprint:

```bash
# Using mcporter with MCP Jira server
mcporter mcp-jira-server call search --arg '{"jql": "assignee = currentUser() AND sprint in openSprints()", "fields": "summary,key,issuetype"}'
```

Parse JSON response for:
- Issue key (e.g., ELSM-2092)
- Summary/title
- Issue type (Story, Task, Bug)

### 4. Generate Timesheet Logic

**Workday Rules:**
- Standard day: 8:00 AM - 4:00 PM (8 hours) if first event starts at 8 AM
- Alternate: 9:00 AM - 5:00 PM if first event starts at 9 AM
- Target: Exactly 8 hours per day, 40 hours per week

**Row Types:**
1. **Calendar Events**: Direct from OLM (adjusted for timezone)
2. **Filler Rows**: Blank comment rows to fill gaps between events
3. **Jira Tasks**: Assigned tasks from current sprint to fill remaining hours

**Gap Filling Strategy:**
- Add rows with blank comments between calendar events
- If total < 8 hours after calendar events, add Jira task rows
- If still < 8 hours, add generic work rows with blank comments

### 5. Excel Generation

```python
from openpyxl import Workbook
from openpyxl.styles import Font
from datetime import datetime, timedelta

wb = Workbook()
ws = wb.active
ws.title = "Sheet"  # CRITICAL: Must be "Sheet"

# Headers
headers = ["Clocked In", "Clocked Out", "Duration", "Comment"]
ws.append(headers)
for cell in ws[1]:
    cell.font = Font(bold=True)

# Add rows as datetime objects (not strings)
# ws.append([datetime_obj, datetime_obj, duration, comment])

# Set column widths
ws.column_dimensions['A'].width = 20
ws.column_dimensions['B'].width = 13
ws.column_dimensions['C'].width = 10
ws.column_dimensions['D'].width = 69

# Save with date format
filename = f"Timesheet-PS-VB-{start_date.strftime('%m%d%Y')}.xlsx"
```

## Example Output Structure

| Clocked In | Clocked Out | Duration | Comment |
|------------|-------------|----------|---------|
| 2026-05-11 08:00:00 | 2026-05-11 09:30:00 | 1.5 | ITSS Sprint Showcase |
| 2026-05-11 10:00:00 | 2026-05-11 10:30:00 | 0.5 | Elysium team Meet & Greet |
| 2026-05-11 10:30:00 | 2026-05-11 11:30:00 | 1.0 | (blank) |
| 2026-05-11 11:30:00 | 2026-05-11 16:00:00 | 4.5 | Escazu tour |
| 2026-05-11 16:00:00 | 2026-05-11 16:00:00 | 0.5 | (blank filler) |

## Common Issues & Fixes

**Issue**: Timesheet doesn't open correctly in Excel
- **Fix**: Ensure Clocked In/Out are datetime objects, not strings
- **Fix**: Verify sheet name is exactly "Sheet"

**Issue**: Jira tasks not fetching
- **Fix**: Check MCP server is running: `mcporter servers list`
- **Fix**: Verify Jira token is valid and not expired

**Issue**: Calendar times are wrong
- **Fix**: Confirm timezone offset (typically -7 for Costa Rica to Pacific)
- **Fix**: Check if OLM exports in UTC or local time

## File Naming Convention

```
Timesheet-PS-{INITIALS}-{MMDDYYYY}.xlsx
```

Example: `Timesheet-PS-VB-05112026.xlsx`
