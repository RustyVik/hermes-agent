---
name: calendar-to-timesheet-generator
title: Calendar to Timesheet Generator
description: Generate Excel timesheets from ICS calendar files by extracting events, rounding durations, and matching existing template formats.
tags: [timesheet, calendar, ics, excel, productivity]
---

# Calendar to Timesheet Generator

Generate Excel timesheets from calendar (ICS) files by extracting events for a specific date range, rounding durations, and matching existing timesheet formats.

## Trigger
Use when the user wants to create a timesheet from calendar events, or when they have .ics calendar files and existing timesheet templates to follow.

## Prerequisites
- 1+ existing Excel timesheet files (templates for format reference)
- 1 calendar file with events (ICS, OLM, or PDF format)
- Target date range for the timesheet week

**Supported Calendar Formats:**
- `.ics` - Standard iCalendar format
- `.olm` - Outlook for Mac archive (ZIP with XML)
- `.pdf` - Visual calendar exports (times estimated from layout)

## Steps

### 1. Locate Files
Search for files in common locations:
```python
# Common patterns to search
find ~ -name "*.ics" -o -name "*timesheet*.xlsx"
find /mnt -name "*.ics" -o -name "*timesheet*.xlsx"
```

### 2. Parse Template Timesheets
Read Excel files to determine format:
```python
import pandas as pd
df = pd.read_excel('timesheet.xlsx', header=None)
```

**Check for these format variations:**
- With/without "Job" column (e.g., "Pricesmart")
- Date format (datetime vs string like "4/13/26 8:00 AM")
- Column order: [Job], Clocked In, Clocked Out, Duration, Comment

### 3. Parse Calendar (ICS, OLM, or PDF)

**Option A: ICS Files**
```python
from icalendar import Calendar
from dateutil import rrule
import pytz

with open('calendar.ics', 'rb') as f:
    cal = Calendar.from_ical(f.read())
```

**Option B: OLM Files (Outlook for Mac Archive)**
OLM files are ZIP archives containing XML calendar data with a specific schema.

```python
import zipfile
import xml.etree.ElementTree as ET

def parse_olm_datetime(dt_str):
    """Parse OLM datetime format: 2026-04-27T16:00:00"""
    if not dt_str:
        return None
    try:
        dt_str = dt_str.split('.')[0]
        return datetime.strptime(dt_str, '%Y-%m-%dT%H:%M:%S')
    except:
        return None

with zipfile.ZipFile('calendar.olm', 'r') as z:
    # Main calendar is at this path
    calendar_xml = z.read('Accounts/{email}/Calendar/Calendar.xml')
    root = ET.fromstring(calendar_xml)
    
    for appointment in root.findall('appointment'):
        # OLM uses OPFCalendarEventCopy* fields
        subject = appointment.find('OPFCalendarEventCopySummary')
        start = appointment.find('OPFCalendarEventCopyStartTime')
        end = appointment.find('OPFCalendarEventCopyEndTime')
        is_recurring = appointment.find('OPFCalendarEventIsRecurring')
        
        # Skip cancelled events (marked with "Canceled:" prefix)
        # Note: User may want to skip cancelled event only for specific date
        if subject and subject.text.startswith('Canceled:'):
            # Optionally check date: if original_date == target_date:
            continue
```

**Key OLM XML Fields:**
- `OPFCalendarEventCopySummary` - Event title
- `OPFCalendarEventCopyStartTime` - Start datetime (ISO format)
- `OPFCalendarEventCopyEndTime` - End datetime (ISO format)
- `OPFCalendarEventCopyLocation` - Location
- `OPFCalendarEventIsRecurring` - "1" if recurring
- `OPFCalendarEventCopyRecurrence` - Recurrence rules

**OLM Timezone Handling:**
OLM events often stored in Central America timezone `(UTC-06:00) Central America`. Convert to user's local timezone (typically Pacific):
```python
central_america = pytz.timezone('America/Guatemala')
pacific = pytz.timezone('America/Los_Angeles')

# Parse as Central America, convert to Pacific
start_ca = central_america.localize(parse_olm_datetime(start.text))
start_pt = start_ca.astimezone(pacific)
```

**Manual Time Offset Adjustment:**
When user requests a specific hour offset (e.g., "move all times 7 hours earlier"):
```python
# Subtract hours from both start and end
start_time = original_start - timedelta(hours=7)
end_time = original_end - timedelta(hours=7)
```

**Important:** OLM files from Outlook for Mac often need manual adjustment. Common patterns:
- OLM shows 3pm but actual event was 8am → subtract 7 hours
- Always verify with user if extracted times look correct
- Ask before applying offsets - the user knows their actual schedule

**Option C: PDF Calendar Exports (Visual Layout)**
For PDF calendars with visual grid layout (like Outlook/Apple calendar exports):
```python
import pdfplumber

with pdfplumber.open('calendar.pdf') as pdf:
    page = pdf.pages[0]
    words = page.extract_words()
    
    # Identify day column positions from headers
    day_columns = {
        '27 Monday': (100, 170),    # (min_x, max_x)
        '28 Tuesday': (185, 255),
        '29 Wednesday': (270, 340),
        '30 Thursday': (360, 430),
        '1 Friday': (450, 550),
    }
    
    # Map y-positions to times based on time labels
    # Each hour typically ~40-50 units apart
    def estimate_time_from_y(y_pos, reference_points):
        # Interpolate based on known time markers
        pass
```

**PDF Parsing Strategy:**
1. **Find day columns**: Look for day headers (e.g., "27 Monday") to establish x-position ranges
2. **Map time rows**: Find time labels (9 AM, 10 AM, etc.) to establish y-position to hour mapping
3. **Extract events**: Group words by day column, then by approximate y-position
4. **Reconstruct**: Concatenate words in reading order (left-to-right, top-to-bottom) within each event block

