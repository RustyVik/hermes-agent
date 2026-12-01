---
name: dagster-dbt-refactor
description: Refactor a Dagster + dbt project to follow best practices. Transform flat structures into domain-based organization with proper constants, resources, schedules, and asset grouping. Includes merging orchestration repos into dbt repos.
license: Proprietary
---

# Dagster + dbt Project Refactoring

Refactor a Dagster orchestration project that wraps a dbt project to follow Dagster best practices.

## When to Use

- Flat structure with single `assets.py` and `definitions.py`
- No domain separation (all dbt models in one asset)
- Hardcoded paths scattered through codebase
- No asset checks for data quality
- Two separate repos (dagster + dbt) that should be merged

## Target Structure

```
dagster_repo/
├── dagster_elysium/              # Python package (underscores)
│   ├── __init__.py
│   ├── constants.py              # Centralized paths & config
│   ├── definitions.py            # Root definitions with asset checks
│   ├── project.py                # DbtProject configuration
│   │
│   ├── assets/
│   │   ├── __init__.py           # Exports all assets
│   │   ├── domain_a/
│   │   │   ├── __init__.py
│   │   │   └── dbt_assets.py     # @dbt_assets with group_name
│   │   └── domain_b/
│   │       ├── __init__.py
│   │       └── dbt_assets.py
│   │
│   ├── resources/
│   │   ├── __init__.py
│   │   └── dbt.py                # DbtCliResource config
│   │
│   ├── schedules/
│   │   ├── __init__.py
│   │   └── daily_schedules.py    # Domain-specific schedules
│   │
│   └── jobs/
│       └── __init__.py
│
├── dbt_projects/                 # For embedded manifests
├── tests/
├── pyproject.toml                # Modern Python packaging
└── docker-compose.yml            # Updated paths
```

## Step-by-Step Refactoring

### 1. Create New Directory Structure

```bash
mkdir -p dagster_elysium/assets/{domain_a,domain_b}
mkdir -p dagster_elysium/{resources,schedules,jobs}
mkdir -p tests dbt_projects/transformations
```

### 2. Create constants.py

```python
"""Centralized constants and configuration."""
from pathlib import Path
import os

# Base paths
REPO_ROOT = Path(__file__).parent.parent.resolve()

# dbt project paths - adjust based on repo structure
DEFAULT_DBT_PROJECT_DIR = REPO_ROOT.parent / "transformations"  # If merged
DBT_PROJECT_DIR = Path(os.getenv("DBT_PROJECT_DIR", DEFAULT_DBT_PROJECT_DIR)).resolve()
DBT_PROFILES_DIR = DBT_PROJECT_DIR / "dbt_profiles"

# Environment
ENV = os.getenv("DAGSTER_ENV", "dev")
DBT_TARGETS = {"dev": "playground", "staging": "staging", "prod": "prod"}
DBT_TARGET = os.getenv("DBT_TARGET", DBT_TARGETS.get(ENV, "playground"))
```

### 3. Create Domain-Specific Asset Files

```python
# assets/domain_a/dbt_assets.py
from dagster import AssetExecutionContext
from dagster_dbt import DbtCliResource, dbt_assets
from ...project import dbt_project

@dbt_assets(
    manifest=dbt_project.manifest_path,
    group_name="domain_a",           # Groups in Dagster UI
    select="fqn:transformations.domain_a.*"  # dbt selector
)
def domain_a_dbt_assets(context: AssetExecutionContext, dbt: DbtCliResource):
    yield from dbt.cli(["build"], context=context).stream()
```

### 4. Update definitions.py

```python
from dagster import Definitions
from dagster_dbt import DbtCliResource, build_dbt_asset_checks

from .assets import domain_a_dbt_assets, domain_b_dbt_assets
from .project import dbt_project
from .resources import dbt_resource
from .schedules import schedules

# Build asset checks from dbt tests
dbt_asset_checks = build_dbt_asset_checks(
    manifest=dbt_project.manifest_path,
)

defs = Definitions(
    assets=[domain_a_dbt_assets, domain_b_dbt_assets],
    asset_checks=dbt_asset_checks,  # Data quality checks in UI
    schedules=schedules,
    resources={"dbt": dbt_resource},
)
```

