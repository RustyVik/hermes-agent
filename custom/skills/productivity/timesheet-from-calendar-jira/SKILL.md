---
name: timesheet-from-calendar-jira
title: Timesheet Generation from Calendar and Jira
description: Generate Excel timesheets from Outlook OLM calendar files with Jira task integration to fill gaps. Produces 40-hour weekly timesheets matching PriceSmart archive format.
trigger: When user asks to create timesheet from calendar, fill timesheet with Jira tasks, or process Calendar.olm file.
---

# Timesheet Generation from Calendar and Jira

## Overview
Generate Excel timesheets from Outlook calendar (OLM files) with Jira task integration to fill gaps. Matches the exact format of existing archive timesheets.

## Folder Structure
```
~/.hermes/PSMT/Timesheets/
├── Archive/           # Previous timesheets (reference format)
├── Calendar.olm       # Outlook calendar export
└── Timesheet-PS-VB-*.xlsx  # Generated output
```

## Processing Rules

### Calendar Events
1. **Timezone**: Subtract 7 hours (Central America → Pacific)
2. **Round up**: Events < 1 hour → 1 hour
3. **Merge**: Overlapping events within same hour → join with " / "
4. **Daily cap**: Exactly 8 hours per day
5. **Skip**: Events marked "Canceled" in subject

### Jira Integration
**IMPORTANT**: Use Jira API v3 (v2 search endpoint is deprecated)

```bash
# Get assigned issues in active sprint
curl -s -X POST "https://pricesmart.atlassian.net/rest/api/3/search/jql" \
  -H "Authorization: Basic $(echo -n "email:token" | base64 -w 0)" \
  -H "Content-Type: application/json" \
  -d '{"jql": "assignee = currentUser() AND status NOT IN (Done, Closed) ORDER BY updated DESC", "fields": ["key", "summary", "status"], "maxResults": 50}'
```

**Fill gaps**: Use Jira tasks in empty slots after calendar events
**Never overwrite** existing calendar event comments

### Output Format (CRITICAL - Must Match Archive)

**Sheet Structure:**
- Sheet name: `Sheet` (not default)
- Columns: `Clocked In`, `Clocked Out`, `Duration`, `Comment`
- Clocked In/Out: **datetime objects** (not time strings)
- Duration: numeric (can be decimal like 1.5)

**Column Widths:**
- A (Clocked In): 20.0
- B (Clocked Out): 13.0  
- C (Duration): 10.0
- D (Comment): 69.0

**Styling:**
- Header row: Bold font
- No fill color required

## Parsing OLM Calendar Files

The OLM file is a ZIP containing XML. Key fields:

```python
import zipfile
import re

with zipfile.ZipFile(olm_path, 'r') as z:
    xml_content = z.read('Accounts/email@domain.com/Calendar/Calendar.xml')

# Extract appointments with regex
appt_pattern = b'<appointment[^>]*>(.*?)</appointment>'
appt_matches = re.findall(appt_pattern, xml_content, re.DOTALL)

# Extract fields from each appointment
start_match = re.search(b'<OPFCalendarEventCopyStartTime[^>]*>([^<]+)</OPFCalendarEventCopyStartTime>', appt_data)
end_match = re.search(b'<OPFCalendarEventCopyEndTime[^>]*>([^<]+)</OPFCalendarEventCopyEndTime>', appt_data)
subject_match = re.search(b'<OPFCalendarEventCopySummary[^>]*>([^<]+)</OPFCalendarEventCopySummary>', appt_data)
```

## Complete Implementation Template

