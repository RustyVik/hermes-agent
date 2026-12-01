---
title: Generate Timesheet from Calendar and Jira
description: Extract calendar events from Outlook OLM files, integrate with Jira tasks, and generate formatted Excel timesheets with work activity comments.
name: timesheet-generation-calendar-jira
triggers:
  - generate timesheet from calendar
  - create timesheet from outlook
  - olm to timesheet
  - timesheet with jira tasks
  - fill timesheet activities
---

# Timesheet Generation from Calendar and Jira

Generate professional timesheets by combining calendar events from Outlook OLM exports with Jira task activities to populate work hours.

## Overview

This workflow:
1. Reads calendar events from Outlook OLM files
2. Adjusts timezones/time offsets as needed
3. Integrates with Jira tasks for the sprint period
4. Fills blank time slots with appropriate work activities
5. Generates Excel timesheets in standard format (8-hour days, 40-hour weeks)

## Prerequisites

- OLM calendar export file from Outlook (typically at `~/.hermes/PSMT/Timesheets/Calendar.olm`)
- Jira API access (URL, email, API token in `~/.hermes/.env`)
- Python libraries: `pandas`, `openpyxl`

## File Locations

Common locations for the OLM calendar file:
- `~/.hermes/PSMT/Timesheets/Calendar.olm`
- `~/timesheets/Calendar.olm`

Inside the OLM (ZIP) file, calendar events are at:
```
Accounts/{email}/Calendar/Calendar.xml
```

Example: `Accounts/v-vbandaru@pricesmart.com/Calendar/Calendar.xml`

## Step-by-Step Process

### 1. Read OLM Calendar File

```python
import zipfile
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta
import math

def parse_olm_datetime(dt_str):
    if not dt_str:
        return None
    try:
        dt_str = dt_str.split('.')[0]
        return datetime.strptime(dt_str, '%Y-%m-%dT%H:%M:%S')
    except:
        return None

with zipfile.ZipFile(olm_path, 'r') as z:
    calendar_xml = z.read('Accounts/EMAIL/Calendar/Calendar.xml')
    root = ET.fromstring(calendar_xml)
    
    events = []
    for appointment in root.findall('appointment'):
        subject = appointment.find('OPFCalendarEventCopySubject')
        start_time = appointment.find('OPFCalendarEventCopyStartTime')
        end_time = appointment.find('OPFCalendarEventCopyEndTime')
        
        if subject is not None and start_time is not None:
            events.append({
                'summary': subject.text,
                'start': parse_olm_datetime(start_time.text),
                'end': parse_olm_datetime(end_time.text) if end_time is not None else None
            })
```

### 2. Filter Events for Date Range

```python
target_start = datetime(2026, 4, 27)
target_end = datetime(2026, 5, 2)

filtered_events = [
    e for e in events 
    if e.get('start') and target_start <= e['start'] < target_end
]
```

### 3. Adjust Times (Timezone Conversion)

OLM files store times in the original timezone (e.g., Central America). Convert to your local timezone:

```python
# Common conversion: Central America (-7 hours) to Pacific
for e in filtered_events:
    e['start'] = e['start'] - timedelta(hours=7)
    e['end'] = e['end'] - timedelta(hours=7)
```

Verify the conversion by checking if event times align with your actual calendar.

### 4. Query Jira for Sprint Tasks

**Note:** Use Jira REST API v3 (v2 is deprecated). Use requests auth tuple directly.