### 5. Create pyproject.toml

```toml
[build-system]
requires = ["setuptools>=68", "wheel"]
build-backend = "setuptools.build_meta"

[project]
name = "dagster-project"
version = "0.1.0"
dependencies = [
    "dagster",
    "dagster-webserver",
    "dagster-dbt",
    "dbt-core",
    "dbt-snowflake",
]

[tool.setuptools.packages.find]
where = ["."]
include = ["dagster_elysium*"]

[tool.dagster]
module_name = "dagster_elysium.definitions"
```

### 6. Update docker-compose.yml

```yaml
services:
  dagster:
    build: .
    ports:
      - "3000:3000"
    env_file:
      - .env
    volumes:
      - .:/opt/dagster/app/
      - ../transformations:/opt/dagster/dbt  # Adjust path
      - ./dagster_home:/opt/dagster/dagster_home
      - ~/.dbt:/opt/dagster/dbt_keys:ro
    environment:
      - DBT_PROJECT_DIR=/opt/dagster/dbt
      - DBT_PROFILES_DIR=/opt/dagster/dbt/dbt_profiles
      - DAGSTER_ENV=dev
    command: >
      bash -c "
      cd /opt/dagster/dbt &&
      dbt compile --target playground &&
      cd /opt/dagster/app &&
      dagster dev -h 0.0.0.0 -p 3000 -m dagster_elysium.definitions
      "
```

## Merging Repos

When merging a separate dagster repo into a dbt repo:

### Target Structure
```
elysium-dm-code/                  # dbt repo root
├── transformations/              # Existing dbt project
├── orchestration/                # Dagster code (moved here)
│   ├── dagster_elysium/
│   ├── docker-compose.yml
│   └── pyproject.toml
└── ...
```

### Path Updates Required

1. **constants.py**: Update REPO_ROOT to point 3 levels up instead of 2
   ```python
   # Before (separate repo)
   REPO_ROOT = Path(__file__).parent.parent.resolve()
   DEFAULT_DBT_PROJECT_DIR = REPO_ROOT.parent / "elysium-dm-code" / "transformations"
   
   # After (merged)
   REPO_ROOT = Path(__file__).parent.parent.parent.resolve()  # 3 levels
   DEFAULT_DBT_PROJECT_DIR = REPO_ROOT / "transformations"
   ```

2. **docker-compose.yml**: Update volume mounts
   ```yaml
   # Before
   - ../elysium-dm-code:/opt/dagster/app/elysium-dm-code
   
   # After
   - ../transformations:/opt/dagster/dbt
   ```

3. **environment variables**:
   ```yaml
   # Before
   - DBT_PROJECT_DIR=/opt/dagster/app/elysium-dm-code/transformations
   
   # After
   - DBT_PROJECT_DIR=/opt/dagster/dbt
   ```

## Key Improvements Achieved

| Before | After |
|--------|-------|
| Single assets.py | Domain-specific folders with group_name |
| Hardcoded paths | Centralized constants.py |
| No asset checks | build_dbt_asset_checks() for dbt tests |
| Basic Definitions | Proper resource configuration |
| requirements.txt only | Modern pyproject.toml |
| Separate repos | Unified repo with orchestration/ subfolder |

## Verification Steps

1. Install: `pip install -e .`
2. Test imports: `python -c "from dagster_elysium.definitions import defs"`
3. Run: `docker-compose up --build`
4. Check UI at localhost:3000 for domain groupings

## Common Pitfalls

- **Package naming**: Use underscores (dagster_elysium) not hyphens
- **Path depth**: When merging repos, REPO_ROOT goes up 3 levels not 2
- **Volume mounts**: docker-compose paths must match constants.py paths
- **Group names**: Must match between @dbt_assets and schedules