```python
import zipfile
import re
from datetime import datetime, timedelta, time
from openpyxl import Workbook
from openpyxl.styles import Font
from collections import defaultdict
import os

# Configuration
olm_path = '/root/.hermes/PSMT/Timesheets/Calendar.olm'
output_dir = '/root/.hermes/PSMT/Timesheets'

# Target week: Monday to Friday
target_week_start = datetime(2026, 5, 18, 0, 0, 0)  # Adjust date as needed

# 1. Parse OLM - use main Calendar.xml (not US holidays)
with zipfile.ZipFile(olm_path, 'r') as z:
    xml_content = z.read('Accounts/v-vbandaru@pricesmart.com/Calendar/Calendar.xml')

appt_pattern = b'<appointment[^>]*>(.*?)</appointment>'
appt_matches = re.findall(appt_pattern, xml_content, re.DOTALL)

appointments = []
for appt_data in appt_matches:
    start_match = re.search(b'<OPFCalendarEventCopyStartTime[^>]*>([^<]+)</OPFCalendarEventCopyStartTime>', appt_data)
    end_match = re.search(b'<OPFCalendarEventCopyEndTime[^>]*>([^<]+)</OPFCalendarEventCopyEndTime>', appt_data)
    subject_match = re.search(b'<OPFCalendarEventCopySummary[^>]*>([^<]+)</OPFCalendarEventCopySummary>', appt_data)
    
    if start_match:
        start_time = start_match.group(1).decode('utf-8')
        end_time = end_match.group(1).decode('utf-8') if end_match else None
        subject = subject_match.group(1).decode('utf-8') if subject_match else "(No Subject)"
        subject = subject.replace('&lt;', '<').replace('&gt;', '>').replace('&amp;', '&')
        
        dt_start = datetime.fromisoformat(start_time.replace('Z', '+00:00'))
        dt_end = datetime.fromisoformat(end_time.replace('Z', '+00:00')) if end_time else dt_start + timedelta(hours=1)
        
        appointments.append({'subject': subject, 'start': dt_start, 'end': dt_end})

# 2. Filter for target week (subtract 7h for Pacific timezone)
def to_pacific(dt):
    return dt - timedelta(hours=7)

week_appointments = []
for appt in appointments:
    pacific_start = to_pacific(appt['start'])
    pacific_end = to_pacific(appt['end'])
    
    if 'Canceled' in appt['subject']:
        continue
    
    if target_week_start <= pacific_start <= target_week_start + timedelta(days=5):
        week_appointments.append({
            'subject': appt['subject'],
            'start': pacific_start,
            'end': pacific_end
        })

# Group by day
daily_events = defaultdict(list)
for appt in week_appointments:
    day = appt['start'].date()
    duration_hours = max(1, (appt['end'] - appt['start']).total_seconds() / 3600)
    daily_events[day].append({
        'start': appt['start'],
        'end': appt['end'],
        'subject': appt['subject'],
        'duration': duration_hours
    })

# 3. Build timesheet rows - preserve exact event durations, scale fillers
timesheet_rows = []

for day_offset in range(5):  # Mon-Fri
    day_date = target_week_start.date() + timedelta(days=day_offset)
    day_start = datetime.combine(day_date, time(8, 0))  # 8am start
    
    events = sorted(daily_events.get(day_date, []), key=lambda x: x['start'])
    
    if not events:
        # No events - simple 8 hour filler
        timesheet_rows.append({
            'clocked_in': day_start,
            'clocked_out': day_start + timedelta(hours=8),
            'duration': 8.0,
            'comment': ''
        })
        continue
    
    # Calculate total event time (actual duration)
    total_event_hours = sum(evt['duration'] for evt in events)
    
    # Calculate original gaps between events
    gaps = []
    current = day_start
    for evt in events:
        if current < evt['start']:
            gap_duration = (evt['start'] - current).total_seconds() / 3600
            gaps.append(gap_duration)
        current = evt['end']
    
    total_gap_hours = sum(gaps)
    total_span = total_event_hours + total_gap_hours
    available_filler = 8 - total_event_hours
    
    if total_span <= 8:
        # Everything fits - add final filler to reach 8 hours
        final_filler = 8 - total_span
        
        timeline = []
        current = day_start
        
        for evt in events:
            # Gap before event
            if current < evt['start']:
                gap_dur = (evt['start'] - current).total_seconds() / 3600
                timeline.append({
                    'clocked_in': current,
                    'clocked_out': evt['start'],
                    'duration': round(gap_dur, 2),
                    'comment': ''
                })
                current = evt['start']
            
            # Event (exact duration)
            timeline.append({
                'clocked_in': current,
                'clocked_out': current + timedelta(hours=evt['duration']),
                'duration': round(evt['duration'], 2),
                'comment': evt['subject']
            })
            current = current + timedelta(hours=evt['duration'])
        
        # Final filler
        if final_filler > 0.1:
            timeline.append({
                'clocked_in': current,
                'clocked_out': current + timedelta(hours=final_filler),
                'duration': round(final_filler, 2),
                'comment': ''
            })
    else:
        # Span exceeds 8 hours - scale gaps proportionally to fit
        if total_gap_hours > 0 and available_filler > 0:
            scale = available_filler / total_gap_hours
        else:
            scale = 0
        
        timeline = []
        current = day_start
        
        for evt in events:
            # Scaled gap before event
            if current < evt['start']:
                original_gap = (evt['start'] - current).total_seconds() / 3600
                scaled_gap = original_gap * scale
                
                if scaled_gap > 0.05:
                    timeline.append({
                        'clocked_in': current,
                        'clocked_out': current + timedelta(hours=scaled_gap),
                        'duration': round(scaled_gap, 2),
                        'comment': ''
                    })
                    current = current + timedelta(hours=scaled_gap)
            
            # Event (exact duration from calendar)
            timeline.append({
                'clocked_in': current,
                'clocked_out': current + timedelta(hours=evt['duration']),
                'duration': round(evt['duration'], 2),
                'comment': evt['subject']
            })
            current = current + timedelta(hours=evt['duration'])
    
    timesheet_rows.extend(timeline)

# 4. Create Excel with exact format
wb = Workbook()
ws = wb.active
ws.title = "Sheet"

headers = ['Clocked In', 'Clocked Out', 'Duration', 'Comment']
ws.append(headers)
for cell in ws[1]:
    cell.font = Font(bold=True)

for row in timesheet_rows:
    ws.append([row['clocked_in'], row['clocked_out'], row['duration'], row['comment']])

ws.column_dimensions['A'].width = 20.0
ws.column_dimensions['B'].width = 13.0
ws.column_dimensions['C'].width = 10.0
ws.column_dimensions['D'].width = 69.0

output_filename = f"Timesheet-PS-VB-{target_week_start.strftime('%m%d%Y')}.xlsx"
output_path = os.path.join(output_dir, output_filename)
wb.save(output_path)
```