**Timezone Handling (CRITICAL):**
- Normalize all datetimes to UTC first
- Then convert to user's local timezone (usually Pacific for US users)
- Handle both aware and naive datetimes:
```python
def normalize_datetime(dt):
    if hasattr(dt, 'tzinfo'):
        if dt.tzinfo is None:
            return pytz.UTC.localize(dt)
        return dt.astimezone(pytz.UTC)
    return dt
```

### 4. Expand Recurring Events
Handle RRULE properly:
```python
rrule_prop = component.get('rrule')
if rrule_prop:
    freq = rrule_prop.get('FREQ', ['DAILY'])[0]
    byday = rrule_prop.get('BYDAY', [])
    until = rrule_prop.get('UNTIL', [None])[0]
    
    rule_str = f"FREQ={freq}"
    if byday:
        rule_str += f";BYDAY={','.join(byday)}"
    if until:
        rule_str += f";UNTIL={until.strftime('%Y%m%dT%H%M%S')}"
    
    rule = rrule.rrulestr(rule_str, dtstart=event_start.replace(tzinfo=None))
    occurences = list(rule.between(start_date, end_date, inc=True))
```

### 5. Filter Target Date Range
Extract events within the target week.

### 6. Process Events
For each event:
- Round duration UP to next full hour: `math.ceil(duration_hours)`
- Calculate Clocked Out: `Clocked In + rounded_duration`
- Use event SUMMARY as Comment

### 7. Handle Overlapping Events
**DETECT:** Check if multiple events have same/similar start times
**ACTION:** Ask user how to handle - combine, skip one, or adjust times

**Special Case: Fill to Full Workday (40-hour week)**
When user wants exactly 40 hours (8 hours/day):
1. Determine day start based on first calendar event:
   - If first event at 8am → day runs 8am-4pm
   - If first event at 9am → day runs 9am-5pm
2. Fill gaps between events with blank Comment rows
3. Fill from day start to first event, and last event to day end
4. Result: Exactly 8 hours per day, 40 hours total

```python
# Determine day boundaries
if first_event_start.hour == 8:
    day_start = datetime.combine(date, time(8, 0))
    day_end = datetime.combine(date, time(16, 0))  # 4pm
else:
    day_start = datetime.combine(date, time(9, 0))
    day_end = datetime.combine(date, time(17, 0))  # 5pm

# Build timeline with gap filling
current_time = day_start
for event in sorted_events:
    # Fill gap before event
    if current_time < event_start:
        gap_hours = math.ceil((event_start - current_time).total_seconds() / 3600)
        add_row(current_time, current_time + timedelta(hours=gap_hours), gap_hours, '')
    
    # Add event row
    add_row(event_start, event_end, event_duration, event_comment)
    current_time = event_end

# Fill to end of day
if current_time < day_end:
    gap_hours = math.ceil((day_end - current_time).total_seconds() / 3600)
    add_row(current_time, day_end, gap_hours, '')
```

### 8. Generate Excel Output
Match the format of the template files exactly:
- Same column structure
- Same date/time format
- Consistent capitalization style in comments

## Pitfalls & Solutions

| Issue | Solution |
|-------|----------|
| `AttributeError: 'datetime' object has no attribute 'to_ical'` | Use `until.strftime('%Y%m%dT%H%M%S')` instead |
| Naive vs Aware datetime comparison | Always normalize to UTC first, then convert to local |
| Recurring events not expanding | Ensure RRULE string is properly formatted with BYDAY |
| Overlapping meetings | Flag for user clarification - don't assume |
| Different timesheet templates | Ask user which format to follow |
| PDF text extraction is fragmented | Use `extract_words()` and group by position, not `extract_text()` |
| PDF times are visual estimates | Present extracted events to user for verification before generating |
| PDF has multiple days in columns | Crop by x-position ranges or filter words by x-coordinate |
| PDF event text wraps across lines | Group by approximate y-position with tolerance (~20-30 units) |
| OLM file won't open as text | OLM is a ZIP archive - use `zipfile.ZipFile()` |
| OLM XML has no events found | Use correct field names: `OPFCalendarEventCopySummary` not `subject` |
| OLM times are wrong timezone | Check for Central America timezone, convert to Pacific |
| OLM includes cancelled meetings | Skip events where summary starts with "Canceled:" |
| OLM times appear wrong (off by 7 hours) | OLM often uses Central America timezone, ask user for correct offset |
| User wants exactly 40 hours | Fill gaps between events and at start/end with blank rows, 8am→4pm or 9am→5pm |
| Overlapping events on same day | Keep as separate rows, don't merge - fill gaps around them |
| Events need time offset (e.g., "7 hours earlier") | Subtract timedelta from all start/end times |

## Verification Checklist
Before generating final file:
- [ ] Confirm target timezone with user
- [ ] Ask about overlapping events
- [ ] Confirm which template format to use (with/without Job column)
- [ ] Verify total hours look reasonable (flag if < 20 hours/week)
- [ ] Confirm date range is correct
- [ ] **For PDF sources**: Present extracted events with estimated times to user for verification (times are inferred from visual position)
- [ ] **For OLM sources**: Check if times are in Central America timezone and convert appropriately
- [ ] **For OLM sources**: Filter out cancelled events (check for "Canceled:" prefix)

## Example Output Format
```
Clocked In              Clocked Out             Duration  Comment
2026-04-27 09:00        2026-04-27 10:00        1         Daily scrum and post discussion
```

## Dependencies
```bash
pip install pandas openpyxl icalendar python-dateutil pytz pdfplumber
```