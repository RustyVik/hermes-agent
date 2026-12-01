---
title: Generate Timesheets from Calendar Files
description: Convert calendar exports (OLM, ICS, PDF) to Excel timesheets following specific formatting rules - 40 hour weeks, filled gaps, blank comments for filler rows.
name: calendar-to-timesheet
triggers:
  - generate timesheet from calendar
  - calendar to timesheet
  - convert calendar to excel timesheet
  - create timesheet from ics
  - create timesheet from olm
---

# Calendar to Timesheet Conversion

Generate properly formatted Excel timesheets from calendar exports (OLM, ICS, PDF). Handles timezone conversions, event rounding, gap filling, and overlapping events.

## Process

### 1. Extract Calendar Events

**From OLM files (Outlook for Mac exports):**
```python
import zipfile
import xml.etree.ElementTree as ET

with zipfile.ZipFile(olm_path, 'r') as z:
    calendar_xml = z.read('Accounts/EMAIL/Calendar/Calendar.xml')
    root = ET.fromstring(calendar_xml)
    
    for appointment in root.findall('appointment'):
        # Try multiple field names for subject (OLM format varies)
        subject = None
        for field_name in ['OPFCalendarEventCopySubject', 'OPFCalendarEventCopySummary', 'Subject']:
            elem = appointment.find(field_name)
            if elem is not None and elem.text:
                subject = elem.text
                break
        
        # Skip cancelled events: check if subject starts with "Canceled:"
        if subject and subject.startswith('Canceled:'):
            continue
            
        start = appointment.find('OPFCalendarEventCopyStartTime').text
        end = appointment.find('OPFCalendarEventCopyEndTime').text
```

**Timezone adjustment for OLM:**
- OLM files often store times in Central America timezone (UTC-6)
- Subtract 7 hours to convert to Pacific Time: `event_time - timedelta(hours=7)`

### 2. Build Timesheet Structure

**Rules for filling gaps:**
- Target: Exactly 40 hours per week (8 hours/day × 5 days)
- Day start time determines end time:
  - First event at 8:00 AM → workday ends at 4:00 PM
  - First event at 9:00 AM → workday ends at 5:00 PM
- Round up all event durations to next full hour
- Fill gaps between events with blank rows (empty Comment field)
- Fill remaining time to reach 8 hours with blank rows

**Handle overlapping events:**
- Merge overlapping events into single row
- Combine subjects with " / " separator: "Event A / Event B"
- Use the earliest start time and latest end time of overlapping events
- This prevents duplicate time entries while preserving all meeting information

### 3. Output Format

Excel file with columns:
- `Clocked In`: datetime (no timezone)
- `Clocked Out`: datetime (no timezone)  
- `Duration`: integer hours
- `Comment`: event summary or blank for filler rows

## Code Pattern

```python
def ceil_to_hour(dt):
    """Round up datetime to next full hour"""
    if dt.minute > 0 or dt.second > 0:
        return dt.replace(minute=0, second=0) + timedelta(hours=1)
    return dt.replace(minute=0, second=0)

# Round and clamp events to workday
timeline = []
for event in events:
    start = ceil_to_hour(max(event['start'], day_start))
    end = ceil_to_hour(min(event['end'], day_end))
    if end <= start:
        end = start + timedelta(hours=1)
    timeline.append({'start': start, 'end': end, 'subject': event['subject']})

# Sort and merge overlapping events
timeline.sort(key=lambda x: x['start'])
merged = []
for item in timeline:
    if not merged:
        merged.append(item)
    else:
        last = merged[-1]
        if item['start'] < last['end']:  # Overlapping
            if item['end'] > last['end']:
                last['end'] = item['end']
            # Combine subjects
            if item['subject'] != last['subject']:
                last['subject'] += ' / ' + item['subject']
        else:
            merged.append(item)

# Build rows with gaps filled
current_time = day_start
for item in merged:
    if current_time < item['start']:
        gap_hours = int((item['start'] - current_time).total_seconds() / 3600)
        add_row(current_time, item['start'], gap_hours, '')  # Blank comment
    
    event_hours = int((item['end'] - item['start']).total_seconds() / 3600)
    add_row(item['start'], item['end'], event_hours, item['subject'])
    current_time = item['end']

# Fill to end of day
if current_time < day_end:
    remaining = int((day_end - current_time).total_seconds() / 3600)
    add_row(current_time, day_end, remaining, '')  # Blank comment
```

## Common Pitfalls

1. **Cancelled events**: Check for "Canceled:" prefix in summary and skip only for that specific day
2. **OLM timezone**: OLM files use Central America time (UTC-6), need -7 hours for Pacific
3. **OLM field names**: Subject field can be `OPFCalendarEventCopySubject`, `OPFCalendarEventCopySummary`, or `Subject` - try multiple field names
4. **Overlapping events**: Merge them with combined subjects using " / " separator - this preserves all meeting info without duplicate time entries
5. **Rounding**: Always round UP event durations and gap durations to next full hour
6. **Excel compatibility**: Remove timezone info before writing to Excel (Excel doesn't support timezone-aware datetimes)
7. **Calendar vs Jira tasks**: Use actual calendar event names in the Comment column. Only substitute with Jira tasks if explicitly requested by the user.

## Example Output

| Clocked In | Clocked Out | Duration | Comment |
|------------|-------------|----------|---------|
| 2026-05-04 08:00 | 2026-05-04 15:00 | 7 | (blank) |
| 2026-05-04 15:00 | 2026-05-04 16:00 | 1 | Databricks/PriceSmart - POC Kickoff |
| 2026-05-05 10:00 | 2026-05-05 12:00 | 2 | Informatica Use cases / Architecture Review Board |
| 2026-05-05 12:00 | 2026-05-05 13:00 | 1 | Elysium Backlog Refinement |

**Notes:**
- Filler rows (gaps) have blank Comment fields
- Overlapping events are merged with " / " separator
- Calendar event names are used as-is from the source

## Related

- `jira-ticket-queries`: For fetching Jira tasks to reference in timesheet comments
- `productivity/calendar-to-timesheet`: This skill