## Advanced: Jira Task Integration with Constraints

When filling empty timesheet slots with Jira tasks, use this constraint-based approach:

### Constraints
- **Max 2 hours per Jira task** (to ensure varied work entries)
- **Max 3 hours per time window** (split larger gaps into chunks)
- **Exactly 40 hours total** (8 hours per day × 5 days)
- **Never overwrite calendar events** (only fill empty comment slots)
- **Distribute tasks evenly** across available days

### Implementation

```python
def split_into_chunks(duration, max_chunk=3.0):
    """Split a duration into chunks of max size"""
    chunks = []
    while duration > 0:
        chunk = min(duration, max_chunk)
        chunks.append(chunk)
        duration -= chunk
    return chunks

# Jira tasks with 2h budget each
jira_tasks_pool = [
    {'key': 'ELSM-2150', 'summary': 'ADF CICD work', 'remaining': 2.0},
    {'key': 'ELSM-2107', 'summary': 'Streaming work', 'remaining': 2.0},
    {'key': 'ELSM-2065', 'summary': 'Demo', 'remaining': 2.0},
    {'key': 'ELSM-2064', 'summary': 'Dagster evaluation', 'remaining': 2.0},
    {'key': 'ELSM-2092', 'summary': 'Onboarding document', 'remaining': 2.0}
]

# Build timesheet day by day
for day_offset in range(5):
    day_date = target_week_start.date() + timedelta(days=day_offset)
    day_start = datetime.combine(day_date, datetime.min.time().replace(hour=8))
    events = sorted(daily_events.get(day_date, []), key=lambda x: x['start'])
    
    timeline = []
    current = day_start
    
    for evt in events:
        # Filler before event - split into max 3h chunks
        if current < evt['start']:
            gap_duration = (evt['start'] - current).total_seconds() / 3600
            chunks = split_into_chunks(gap_duration, 3.0)
            
            for chunk in chunks:
                if chunk < 0.25:
                    continue
                
                # Try to use Jira task (max 2h)
                available_task = None
                for task in jira_tasks_pool:
                    if task['remaining'] > 0:
                        available_task = task
                        break
                
                if available_task and chunk >= 0.5:
                    use_hours = min(available_task['remaining'], chunk, 2.0)
                    timeline.append({
                        'clocked_in': current,
                        'clocked_out': current + timedelta(hours=use_hours),
                        'duration': round(use_hours, 2),
                        'comment': f"{available_task['key']}: {available_task['summary']}"
                    })
                    available_task['remaining'] -= use_hours
                    current = current + timedelta(hours=use_hours)
                    
                    # Add remaining chunk time as empty filler
                    remaining = chunk - use_hours
                    if remaining > 0.25:
                        timeline.append({
                            'clocked_in': current,
                            'clocked_out': current + timedelta(hours=remaining),
                            'duration': round(remaining, 2),
                            'comment': ''
                        })
                        current = current + timedelta(hours=remaining)
                else:
                    timeline.append({
                        'clocked_in': current,
                        'clocked_out': current + timedelta(hours=chunk),
                        'duration': round(chunk, 2),
                        'comment': ''
                    })
                    current = current + timedelta(hours=chunk)
        
        # Add calendar event (preserve exact duration)
        timeline.append({
            'clocked_in': evt['start'],
            'clocked_out': evt['end'],
            'duration': round(evt['duration'], 2),
            'comment': evt['subject']
        })
        current = evt['end']
    
    # Final filler to reach 8 hours
    total_so_far = sum(t['duration'] for t in timeline)
    final_gap = 8 - total_so_far
    
    chunks = split_into_chunks(final_gap, 3.0)
    for chunk in chunks:
        if chunk < 0.25:
            continue
        
        available_task = None
        for task in jira_tasks_pool:
            if task['remaining'] > 0:
                available_task = task
                break
        
        if available_task and chunk >= 0.5:
            use_hours = min(available_task['remaining'], chunk, 2.0)
            timeline.append({
                'clocked_in': current,
                'clocked_out': current + timedelta(hours=use_hours),
                'duration': round(use_hours, 2),
                'comment': f"{available_task['key']}: {available_task['summary']}"
            })
            available_task['remaining'] -= use_hours
            current = current + timedelta(hours=use_hours)
            
            remaining = chunk - use_hours
            if remaining > 0.25:
                timeline.append({
                    'clocked_in': current,
                    'clocked_out': current + timedelta(hours=remaining),
                    'duration': round(remaining, 2),
                    'comment': ''
                })
                current = current + timedelta(hours=remaining)
        else:
            timeline.append({
                'clocked_in': current,
                'clocked_out': current + timedelta(hours=chunk),
                'duration': round(chunk, 2),
                'comment': ''
            })
            current = current + timedelta(hours=chunk)
    
    timesheet_rows.extend(timeline)

# Fill any remaining Jira tasks into remaining empty slots
for task in jira_tasks_pool:
    while task['remaining'] > 0.25:
        for row in timesheet_rows:
            if not row['comment'] and row['duration'] > 0.25:
                slot_duration = row['duration']
                use_hours = min(task['remaining'], slot_duration, 2.0)
                remaining_in_slot = slot_duration - use_hours
                
                row['comment'] = f"{task['key']}: {task['summary']}"
                row['clocked_out'] = row['clocked_in'] + timedelta(hours=use_hours)
                row['duration'] = round(use_hours, 2)
                
                task['remaining'] -= use_hours
                
                if remaining_in_slot > 0.25:
                    new_row = {
                        'clocked_in': row['clocked_out'],
                        'clocked_out': row['clocked_in'] + timedelta(hours=slot_duration),
                        'duration': round(remaining_in_slot, 2),
                        'comment': ''
                    }
                    idx = timesheet_rows.index(row)
                    timesheet_rows.insert(idx + 1, new_row)
                break
        else:
            break
```

