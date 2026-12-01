---
name: dbt-macro-pattern-analysis
description: Analyze dbt repositories to identify repetitive SQL patterns that can be converted into shared macros. Finds high-value refactoring opportunities across models.
version: 1.0.0
author: Hermes Agent
metadata:
  hermes:
    tags: [dbt, macros, refactoring, sql-patterns, code-analysis]
    related_skills: [dbt-repository-documentation]
---

# Analyze dbt Repository for Macro Extraction Opportunities

Systematically analyze dbt SQL models to identify repetitive patterns that should be converted into shared macros. This improves maintainability, consistency, and reduces code duplication.

## When to Use

- Refactoring legacy dbt projects
- Code review preparation
- Technical debt assessment
- Onboarding cleanup
- Preparing for dbt package extraction
- Standardizing patterns across teams

## Key Pattern Categories to Identify

### 1. Date/Time Conversions
Common in legacy system migrations (AS400, WMS, etc.):
- Julian date conversions (AS400: `DATEADD(days, SUBSTRING((col + 1900000), 5, 3)...)`)
- Numeric date conversions (`TRY_TO_DATE(TO_VARCHAR(col), 'YYYYMMDD')`)
- Numeric time conversions (complex `TIME_FROM_PARTS` CASE statements)
- Timestamp format normalization (multiple format handling)

### 2. Incremental Logic Patterns
Repeated date filtering patterns:
- `{% if from_date and to_date %}...{% elif is_incremental() %}...{% endif %}`
- Environment-specific date ranges (dev vs prod)
- CDC timestamp filtering

### 3. Deduplication Patterns
Common window function patterns:
- `QUALIFY ROW_NUMBER() OVER (PARTITION BY key ORDER BY key) = 1`
- Ranking by date columns
- Composite key partitioning

### 4. Data Cleaning Patterns
- Empty string to NULL conversion
- Type casting with defaults
- String trimming standardization

## Analysis Process

### Phase 1: Repository Exploration

**1.1 Find the repository:**
```bash
find ~ -type d -name "<repo-name>" 2>/dev/null
```

**1.2 Map SQL file distribution:**
```bash
find <repo-path>/transformations/models -name "*.sql" | wc -l
find <repo-path>/transformations/models -type d
```

**1.3 Check existing macros:**
```bash
ls -la <repo-path>/transformations/macros/
```

### Phase 2: Pattern Discovery via grep

**2.1 Search for date conversion patterns:**
```bash
# AS400 Julian dates
grep -rn "1900000\|DATEADD.*days.*1900" <repo-path>/transformations/models --include="*.sql"

# Numeric date conversions
grep -rn "TRY_TO_DATE.*YYYYMMDD" <repo-path>/transformations/models --include="*.sql"

# Time conversions
grep -rn "TIME_FROM_PARTS\|TRUNCATE.*TCR\|TRUNCATE.*TLM" <repo-path>/transformations/models --include="*.sql"

# Timestamp conversions
grep -rn "CONVERT_TIMEZONE.*SV_OP_TIMESTAMP" <repo-path>/transformations/models --include="*.sql"
```

**2.2 Search for incremental patterns:**
```bash
grep -rn "is_incremental\|from_date.*to_date" <repo-path>/transformations/models --include="*.sql"
```

**2.3 Search for deduplication patterns:**
```bash
grep -rn "ROW_NUMBER.*OVER.*PARTITION" <repo-path>/transformations/models --include="*.sql"
```

**2.4 Count occurrences to prioritize:**
```bash
grep -rn "1900000" <repo-path>/transformations/models --include="*.sql" | wc -l
grep -rn "TIME_FROM_PARTS" <repo-path>/transformations/models --include="*.sql" | wc -l
```

### Phase 3: Sample File Analysis

**3.1 Read high-impact files:**
Select files with the most repeated patterns:
- Files with 20+ date conversions
- Files with complex time conversion logic
- Incremental models with repeated date filtering

**3.2 Document the exact pattern:**
```sql
-- Example: AS400 Julian Date Pattern found in MasterProductRegistrationTrackingF55864.sql
CASE 
    WHEN RTD01 = 0 THEN NULL
    ELSE DATEADD(days, 
        SUBSTRING((RTD01 + 1900000), 5, 3)::NUMBER - 1,
        (SUBSTRING((RTD01 + 1900000), 1, 4) || '-01-01')::DATE)
END AS "BuyerInitiation"
```

**3.3 Identify files using the pattern:**
List all files where this pattern appears for refactoring scope.

### Phase 4: Macro Design

