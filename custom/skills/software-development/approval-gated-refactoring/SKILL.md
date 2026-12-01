---
name: approval-gated-refactoring
description: Use when refactoring or restructuring existing code repositories. Shows detailed change list for user approval before executing, then tracks progress with systematic task management.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [refactoring, restructuring, approval, task-tracking, repository]
    related_skills: [writing-plans, subagent-driven-development, systematic-debugging]
---

# Approval-Gated Refactoring

## Overview

Refactor or restructure existing code repositories with user approval and systematic task tracking. **Never start large-scale refactoring without showing the user exactly what will change.**

**Core principle:** Present detailed changes, get explicit approval, execute with tracked tasks, verify completion.

## When to Use

Use this skill when:
- Restructuring project directories
- Renaming packages or modules
- Splitting monolithic files into organized folders
- Moving from one pattern/architecture to another
- Any change that affects >5 files or >3 directories

**Always use this skill instead of ad-hoc refactoring when:**
- User specifically asks to see changes first ("Show me what you'll do")
- Multiple interdependent changes are needed
- Files will be deleted, renamed, or moved
- The refactoring affects import paths or configuration

## The Process

### Phase 1: Analysis & Planning

#### Step 1: Understand Current State

Read all relevant files before proposing changes:

```python
# List current structure
terminal("find . -type f -name '*.py' | head -30")

# Read key files
read_file("current_structure.py")
read_file("config.yml")
```

#### Step 2: Design Target State

Based on best practices (Dagster, dbt, Python, etc.), design the new structure:

- Directory layout
- File organization
- Import changes
- Configuration updates

#### Step 3: Create Detailed Change List

**Present a comprehensive table to the user:**

```markdown
## Proposed Changes

### 1. Directory Structure
```
old-name/                    # RENAME → new_name/
├── old_module.py            # DELETE (split into domain folders)
├── config.py                # UPDATE (use constants)
└── main.py                  # UPDATE imports

new_name/
├── constants.py             # NEW - Centralized config
├── definitions.py           # UPDATE imports
├── assets/                  # NEW FOLDER
│   ├── __init__.py          # NEW
│   └── domain_a/            # NEW - Split from old_module.py
│       ├── __init__.py
│       └── assets.py
├── resources/               # NEW FOLDER
│   └── __init__.py
└── ...
```

### 2. Files to Create (12 files)
| File | Purpose |
|------|---------|
| `constants.py` | Centralized config, env vars |
| `resources/dbt.py` | DbtCliResource factory |
| ... | ... |

### 3. Files to Update (4 files)
| File | Changes |
|------|---------|
| `definitions.py` | New imports, add asset checks |
| `docker-compose.yml` | Update module path |
| ... | ... |

### 4. Files to Delete (2 files)
| File | Reason |
|------|----------|
| `old_module.py` | Split into domain folders |
| `schedules.py` | Moved to schedules/ folder |
```

### Phase 2: Approval Gate

**Get explicit user approval before proceeding.**

**Do not start execution until user responds with:**
- "Yes" / "Approve" / "Proceed"
- Or specific modifications to the plan

**If user says "No" or requests changes:**
- Update the change list
- Present again
- Only proceed on explicit approval

### Phase 3: Execution with Task Tracking

#### Step 1: Create Todo List

Convert the approved changes into tracked tasks:

```python
todo([
    {"id": "1", "content": "Create new directory structure", "status": "pending"},
    {"id": "2", "content": "Create constants.py", "status": "pending"},
    {"id": "3", "content": "Create resources/dbt.py", "status": "pending"},
    {"id": "4", "content": "Create domain-specific asset files", "status": "pending"},
    {"id": "5", "content": "Update definitions.py", "status": "pending"},
    {"id": "6", "content": "Update docker-compose.yml", "status": "pending"},
    {"id": "7", "content": "Delete old files", "status": "pending"},
])
```

#### Step 2: Execute Tasks Systematically

Work through tasks in order, updating status:

```python
# Mark in progress
todo([{"id": "1", "content": "Create new directory structure", "status": "in_progress"}], merge=True)

# Execute
create_directories(...)

# Mark complete
todo([{"id": "1", "content": "Create new directory structure", "status": "completed"}], merge=True)
```

**Guidelines for task execution:**
- **Create before delete** — Always create new files before deleting old ones
- **Copy then modify** — Copy working files, modify copies, then delete originals
- **Verify at each step** — `ls -la` to confirm structure is correct
- **Update references** — After moving files, update all import paths