### Key Algorithm Insights

1. **Chunk splitting**: Use `split_into_chunks(duration, 3.0)` to ensure no time window exceeds 3 hours
2. **Task consumption**: Jira tasks are consumed from a pool with `remaining` hours, allowing tasks to be split across days
3. **Two-pass filling**: First pass fills gaps around calendar events, second pass fills remaining empty slots
4. **Slot splitting**: When replacing an empty filler with a Jira task, split the slot and insert remaining time as new empty row

## Common Pitfalls

1. **Wrong Calendar.xml path**: Use main Calendar at `Accounts/v-vbandaru@pricesmart.com/Calendar/Calendar.xml`, NOT the US holidays calendar
2. **Wrong Jira endpoint**: `/rest/api/2/search` is deprecated, use `/rest/api/3/search/jql` with POST
3. **Wrong Excel format**: Do NOT use Day/Time/Hours/Comments - use Clocked In/Clocked Out/Duration/Comment
4. **Datetime vs strings**: Clocked In/Out must be datetime objects, not formatted strings
5. **Timezone**: Always subtract 7 hours from OLM times (Central America to Pacific)
6. **Sheet name**: Must be "Sheet" not the default "Sheet1" or custom name
7. **Gap scaling logic**: When calendar events + gaps exceed 8 hours, only scale the filler/gap time proportionally - NEVER adjust actual event durations or you'll get negative values
8. **Event duration preservation**: Always use exact event durations from calendar (evt['duration']), don't recalculate from scaled times
9. **Regex typo**: Ensure `</appointment>` not `</application>` in the regex pattern
10. **Event sorting**: Events must be sorted chronologically: `sorted(events, key=lambda x: x['start'])`
11. **Chunk size enforcement**: Without `split_into_chunks()`, large gaps (like 8h on Monday with no meetings) will violate the 3h max window constraint
12. **Task pool iteration**: Must iterate through task pool fresh for each chunk, not use index-based access, since tasks get consumed unevenly
