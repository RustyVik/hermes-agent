---
name: dbt-repository-documentation
description: Create comprehensive architecture documentation for dbt data warehouse projects. Covers project structure, model layers (RAW/Staging/Master/Marts), configurations, macros, CI/CD, and dependencies.
version: 1.0.0
author: Hermes Agent
metadata:
  hermes:
    tags: [dbt, data-warehouse, documentation, data-engineering, snowflake]
    related_skills: [github-code-review, github-pr-workflow]
---

# Document dbt Repository Architecture

Create comprehensive technical documentation for dbt-based data warehouse repositories. This skill provides a systematic approach to analyze and document complex dbt projects.

## When to Use

- New team member onboarding needs architecture overview
- Preparing for architecture review or audit
- Documenting data platform for stakeholders
- Project handover between teams
- Technical debt assessment
- Platform migration planning

## Approach Overview

The documentation follows a layered exploration strategy:
1. High-level structure (README, configs)
2. Configuration analysis (dbt_project.yml, packages, profiles)
3. Model architecture (directory structure, naming conventions)
4. Deep dive (sample models from each layer)
5. Supporting components (macros, tests, seeds, CI/CD)
6. Synthesis (comprehensive markdown document)

## Prerequisites

- Access to the dbt repository (cloned locally)
- Python environment for executing analysis scripts
- Understanding of dbt concepts (models, sources, seeds, macros)

## Step-by-Step Process

### Phase 1: Initial Exploration

**1.1 Read the README for context:**
```bash
cat README.md
```
Extract:
- Project purpose and scope
- Technology stack mentioned
- High-level architecture description
- Getting started instructions

**1.2 Gather repository statistics:**
```python
import os
import subprocess

# Count models and YAML files
sql_count = len(subprocess.run(
    ['find', 'transformations/models', '-name', '*.sql'], 
    capture_output=True, text=True
).stdout.strip().split('\n'))

yml_count = len(subprocess.run(
    ['find', 'transformations/models', '-name', '*.yml'], 
    capture_output=True, text=True
).stdout.strip().split('\n'))

print(f"SQL Models: {sql_count}")
print(f"YAML Schema Files: {yml_count}")
```

**1.3 Map directory structure:**
```bash
find transformations/models -type d | sort
```

Document the hierarchy:
- Layer organization (RAW, Staging, Master, Prod, Mart)
- Domain separation (Memberships, SupplyChain, etc.)
- Source system folders

### Phase 2: Configuration Analysis

**2.1 Analyze dbt_project.yml:**

Key sections to document:
- `name`, `version`, `profile`
- `model-paths`, `seed-paths`, `macro-paths`
- `vars` (global variables)
- `models` configuration (materializations, schema mappings)
- `seeds` configuration (column types)

Example extract:
```yaml
vars:
  elysium_db: 'ELYSIUM_DEV'
  lakehouse_db: 'PSMT_LAKEHOUSE_DEV'
  finops_credit_cost_usd: 3.48

models:
  transformations:
    Elysium:
      +database: "{{ env_var('ELYSIUM_DB') }}"
      MasterData:
        +schema: MasterData
```

**2.2 Document package dependencies:**
```yaml
packages:
  - package: dbt-labs/dbt_utils
    version: "1.3.0"
  - package: calogica/dbt_expectations
    version: "0.10.4"
```

**2.3 Profile configuration:**
- Authentication method (password vs key-pair)
- Environment outputs (dev/stage/prod)
- Connection parameters

### Phase 3: Model Architecture Analysis

**3.1 Count models by layer:**
```bash
find transformations/models/Elysium -name "*.sql" | wc -l
find transformations/models/Lakehouse -name "*.sql" | wc -l
```

**3.2 Document layer purposes:**