#### Step 3: Verify Final State

After all tasks complete:

```python
# List final structure
terminal("find . -type f -name '*.py' | sort")

# Verify no orphaned files
terminal("find . -name '*.pyc' -o -name '__pycache__' | xargs rm -rf")

# Check imports work
terminal("python -c 'from new_package import defs; print(\"OK\")'")
```

### Phase 4: Summary

Present final summary:

```markdown
## ✅ Refactoring Complete

### Final Structure
```
new_package/
├── ... (tree view)
```

### Summary
| Action | Count |
|--------|-------|
| New files created | 12 |
| Files updated | 4 |
| Files deleted | 2 |
| Directories created | 6 |

### Next Steps
1. Update README.md references
2. Run tests to verify imports
3. Deploy to staging
```

## Key Principles

### Never Skip the Approval Gate

**Bad:** Start refactoring immediately after user asks
**Good:** Show detailed changes, wait for explicit "Yes"

### Task Granularity

Each task should be:
- **2-5 minutes** of work
- **Atomic** (can be verified independently)
- **Reversible** (easy to undo if needed)

**Too big:** "Refactor entire codebase"
**Right size:** "Create resources/ folder and __init__.py"

### Create Before Delete

Always follow this order:
1. Create new files with new content
2. Update references to point to new files
3. Verify everything works
4. Delete old files

**Never:** Delete first, then try to recreate from memory

### Verify References

After any move/rename:
- Update import statements
- Update configuration files
- Update documentation references
- Test that imports resolve

## Common Patterns

### Package Rename (hyphen to underscore)

```python
# Before: my-package/
# After:  my_package/

# 1. Create new folder
mkdir("my_package")

# 2. Copy and update all .py files
for file in find("my-package", "*.py"):
    content = read_file(file)
    updated = content.replace("my-package", "my_package")
    write_file(file.replace("my-package", "my_package"), updated)

# 3. Update pyproject.toml, docker-compose.yml, etc.
# 4. Verify imports
# 5. Delete old folder
```

### Monolithic to Domain-Based

```python
# Before: assets.py (200 lines, all domains mixed)

# After:
# assets/
#   ├── domain_a/
#   │   └── assets.py
#   └── domain_b/
#       └── assets.py

# 1. Create folder structure
# 2. Split content into domain files
# 3. Create assets/__init__.py to export all
# 4. Update definitions.py imports
# 5. Delete old assets.py
```

### Adding Configuration Management

```python
# Before: Hardcoded paths throughout

# After:
# constants.py (centralized)
# all other files import from constants

# 1. Create constants.py with all paths/configs
# 2. Update each file to import from constants
# 3. Remove hardcoded values
# 4. Verify env var fallbacks work
```

## Error Handling

### If a Task Fails

1. **Stop** — Don't proceed to next task
2. **Diagnose** — Understand why it failed
3. **Fix** — Correct the issue
4. **Verify** — Confirm the fix works
5. **Resume** — Continue with next task

### If User Changes Requirements Mid-Refactoring

1. **Pause** — Stop current task
2. **Assess** — Determine impact of changes
3. **Update plan** — Present revised change list
4. **Get approval** — User must approve new plan
5. **Resume** — Continue with updated plan

## Integration with Other Skills

### With writing-plans

- **writing-plans** = Create implementation plans for NEW features
- **approval-gated-refactoring** = Restructure EXISTING code

### With subagent-driven-development

For very large refactorings (>20 tasks), consider delegating individual tasks to subagents while maintaining the approval gate and tracking in the main session.

### With systematic-debugging

If refactoring reveals bugs or broken imports, switch to systematic-debugging to fix before continuing.

## Checklist

Before starting:
- [ ] Current state analyzed
- [ ] Target state designed
- [ ] Detailed change list created
- [ ] User approval obtained

During execution:
- [ ] Todo list created and updated
- [ ] Tasks executed in logical order
- [ ] Each task verified before marking complete
- [ ] References updated after moves/renames

After completion:
- [ ] Final structure verified
- [ ] Imports tested
- [ ] Summary presented to user

## Remember

```
Show changes first
Get explicit approval
Track tasks systematically
Create before delete
Verify at each step
```

**Refactoring without approval is risky. Refactoring with approval and tracking is safe.**
