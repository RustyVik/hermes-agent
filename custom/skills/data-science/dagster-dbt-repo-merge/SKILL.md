---
name: dagster-dbt-repo-merge
title: Merge Dagster into dbt Repository
description: Consolidate a Dagster orchestration repo into an existing dbt project by creating an orchestration/ subfolder with proper path configuration
triggers:
  - merge dagster dbt repo
  - combine dagster dbt single repo
  - dagster dbt monorepo
  - add dagster to dbt project
  - unify dagster dbt repositories
---

# Dagster-dbt Repository Merge

Merge a Dagster orchestration repository into an existing dbt project repository, creating a unified codebase with proper path configuration.

## When to Use

- You have separate `dagster-*` and `*-dm-code` (dbt) repos
- Want to consolidate into single repo for easier maintenance
- Following the pattern: dbt project at root, Dagster in `orchestration/` subfolder

## Target Structure

```
elysium-dm-code/                 # Unified repo root
├── transformations/             # Existing dbt project
│   ├── dbt_project.yml
│   ├── models/
│   └── dbt_profiles/
│
├── orchestration/               # Dagster code (merged here)
│   ├── dagster_elysium/
│   │   ├── constants.py         # <-- UPDATE PATHS
│   │   ├── definitions.py
│   │   └── assets/
│   ├── docker-compose.yml       # <-- UPDATE VOLUMES
│   └── pyproject.toml
```

## Step-by-Step

### 1. Create orchestration/ folder and copy files

```bash
cd elysium-dm-code
mkdir -p orchestration
cp -r /path/to/dagster-elysium/* orchestration/
rm -rf orchestration/.git  # Don't bring git history
```

### 2. Update constants.py paths

**Before (separate repo):**
```python
from pathlib import Path
import os

REPO_ROOT = Path(__file__).parent.parent.resolve()  # dagster-elysium/
DEFAULT_DBT_PROJECT_DIR = REPO_ROOT.parent / "elysium-dm-code" / "transformations"
```

**After (merged):**
```python
from pathlib import Path
import os

REPO_ROOT = Path(__file__).parent.parent.parent.resolve()  # elysium-dm-code/
DBT_PROJECTS_DIR = REPO_ROOT / "orchestration" / "dbt_projects"

# dbt project paths - now at sibling level to orchestration/
DEFAULT_DBT_PROJECT_DIR = REPO_ROOT / "transformations"
DBT_PROJECT_DIR = Path(os.getenv("DBT_PROJECT_DIR", DEFAULT_DBT_PROJECT_DIR)).resolve()
DBT_PROFILES_DIR = DBT_PROJECT_DIR / "dbt_profiles"

# Environment configuration
ENV = os.getenv("DAGSTER_ENV", "dev")
DBT_TARGETS = {"dev": "playground", "staging": "staging", "prod": "prod"}
DBT_TARGET = os.getenv("DBT_TARGET", DBT_TARGETS.get(ENV, "playground"))

# Dagster home (for local/dev mode)
DAGSTER_HOME = os.getenv("DAGSTER_HOME", str(REPO_ROOT / "orchestration" / "dagster_home"))

# Snowflake configuration (paths inside container)
SNOWFLAKE_PRIVATE_KEY_PATH = os.getenv(
    "SNOWFLAKE_PRIVATE_KEY_PATH",
    "/opt/dagster/dbt_keys/rsa_key.p8"
)
SNOWFLAKE_PRIVATE_KEY_PASSPHRASE = os.getenv("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE")
SNOWFLAKE_PAT_TOKEN = os.getenv("SNOWFLAKE_PAT_TOKEN")
```

### 3. Update docker-compose.yml volume mounts

**Before:**
```yaml
volumes:
  - .:/opt/dagster/app/
  - ../elysium-dm-code:/opt/dagster/app/elysium-dm-code
environment:
  - DBT_PROJECT_DIR=/opt/dagster/app/elysium-dm-code/transformations
```

