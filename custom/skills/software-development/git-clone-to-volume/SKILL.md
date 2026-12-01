---
name: git-clone-to-volume
title: Clone Git Repository to Specific Volume Location
description: Clone a git repository to a specific volume path with debugging techniques for URL discovery and environment setup.
tags: [git, clone, volume, debugging, github]
---

# Clone Git Repository to Specific Volume Location

Use this skill when asked to clone a repository to a specific volume/folder location, especially when the exact URL is unknown or the volume doesn't exist yet.

## Steps

### 1. Locate or Create the Target Volume

```bash
# Check common mount locations
df -h | grep -i <volume_name>
find /mnt -name "*<volume_name>*" -type d 2>/dev/null

# If not found, create it at /mnt/<volume_name>
mkdir -p /mnt/<volume_name>/<subfolder>
```

### 2. Handle Missing or Ambiguous Repository URLs

When the repo URL is not provided or the initial guess fails:

**Technique: Find existing repos to infer URL patterns**
```bash
# Search for existing git repos on the system
find ~ -name "*.git" -type d 2>/dev/null | head -10

# Check the remote URL of an existing related repo
cd /path/to/existing/repo && git remote -v
```

**Common URL variations to try:**
- `https://github.com/<org>/<repo>.git`
- Try lowercase/uppercase variations of org name (e.g., `PriceSmart` vs `pricesmart`)
- Try different org names (e.g., `ejmolina-pricesmart` vs `pricesmart`)
- If SSH fails, try HTTPS (or vice versa)

**If repo not found via API (private orgs):**
- Ask user for the exact URL
- Check user's existing repo clones for URL patterns

### 3. Clone the Repository

```bash
cd /mnt/<volume>/<target_folder>
git clone <url>
```

### 4. Handle Folder Convention Corrections

User may clarify they want a different subfolder than initially stated:

```bash
# Move to correct location if needed
mkdir -p /mnt/<volume>/<correct_folder>
mv /mnt/<volume>/<wrong_folder>/<repo> /mnt/<volume>/<correct_folder>/
rmdir /mnt/<volume>/<wrong_folder> 2>/dev/null || rm -rf /mnt/<volume>/<wrong_folder>
```

## User-Specific Conventions

For this user's environment:
- PriceSmart volumes are at `/mnt/pricesmart/`
- Code repos go in `/mnt/pricesmart/psmt/` (not `repos/`)
- GitHub org names may be lowercase `pricesmart` or personal forks like `ejmolina-pricesmart`

## Verification

```bash
ls -la /mnt/<volume>/<correct_folder>/<repo>/
cd /mnt/<volume>/<correct_folder>/<repo>/ && git remote -v
```

## Pitfalls

- GitHub org names are case-sensitive in URLs
- Private repos won't show up in GitHub API searches
- SSH may not be available in all containers (fallback to HTTPS)
- Always confirm the exact folder structure with user if unclear