| Layer | Purpose | Materialization | Example |
|-------|---------|-----------------|---------|
| RAW | Direct source references | N/A | `sources.yml` |
| MASTER | CDC-tracked, deduplicated | `view` | `MASTER_f55634_*.sql` |
| PROD | Business-ready cleansed data | `view` | `PROD_membership_accounts.sql` |
| Staging | Type casting, cleaning | `ephemeral` | `StgDim*.sql` |
| Dimensions | Surrogate keys, SCD | `incremental` | `Dim*.sql` |
| Facts | Metrics, measures | `incremental` | `Fact*.sql` |
| Reports | Exposures/dashboards | `view` | `Rprt*.sql` |

**3.3 Identify naming conventions:**
- File naming pattern
- Column naming (PascalCase with quotes)
- Schema naming

### Phase 4: Source System Mapping

**4.1 Read sources.yml files:**
```bash
cat transformations/models/Lakehouse/AS400/RAW/sources.yml
```

Extract:
- Database and schema names
- Table identifiers
- Freshness rules

**4.2 Create source system table:**
| System | Database | Schema | Tables | Purpose |
|--------|----------|--------|--------|---------|
| AS400 | CDC | PEICUST | F55634, F55637 | Membership |
| Elera | POS_ELERA | ... | ... | Platform |

### Phase 5: Deep Dive - Sample Models

**5.1 Select representative models from each layer:**

**RAW/MASTER Layer:**
```sql
-- Example: MASTER_address_book_master_f0101.sql
{{ config(
    alias='MASTER_address_book_master_f0101',
    materialized='view'
) }}

SELECT 
    ABAN8 AS "Address_Number",
    TRIM("ABALKY") AS "Long_Address_Number",
    -- Date conversion logic
    CASE
        WHEN ABEFTB = 0 THEN NULL
        ELSE DATEADD(days, ...)
    END AS "Start_Effective_Date",
    -- Timezone conversion
    CONVERT_TIMEZONE('America/Los_Angeles', ...)
FROM {{ source('peiprod', 'F0101') }}
```

Document patterns:
- Date conversion from AS400 format
- Timezone handling
- Column aliasing with quotes
- Source references

**5.2 Staging Layer:**
```sql
-- Example: StgDimMembershipAccounts.sql
{{
  config(materialized='ephemeral')
}}

WITH base AS (
    SELECT 
        CONCAT(...)::INTEGER AS "AccountNumberFull",
        {{ convert_empty_string_to_null('column', 'type') }},
        ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...) AS rn
    FROM {{ ref('PROD_membership_accounts') }}
)
SELECT * FROM base WHERE rn = 1
```

Document:
- Ephemeral materialization (no physical table)
- Macro usage for data cleaning
- Window functions for deduplication

**5.3 Dimension Layer:**
```sql
-- Example: DimMembershipAccounts.sql
{{
  config(
    materialized='incremental',
    unique_key=['"AccountNumberFull"'],
    merge_exclude_columns=['DimMembershipAccountId','CreateDate'],
    pre_hook="CREATE SEQUENCE IF NOT EXISTS ..."
  )
}}

SELECT 
    sequence.NEXTVAL::INTEGER AS "DimMembershipAccountId",
    CURRENT_TIMESTAMP() AS "CreateDate",
    stg."CDC_Timestamp" AS "CDCUpdateDate"
FROM {{ ref('StgDimMembershipAccounts') }} stg
{% if is_incremental() %}
  WHERE stg."CDC_Timestamp" > (SELECT MAX("CDCUpdateDate") FROM {{ this }})
{% endif %}
```

Document:
- Incremental logic with CDC
- Sequence-based surrogate keys
- Merge exclude for audit columns
- Schema change handling

### Phase 6: Supporting Components

**6.1 Document macros:**
```bash
ls -la transformations/macros/
```

For each macro:
- Purpose and use case
- Parameters
- Implementation details

Common macro types:
- `generate_schema_name.sql` - Schema routing
- `zero_copy_clone_to_manual_files.sql` - Data movement
- `CreateStream.sql` - CDC stream creation
- `convert_empty_string_to_null.sql` - Data cleaning

**6.2 Document seeds:**
```bash
ls -la transformations/seeds/
```