```python
import requests
import os

# Load credentials from ~/.hermes/.env
def load_env_file(filepath):
    env_vars = {}
    with open(filepath, 'r') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                key, value = line.split('=', 1)
                env_vars[key] = value
    return env_vars

env_vars = load_env_file(os.path.expanduser('~/.hermes/.env'))
jira_url = env_vars.get('JIRA_URL')
email = env_vars.get('JIRA_EMAIL')
api_token = env_vars.get('JIRA_API_TOKEN')

# Query specific sprint by name
jql = "sprint = '2026.18' AND assignee = currentUser() ORDER BY updated DESC"

response = requests.post(
    f"{jira_url}/rest/api/3/search/jql",
    auth=(email, api_token),  # Use auth tuple, not base64
    headers={'Content-Type': 'application/json'},
    json={
        'jql': jql,
        'maxResults': 50,
        'fields': ['summary', 'status', 'issuetype']
    },
    timeout=30
)

tasks = response.json().get('issues', [])
# Map to short descriptions (max 7 words)
jira_descriptions = {
    'ELSM-1986': 'MySQL-to-Snowflake Migration Framework design',
    'ELSM-1859': 'AS400 data ingestion reliability improvements',
    'ELSM-2069': 'Azure Databricks Access Connector setup',
    'ELSM-2068': 'Dev Storage Container Azure creation',
    'ELSM-2051': 'AI agent architecture presentation prep',
    'ELSM-1981': 'AI agents POC execution preparation'
}
```

#### Finding Active Sprints

If you need to identify which sprint covers your timesheet period:

```python
# Get all boards
boards_url = f"{jira_url}/rest/agile/1.0/board"
boards_response = requests.get(boards_url, headers=headers)
boards = boards_response.json().get('values', [])

# Get sprints from each board
all_sprints = []
for board in boards:
    if board.get('type') == 'scrum':
        sprints_url = f"{jira_url}/rest/agile/1.0/board/{board['id']}/sprint?state=active,future,closed&maxResults=50"
        sprints_response = requests.get(sprints_url, headers=headers)
        for sprint in sprints_response.json().get('values', []):
            sprint['board_name'] = board['name']
            all_sprints.append(sprint)

# Filter sprints covering your date range
target_week_start = datetime(2026, 5, 4)
target_week_end = datetime(2026, 5, 8)
```

### 5. Map Jira Tasks to Short Descriptions

Create concise descriptions from Jira summaries (max 7 words):

```python
# Map Jira keys to short descriptions (max 7 words)
jira_descriptions = {}
for task in tasks:
    key = task['key']
    summary = task['fields'].get('summary', '')
    # Truncate to max 7 words
    words = summary.split()[:7]
    short_desc = ' '.join(words)
    jira_descriptions[key] = short_desc
```

### 6. Build Timesheet - Fill Empty Slots with Jira Tasks

**IMPORTANT:** Calendar event comments are PRESERVED. Only fill empty (blank) slots with Jira tasks.

```python
from datetime import datetime, timedelta

def ceil_to_hour(dt):
    if dt.minute > 0 or dt.second > 0:
        return dt.replace(minute=0, second=0) + timedelta(hours=1)
    return dt

all_rows = []

# Process each day
for date in week_dates:
    day_events = events_by_date.get(date, [])
    
    if not day_events:
        # No events - 8hr blank row
        day_start = datetime.combine(date, datetime.min.time().replace(hour=8))
        all_rows.append({
            'Clocked In': day_start,
            'Clocked Out': day_start + timedelta(hours=8),
            'Duration': 8,
            'Comment': ''  # Will be filled with Jira task
        })
        continue
    
    # Round events up to hours, merge overlaps
    # ... (see calendar-to-timesheet skill for full merging logic)
    
    # Build rows with gaps
    current_time = day_start
    day_rows = []
    
    for item in merged_events:
        # Add gap row (empty - to be filled with Jira)
        if current_time < item['start']:
            gap_hours = int((item['start'] - current_time).total_seconds() / 3600)
            if gap_hours > 0:
                day_rows.append({
                    'Clocked In': current_time,
                    'Clocked Out': item['start'],
                    'Duration': gap_hours,
                    'Comment': ''  # Empty - for Jira task
                })
        
        # Add calendar event (PRESERVED - do not overwrite)
        event_hours = int((item['end'] - item['start']).total_seconds() / 3600)
        day_rows.append({
            'Clocked In': item['start'],
            'Clocked Out': item['end'],
            'Duration': event_hours,
            'Comment': item['subject']  # Keep original calendar comment
        })
        
        current_time = item['end']
    
    # Fill end-of-day gap
    if current_time < day_end:
        remaining = int((day_end - current_time).total_seconds() / 3600)
        if remaining > 0:
            day_rows.append({
                'Clocked In': current_time,
                'Clocked Out': day_end,
                'Duration': remaining,
                'Comment': ''  # Empty - for Jira task
            })
    
    all_rows.extend(day_rows)
```

