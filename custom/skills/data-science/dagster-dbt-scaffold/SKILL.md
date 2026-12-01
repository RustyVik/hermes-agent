---
name: dagster-dbt-scaffold
title: Scaffold Dagster Project for dbt Integration
description: Create a well-structured Dagster project following best practices for dbt integration with domain-based asset organization
triggers:
  - scaffold dagster dbt project
  - create dagster dbt structure
  - dagster dbt best practices
  - dagster dbt setup
  - organize dagster dbt assets
---

# Dagster-dbt Project Scaffolding

Create a Dagster project following official best practices for dbt integration, with domain-based asset organization, centralized configuration, and proper separation of concerns.

## Target Structure

```
dagster-elysium/                 # Repo root
├── dagster_elysium/             # Python package (underscores!)
│   ├── __init__.py
│   ├── constants.py             # Centralized paths & env vars
│   ├── definitions.py           # Root Definitions + asset checks
│   ├── project.py               # DbtProject configuration
│   │
│   ├── assets/                  # Domain-organized assets
│   │   ├── __init__.py          # Exports all assets
│   │   ├── memberships/         # Domain folder
│   │   │   ├── __init__.py
│   │   │   └── dbt_assets.py    # @dbt_assets with group_name
│   │   └── supply_chain/        # Domain folder
│   │       ├── __init__.py
│   │       └── dbt_assets.py
│   │
│   ├── resources/               # Resource configs
│   │   ├── __init__.py
│   │   └── dbt.py               # DbtCliResource factory
│   │
│   ├── schedules/               # Schedule definitions
│   │   ├── __init__.py
│   │   └── daily_schedules.py
│   │
│   └── jobs/                    # Job definitions (optional)
│       └── __init__.py
│
├── dbt_projects/                # Embedded dbt manifests
│   └── transformations/
├── tests/                       # Test package
│   └── __init__.py
├── pyproject.toml               # Modern Python packaging
├── docker-compose.yml
└── Dockerfile
```

## Key Files

### constants.py
Centralize all paths and environment configuration:

```python
from pathlib import Path
import os

REPO_ROOT = Path(__file__).parent.parent.resolve()
DBT_PROJECTS_DIR = REPO_ROOT / "dbt_projects"

# dbt paths
DEFAULT_DBT_PROJECT_DIR = REPO_ROOT.parent / "elysium-dm-code" / "transformations"
DBT_PROJECT_DIR = Path(os.getenv("DBT_PROJECT_DIR", DEFAULT_DBT_PROJECT_DIR)).resolve()
DBT_PROFILES_DIR = DBT_PROJECT_DIR / "dbt_profiles"

# Environment
ENV = os.getenv("DAGSTER_ENV", "dev")
DBT_TARGETS = {"dev": "playground", "staging": "staging", "prod": "prod"}
DBT_TARGET = os.getenv("DBT_TARGET", DBT_TARGETS.get(ENV, "playground"))
```

### assets/memberships/dbt_assets.py
Domain-specific dbt assets with grouping:

```python
from dagster import AssetExecutionContext
from dagster_dbt import DbtCliResource, dbt_assets
from ...project import transformations_project

@dbt_assets(
    manifest=transformations_project.manifest_path,
    group_name="memberships",           # Groups assets in Dagster UI
    select="fqn:transformations.Elysium.Memberships.*",
)
def memberships_dbt_assets(context: AssetExecutionContext, dbt: DbtCliResource):
    yield from dbt.cli(["build"], context=context).stream()
```

### definitions.py
Root definitions with asset checks:

```python
from dagster import Definitions
from dagster_dbt import DbtCliResource, build_dbt_asset_checks

from .assets import memberships_dbt_assets, supply_chain_dbt_assets
from .project import transformations_project
from .resources import dbt_resource
from .schedules import schedules

all_assets = [memberships_dbt_assets, supply_chain_dbt_assets]

# Convert dbt tests to Dagster asset checks
dbt_asset_checks = build_dbt_asset_checks(
    manifest=transformations_project.manifest_path,
)

defs = Definitions(
    assets=all_assets,
    asset_checks=dbt_asset_checks,      # Shows dbt tests in UI
    schedules=schedules,
    resources={"dbt": dbt_resource},
)
```

### resources/dbt.py
Resource factory with environment-specific configs:

```python
from dagster_dbt import DbtCliResource
from ..constants import DBT_TARGET
from ..project import transformations_project

def get_dbt_resource(target: str = None, threads: int = None) -> DbtCliResource:
    target = target or DBT_TARGET
    if threads is None:
        threads = {"playground": 4, "dev": 4, "staging": 8, "prod": 16}.get(target, 4)
    
    return DbtCliResource(
        project_dir=transformations_project,
        target=target,
        threads=threads,
    )

dbt_resource = get_dbt_resource()
```

### pyproject.toml
Modern Python packaging:

```toml
[project]
name = "dagster-elysium"
version = "0.1.0"
requires-python = ">=3.10"
dependencies = [
    "dagster",
    "dagster-webserver",
    "dagster-dbt",
    "dbt-core",
    "dbt-snowflake",
]

[project.optional-dependencies]
dev = ["pytest", "black", "ruff", "mypy"]

[tool.dagster]
module_name = "dagster_elysium.definitions"

[tool.setuptools.packages.find]
include = ["dagster_elysium*"]
```

## Step-by-Step Setup

1. **Create directory structure**
   ```bash
   mkdir -p dagster_elysium/assets/{memberships,supply_chain}
   mkdir -p dagster_elysium/{resources,schedules,jobs}
   mkdir -p dbt_projects/transformations tests
   ```

2. **Rename package** (if needed)
   - `dagster-elysium/` → `dagster_elysium/` (hyphen to underscore)

3. **Create all __init__.py files**
   - Export assets/resources/schedules from each package

4. **Move existing code to domain folders**
   - Split monolithic `assets.py` into `assets/memberships/dbt_assets.py`, etc.
   - Update imports to use relative paths (`from ...project import ...`)

5. **Update docker-compose.yml**
   - Change module path from `dagster-elysium.definitions` to `dagster_elysium.definitions`

## Benefits

| Pattern | Benefit |
|---------|---------|
| Domain folders | Logical grouping in Dagster UI |
| `group_name` | Assets organized by domain |
| `constants.py` | Single source of truth for paths |
| `resources/` | Centralized resource configuration |
| `build_dbt_asset_checks()` | dbt tests visible in Dagster UI |
| `pyproject.toml` | Modern packaging, tool configs |

## Common Patterns

### Adding a new domain

1. Create `assets/new_domain/__init__.py` and `dbt_assets.py`
2. Add `@dbt_assets(group_name="new_domain")`
3. Export from `assets/__init__.py`
4. Import in `definitions.py`

### Adding Python assets alongside dbt

```python
# assets/memberships/python_assets.py
from dagster import asset

@asset(group_name="memberships", deps=["stg_memberships"])
def membership_summary():
    """Python asset depending on dbt model."""
    df = pd.read_sql("SELECT * FROM stg_memberships", conn)
    return process(df)
```

## See Also

- dagster-dbt-repo-merge: For merging into existing dbt repo
- Dagster docs: https://docs.dagster.io/integrations/dbt/reference