**After:**
```yaml
version: "3.8"

services:
  dagster:
    build: .
    ports:
      - "3000:3000"
    env_file:
      - .env  # Contains SNOWFLAKE_ACCOUNT, SNOWFLAKE_PAT_TOKEN, etc.
    volumes:
      # Mount the orchestration folder (Dagster code)
      - .:/opt/dagster/app/
      # Mount the dbt project (now sibling to orchestration/)
      - ../transformations:/opt/dagster/dbt
      # Mount dagster_home for persistence
      - ./dagster_home:/opt/dagster/dagster_home
      # Mount Snowflake credentials (~/.dbt contains rsa_key.p8)
      - ~/.dbt:/opt/dagster/dbt_keys:ro
    environment:
      # Tell Dagster where to find the dbt project
      - DBT_PROJECT_DIR=/opt/dagster/dbt
      - DBT_PROFILES_DIR=/opt/dagster/dbt/dbt_profiles
      # Set Dagster environment
      - DAGSTER_ENV=dev
      - DBT_TARGET=playground
    command: >
      bash -c "
      cd /opt/dagster/dbt &&
      dbt compile --target playground &&
      cd /opt/dagster/app &&
      dagster dev -h 0.0.0.0 -p 3000 -m dagster_elysium.definitions
      "
```

### 4. Create .env file for Snowflake credentials

Create `orchestration/.env` (already gitignored):

```bash
# Snowflake Configuration
SNOWFLAKE_ACCOUNT=your_account_id
SNOWFLAKE_USER=your_username
SNOWFLAKE_ROLE=PLAYGROUND_DB_FULL_ACCESS
SNOWFLAKE_DATABASE=PLAYGROUND
SNOWFLAKE_WAREHOUSE=COMPUTE_WH
SNOWFLAKE_SCHEMA=your_schema

# PAT Token Authentication (preferred for automated systems)
SNOWFLAKE_PAT_TOKEN=your_personal_access_token

# OR - RSA Key Authentication (alternative)
SNOWFLAKE_PRIVATE_KEY_PATH=/opt/dagster/dbt_keys/rsa_key.p8
SNOWFLAKE_PRIVATE_KEY_PASSPHRASE=your_passphrase_if_any

# Dagster Environment
DAGSTER_ENV=dev
DBT_TARGET=playground
```

**Security note:** `.env` is already in `.gitignore` by default in the scaffolded project.

### 5. Clean up old repo

```bash
rm -rf /path/to/dagster-elysium  # Now merged into elysium-dm-code/orchestration/
```

## Verification

### 1. Test Snowflake connectivity

Before running Dagster, validate Snowflake credentials:

```python
import os
import snowflake.connector

# Load from .env
account = os.getenv('SNOWFLAKE_ACCOUNT')
user = os.getenv('SNOWFLAKE_USER')
pat_token = os.getenv('SNOWFLAKE_PAT_TOKEN')

conn = snowflake.connector.connect(
    account=account,
    user=user,
    password=pat_token,  # PAT token used as password
    role=os.getenv('SNOWFLAKE_ROLE'),
    database=os.getenv('SNOWFLAKE_DATABASE'),
    warehouse=os.getenv('SNOWFLAKE_WAREHOUSE')
)

print("✅ Connection successful!")
conn.close()
```

### 2. Start Dagster

```bash
cd orchestration
docker-compose up --build
```

Should start Dagster UI at http://localhost:3000

### 3. Verify in Dagster UI

- [ ] dbt models appear in asset graph
- [ ] Asset checks (dbt tests) are visible
- [ ] Can materialize assets successfully
- [ ] Schedules are loaded

## Dagster Best Practice Scaffolding

Before merging, ensure your Dagster repo follows this structure:

```
dagster_elysium/                 # Python package (underscores!)
├── __init__.py
├── constants.py                 # Centralized paths & env vars
├── definitions.py               # Root Definitions object
├── project.py                   # DbtProject configuration
├── assets/                      # Domain-organized
│   ├── memberships/
│   │   └── dbt_assets.py        # @dbt_assets with group_name
│   └── supply_chain/
│       └── dbt_assets.py
├── resources/
│   └── dbt.py                   # DbtCliResource factory
└── schedules/
    └── daily_schedules.py
```

## Critical Path Rules

| File | What to Change |
|------|----------------|
| `constants.py` | `REPO_ROOT` goes up 3 levels not 2 |
| `project.py` | Uses `constants.DBT_PROJECT_DIR` - verify import still works |
| `docker-compose.yml` | Mount `../transformations` not `../elysium-dm-code` |
| `pyproject.toml` | Verify `[tool.dagster]` module path is `dagster_elysium.definitions` |
| `definitions.py` | Verify imports from `constants` work correctly |

## Common Mistakes

1. **Keeping old relative paths** — `constants.py` must use `parent.parent.parent` now
2. **Wrong volume mount** — Docker needs `../transformations` as sibling to `orchestration/`
3. **Forgetting to delete old .git** — Copying `.git` pollutes the target repo

## See Also

- Dagster docs: https://docs.dagster.io/integrations/dbt
- dbt project structure best practices
