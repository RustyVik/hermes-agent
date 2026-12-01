---
name: timesheet-multi-agent-workflow
title: Multi-Agent Timesheet Generation Workflow
description: Complete workflow for generating timesheets using calendar data and Jira sprint tasks with distributed agent execution
triggers:
  - timesheet generation
  - calendar to timesheet
  - jira timesheet
  - multi-agent workflow
---

# Multi-Agent Timesheet Generation Workflow

Generates a complete timesheet by combining calendar events with Jira sprint tasks, distributed across multiple specialized agents.

## Workflow Overview

```
┌─────────────┐    ┌─────────────┐    ┌─────────────┐
│   Agent 1   │───▶│   Agent 2   │───▶│   Agent 3   │
│  Calendar   │    │    Jira     │    │   Format    │
│  Parser     │    │   Query     │    │  & Export   │
└─────────────┘    └─────────────┘    └─────────────┘
```

## Step 1: Calendar Parser Agent

**Task:** Extract and format calendar events from OLM file

**Input:**
- Calendar.olm file path
- Target week (date range)
- Archive folder for reference format

**Process:**
1. Read Calendar.olm using read_olm_calendar()
2. Parse events for target week
3. Adjust timezone (subtract 7 hours for Central America to Pacific)
4. Group events by day
5. Create initial timesheet rows:
   - Calendar events with exact times
   - Empty filler rows to reach 8h/day
6. Calculate initial durations

**Output:**
- JSON structure with daily time blocks
- Total hours calculated
- Gaps identified for Jira task placement

## Step 2: Jira Query Agent

**Task:** Fetch sprint tasks and prepare for distribution

**Input:**
- Sprint name (e.g., "El Sprint 2026.19")
- Jira credentials (email + API token)
- Max hours per task constraint

**Process:**
1. Query Jira API for assigned tasks in sprint
2. Filter for completed tasks (status = Done)
3. Extract: Key, Summary, Type, Completed Date
4. Apply max duration constraint (default: 2h per task)
5. Split longer tasks into multiple entries if needed
6. Prepare task list with formatted comments (5 words max)

**JQL Query:**
```sql
project = * AND Sprint = "{sprint_name}" AND assignee = currentUser() AND status = Done
```

**Output:**
- List of tasks with assigned durations
- Formatted comments ready for timesheet
- Split tasks if original estimate > 2h

## Step 3: Distribution Agent

**Task:** Place Jira tasks into empty timesheet slots

**Constraints:**
- No task exceeds 2 hours
- No time window exceeds 3 hours
- Total must equal exactly 40 hours
- Preserve calendar event times exactly

**Distribution Algorithm:**
```python
def distribute_tasks(timesheet_rows, jira_tasks):
    # Sort empty slots by date and time
    empty_slots = [r for r in timesheet_rows if r.comment == '']
    
    for task in jira_tasks:
        remaining = task.duration
        while remaining > 0:
            # Find slot that can accommodate task chunk
            slot = find_slot_with_capacity(empty_slots, max_chunk=2.0)
            chunk = min(remaining, 2.0, slot.capacity)
            slot.comment = f"{task.key}: {task.summary}"
            remaining -= chunk
            if remaining > 0:
                # Task spans multiple slots
                task.split = True
```

## Step 4: Format & Export Agent

**Task:** Create final Excel file matching archive format

**Process:**
1. Read most recent archive file for reference format
2. Apply same column structure:
   - Clocked In
   - Clocked Out  
   - Duration
   - Comment
3. Format times as HH:MM:SS
4. Format durations as decimal hours
5. Save with naming convention: `Timesheet-PS-{initials}-{MMDDYYYY}.xlsx`

## Complete Workflow Script

```python
#!/usr/bin/env python3
"""Multi-agent timesheet generation workflow"""
import subprocess
import json
import os
from datetime import datetime, timedelta

# Configuration
CALENDAR_PATH = "/path/to/Calendar.olm"
ARCHIVE_FOLDER = "/path/to/archive"
OUTPUT_FOLDER = "/path/to/timesheets"
WEEK_START = "2026-05-18"
WEEK_END = "2026-05-22"
SPRINT = "El Sprint 2026.19"
MAX_TASK_HOURS = 2.0
MAX_WINDOW_HOURS = 3.0
TARGET_HOURS = 40.0

def agent_calendar_parser():
    """Step 1: Parse calendar and create base timesheet"""
    # Implementation details...
    pass

def agent_jira_query():
    """Step 2: Query Jira for sprint tasks"""
    # Implementation details...
    pass

def agent_distribute():
    """Step 3: Distribute tasks into timesheet"""
    # Implementation details...
    pass

def agent_format_export():
    """Step 4: Format and save Excel file"""
    # Implementation details...
    pass

if __name__ == "__main__":
    # Execute workflow
    calendar_data = agent_calendar_parser()
    jira_tasks = agent_jira_query()
    distributed = agent_distribute(calendar_data, jira_tasks)
    agent_format_export(distributed)
```

## Verification Checklist

- [ ] Total duration equals exactly 40 hours
- [ ] No single task entry exceeds 2 hours
- [ ] No time window exceeds 3 hours
- [ ] Calendar event times preserved exactly
- [ ] Archive format matched (columns, formatting)
- [ ] Filename follows convention
- [ ] All Jira tasks from sprint included

## Common Issues

**Issue:** Calendar timezone offset wrong
**Fix:** Verify source timezone (OLM from Outlook/Exchange)

**Issue:** Jira API authentication fails
**Fix:** Check API token validity at https://id.atlassian.com/manage-profile/security/api-tokens

**Issue:** Total hours don't equal 40
**Fix:** Adjust filler row durations to compensate

**Issue:** Archive format changed
**Fix:** Always read most recent archive file as reference

## Variations

- **Different sprint:** Change SPRINT variable
- **Different week:** Adjust WEEK_START/WEEK_END
- **Different max hours:** Adjust MAX_TASK_HOURS
- **Include in-progress tasks:** Change JQL from `status = Done` to `status in (Done, "In Progress")`