### 7. Distribute Jira Tasks to Empty Slots

After building the timesheet with calendar events, fill empty slots with Jira tasks:

```python
# Identify empty slots (blank comments)
empty_indices = [i for i, r in enumerate(all_rows) if not r['Comment']]

# Distribute Jira tasks based on relevance/context
# Example: Assign related tasks to days with related calendar events
assignments = {
    0: 'ELSM-1986',   # Mon 6h - MySQL migration (before Databricks kickoff)
    2: 'ELSM-2069',   # Mon 1h - Databricks connector (after kickoff)
    3: 'ELSM-1859',   # Tue 1h - AS400 reliability
    5: 'ELSM-1859',   # Tue 2h - AS400 reliability
    7: 'ELSM-1859',   # Tue 3h - AS400 reliability
    8: 'ELSM-2068',   # Wed 1h - Storage container (before workshop)
    10: 'ELSM-2068',  # Wed 1h - Storage container
    13: 'ELSM-2069',  # Wed 1h - Databricks connector
    15: 'ELSM-2051',  # Thu 2h - AI presentation (before sprint review)
    18: 'ELSM-2051',  # Thu 3h - AI presentation (after review)
    20: 'ELSM-1981',  # Fri 1h - AI POC
    23: 'ELSM-1981',  # Fri 1h - AI POC
    26: 'ELSM-1981',  # Fri 2h - AI POC
}

for idx, task_key in assignments.items():
    if idx < len(all_rows) and not all_rows[idx]['Comment']:
        all_rows[idx]['Comment'] = jira_descriptions.get(task_key, 'Development work')

# Verify total
assert sum(r['Duration'] for r in all_rows) == 40, "Total must be 40 hours"
```

### 8. Export to Excel

```python
import pandas as pd

df = pd.DataFrame(all_rows)
df.to_excel('Timesheet-PS-VB-05012026.xlsx', index=False, engine='openpyxl')
```

## Business Rules

1. **8-hour days**: 
   - Days starting at 8am end at 4pm
   - Days starting at 9am end at 5pm

2. **Duration rounding**: Round up to next full hour (minimum 1 hour per event)

3. **Cancelled events**: Skip events marked as "Canceled:"

4. **Overlapping events**: Merge overlapping calendar events with " / " separator

5. **Comments**:
   - **PRESERVE** calendar event comments - do NOT overwrite
   - Fill ONLY empty slots with Jira task descriptions
   - Maximum 7 words per Jira task comment
   - Map tasks to relevant days (e.g., Databricks tasks near Databricks meetings)

## Example Output

| Clocked In | Clocked Out | Duration | Comment |
|------------|-------------|----------|---------|
| 2026-04-27 08:00 | 2026-04-27 10:00 | 2 | ITSS Sprint Showcase \| Demo |
| 2026-04-27 10:00 | 2026-04-27 12:00 | 2 | MySQL migration research |
| 2026-04-27 12:00 | 2026-04-27 13:00 | 1 | Reunión de 30 minutos |
| 2026-04-27 13:00 | 2026-04-27 16:00 | 3 | Migration framework design |

## Pitfalls

1. **Timezone handling**: OLM files store times in Central America timezone (UTC-6). Subtract 7 hours to convert to Pacific time.

2. **Sprint boundary detection**: `sprint in openSprints()` may return 0 results; query specific sprint by name like `sprint = '2026.18'`

3. **Preserving calendar events**: NEVER overwrite calendar event comments. Only fill empty (blank) slots with Jira tasks.

4. **Comment length**: Keep Jira task comments under 7 words maximum

5. **Activity relevance**: Map Jira tasks to contextually relevant days:
   - Databricks tasks → near Databricks POC meetings
   - AI/POC tasks → near sprint planning/review days
   - Migration tasks → early in week, before related meetings

## References

- Jira REST API v3: https://developer.atlassian.com/cloud/jira/platform/rest/v3/
- OLM file format: ZIP archive with XML calendar data
- Atlassian API tokens: https://id.atlassian.com/manage-profile/security/api-tokens