**4.1 Design the macro signature:**
```sql
{% macro as400_julian_to_date(date_column, alias=none) %}
    CASE 
        WHEN {{ date_column }} = 0 THEN NULL
        ELSE DATEADD(days, 
            SUBSTRING(({{ date_column }} + 1900000), 5, 3)::NUMBER - 1,
            (SUBSTRING(({{ date_column }} + 1900000), 1, 4) || '-01-01')::DATE)
    END
    {% if alias %}AS "{{ alias }}"{% endif %}
{% endmacro %}
```

**4.2 Verify parameter flexibility:**
- Can the macro handle different column names?
- Are there variations in the pattern that need options?
- Should aliases be optional or required?

## Priority Assessment

Rank patterns by:

| Factor | Weight | Assessment |
|--------|--------|------------|
| Occurrence Count | High | >50 = High priority |
| Complexity | Medium | Complex CASE statements = Higher priority |
| Cross-model Usage | High | Used across domains = Higher priority |
| Error Risk | Medium | Manual copy-paste errors likely |

## Common Legacy System Patterns

### AS400/JD Edwards
```sql
-- Julian Date (CYYDDD format)
CASE 
    WHEN {{col}} = 0 THEN NULL
    ELSE DATEADD(days, SUBSTRING(({{col}} + 1900000), 5, 3)::NUMBER - 1,
        (SUBSTRING(({{col}} + 1900000), 1, 4) || '-01-01')::DATE)
END
```

### WMS/BlueYonder
```sql
-- Numeric Date (YYYYMMDD)
CASE WHEN {{col}} = 0 THEN NULL 
     ELSE TRY_TO_DATE(TO_VARCHAR({{col}}), 'YYYYMMDD') 
END

-- Numeric Time (HHMMSS, various lengths)
CASE
    WHEN LENGTH({{col}}) = 1 THEN TO_TIME(TIME_FROM_PARTS(0, 0, {{col}}))
    WHEN LENGTH({{col}}) = 2 THEN TO_TIME(TIME_FROM_PARTS(0, 0, {{col}}))
    WHEN LENGTH({{col}}) = 3 THEN TO_TIME(TIME_FROM_PARTS(0, SUBSTRING({{col}}, 1, 1), SUBSTRING({{col}}, 2, 2)))
    WHEN LENGTH({{col}}) = 4 THEN TO_TIME(TIME_FROM_PARTS(0, SUBSTRING({{col}}, 1, 2), SUBSTRING({{col}}, 3, 2)))
    WHEN LENGTH({{col}}) = 5 THEN TO_TIME(TIME_FROM_PARTS(TRUNCATE(({{col}} / 10000), 0), SUBSTRING({{col}}, 2, 2), SUBSTRING({{col}}, 4, 2)))
    WHEN LENGTH({{col}}) = 6 THEN TO_TIME(TIME_FROM_PARTS(TRUNCATE(({{col}} / 10000), 0), SUBSTRING({{col}}, 3, 2), SUBSTRING({{col}}, 5, 2)))
    ELSE TO_TIME(TIME_FROM_PARTS(0,0,0))
END
```

### Fivetran JSON Data
```sql
-- Timestamp extraction with timezone
TRY_TO_TIMESTAMP_TZ({{json_path}}::string)

-- Date filtering for incremental models
{% if from_date and to_date %}
    AND TO_DATE({{timestamp_field}}) BETWEEN '{{ from_date }}' AND '{{ to_date }}'
{% elif is_incremental() %}
    AND TO_DATE({{timestamp_field}}) >= DATEADD(DAY, -{{lookback_days}}, CURRENT_DATE())
{% endif %}
```

## Output Format

Create a structured report:

```markdown
# Macro Extraction Analysis - [Project Name]

## Executive Summary
- Total patterns identified: N
- High priority macros: N
- Estimated occurrences: N

## Recommended Macros

### 1. [Macro Name]
**Priority: HIGH | Occurrences: ~N | Files: N models**

**Pattern:**
```sql
[Show original pattern]
```

**Files Using:**
- file1.sql
- file2.sql

**Proposed Macro:**
```sql
{% macro macro_name(param) %}
    [Implementation]
{% endmacro %}
```

**Usage Example:**
```sql
SELECT {{ macro_name('column_name', 'Alias') }}
```
```

## Refactoring Strategy

1. **Create macros first** - Add to `macros/` directory
2. **Start with high-occurrence patterns** - Biggest impact first
3. **Test thoroughly** - Run `dbt compile` after changes
4. **Migrate in batches** - Domain by domain or layer by layer
5. **Document changes** - Update model documentation

## Verification

After creating macros, verify:
- [ ] All macro parameters have defaults where appropriate
- [ ] Macro names follow project naming conventions
- [ ] Documentation includes usage examples
- [ ] No hardcoded values that should be parameters
- [ ] Edge cases handled (NULLs, zeros, empty strings)

## Benefits Tracking

Calculate impact:
- Lines of code removed
- Consistency improvements
- Maintenance burden reduction
- Error prevention