| Seed File | Records | Purpose |
|-----------|---------|---------|
| RAW_club_and_country_names.csv | 50 | Club metadata |
| RAW_calendar_helper.csv | 40,000 | Date dimension |

**6.3 Document tests:**
```bash
ls -la transformations/tests/
```

Custom SQL tests for business rules.

**6.4 Analyze CI/CD:**
```bash
cat .github/workflows/dbt_core_ci.yml
```

Document:
- Trigger conditions
- Environment strategy
- State management (Azure Blob)
- Deployment stages
- Test execution

### Phase 7: Create Documentation

**Structure the document:**

```markdown
# [Project Name] - Architecture Documentation

## Executive Summary
- Project purpose and scope
- Key statistics (models, sources, etc.)
- Technology stack overview

## Repository Structure
```
elysium-dm-code/
├── transformations/
│   ├── models/
│   │   ├── Elysium/          # Business layer (73 models)
│   │   └── Lakehouse/        # Raw layer (279 models)
│   ├── macros/               # Reusable SQL
│   ├── seeds/                # Reference data
│   └── tests/                # Custom tests
└── ...
```

## Technology Stack
| Component | Technology | Purpose |
|-----------|-----------|---------|
| dbt Core | Latest | SQL transformations |
| Snowflake | Cloud | Data warehouse |
| Python | 3.10 | Scripting |

## Data Architecture
[Include diagram showing data flow]

### Lakehouse Layer (Raw Data)
[Describe each schema and source system]

### Elysium Layer (Business Logic)
[Describe dimensional model]

## dbt Configuration
[Document project settings, variables, profiles]

## Model Patterns
[Show examples from each layer]

## CI/CD Pipeline
[Document GitHub Actions workflow]

## References
[Source system mappings]

## Best Practices
[Naming conventions, materialization strategy]
```

## Verification Checklist

Before finalizing documentation:
- [ ] All model layers documented with examples
- [ ] Source systems mapped to schemas
- [ ] dbt packages listed with versions
- [ ] Macros explained with use cases
- [ ] CI/CD pipeline stages documented
- [ ] Data lineage shown (diagram or text)
- [ ] Naming conventions documented
- [ ] Materialization strategy explained
- [ ] At least one example from each model type

## Common Patterns to Highlight

### AS400 Date Conversion
```sql
CASE
    WHEN date_field = 0 THEN NULL
    ELSE DATEADD(days, 
        SUBSTRING((date_field + 1900000), 5, 3)::NUMBER - 1,
        (SUBSTRING((date_field + 1900000), 1, 4) || '-01-01')::DATE)
END
```

### Surrogate Key Generation
```sql
pre_hook="CREATE SEQUENCE IF NOT EXISTS ..."
...
sequence.NEXTVAL::INTEGER AS "SurrogateKey"
```

### Incremental Filter
```sql
{% if is_incremental() %}
  WHERE "CDC_Timestamp" > (SELECT MAX("CDCUpdateDate") FROM {{ this }})
{% endif %}
```

### Empty String Handling
```sql
{{ convert_empty_string_to_null('column_name', 'VARCHAR(60)') }}
```

## Example Output

The final document should be saved as:
`docs/[project-name]-architecture.md`

Include:
- Executive summary for leadership
- Technical details for engineers  
- Code examples for implementation reference
- Diagrams for visual understanding
- Tables for structured information

## Troubleshooting

**Large repositories (>500 models):**
- Focus on architectural patterns rather than every model
- Use representative examples
- Document conventions that apply broadly

**Missing documentation in repo:**
- Infer patterns from the code
- Interview team members for context
- Document assumptions clearly

**Complex lineage:**
- Use `dbt ls` and `dbt docs` commands
- Generate lineage graph via `dbt docs generate`
- Reference the generated docs

## References

- [dbt Documentation](https://docs.getdbt.com/)
- [dbt Best Practices](https://docs.getdbt.com/guides/best-practices)
- [Data Warehouse Toolkit](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/books/)
