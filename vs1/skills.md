# Skill: Release TYKON VS Version

## Description
Automated release workflow for TYKON 4.0 Vehicle Services. This skill performs a complete release cycle: removing `-SNAPSHOT`, tagging, merging to master, and preparing the next development version. It includes interactive prompts for SNAPSHOT handling and JIRA issue collection.

## Context
- **Project**: TYKON 4.0 Vehicle Services (VS1)
- **Repository root**: One directory above `backend/`
- **Version location (build.gradle)**: `backend/build.gradle` — line like `version = '1.5.22-SNAPSHOT'`
- **Version location (flake.nix)**: `flake.nix` (in repo root, one dir above backend) — line like `version = "1.5.22-SNAPSHOT";`
- **Release notes directory**: `backend/src/main/resources/release-notes/`
- **Release notes naming**: `v{version}.md` (e.g. `v1.5.22.md`)
- **Release notes header format**: `# Tykon 4.0 VEHICLE SERVICES {version}`
- **Version format**: `MAJOR.MINOR.PATCH` (e.g. `1.5.22`). We increment the PATCH number for each release.
- **JIRA URL pattern**: `https://devstack.vwgroup.com/jira/browse/{JIRA_KEY}`

## Steps

### Step 1 — Checkout develop and pull
Stash any uncommitted local changes before switching branches (only if the working tree is dirty), then restore them after pulling. Track whether a stash was created so we only pop when needed.
```bash
# only stash when there are actual local changes
stash_if_needed   # sets DID_STASH=true when dirty
git checkout develop
git pull
pop_stash_if_needed   # pops only if DID_STASH=true
```

### Step 2 — Read current version from build.gradle
Read `backend/build.gradle` and extract the version from the line:
```groovy
version = '1.5.22-SNAPSHOT'
```
Remove the `-SNAPSHOT` suffix if present. This is the **base version** (e.g. `1.5.22`).

### Step 3 — Determine release version (SNAPSHOT check)
**If `-SNAPSHOT` is present** in the current version string:
- The release version is the base version (e.g. `1.5.22-SNAPSHOT` → `1.5.22`).

**If `-SNAPSHOT` is NOT present**:
- **Ask the user**: _"No -SNAPSHOT suffix found. Do you still want to increment the patch version? (yes/no)"_
  - If **yes**: increment the patch → e.g. `1.5.22` → `1.5.23`. This becomes the release version.
  - If **no**: keep the current version as the release version.

Update `backend/build.gradle` with the release version (no `-SNAPSHOT`):
```groovy
version = '1.5.22'
```

### Step 4 — Create or update release notes (interactive JIRA collection)
Look for the file `backend/src/main/resources/release-notes/v{version}.md`.

**Before writing the file, interactively collect JIRA issues from the user:**

Repeat the following in a loop:
1. Ask: _"JIRA issue key (e.g. TYWW-12345):"_ → user provides e.g. `TYWW-22721`
2. Ask: _"Description:"_ → user provides e.g. `The system is now printing correct values in COC file for hybrid plugin vehicles (PHEVs).`
3. Ask: _"Add another JIRA issue? (yes/no)"_ → if `yes`, go back to step 1; if `no`, stop.

For each collected JIRA issue, generate a line in this format:
```
* [TYWW-22721](https://devstack.vwgroup.com/jira/browse/TYWW-22721): The system is now printing correct values in COC file for hybrid plugin vehicles (PHEVs).
```

**If the release notes file does NOT exist**, create it with:
```markdown
# Tykon 4.0 VEHICLE SERVICES {version}

## Changes
* [TYWW-22721](https://devstack.vwgroup.com/jira/browse/TYWW-22721): Description here.
* [TYWW-22760](https://devstack.vwgroup.com/jira/browse/TYWW-22760): Another description.
```

**If the file already exists**, insert the collected JIRA lines immediately after the `## Changes` line.

### Step 5 — Update flake.nix with the release version
In the repo root `flake.nix` (one directory above `backend/`), update the version line:
```nix
version = "{version}";
```
For example: `version = "1.5.22";`

### Step 6 — Commit the release
```bash
git add backend/build.gradle flake.nix backend/src/main/resources/release-notes/v{version}.md
git commit -m "version: release {version}"
```

### Step 7 — Create annotated git tag
If the tag `v{version}` already exists, ask the user: _"Tag 'v{version}' already exists. Do you want to overwrite (force-replace) the existing tag? (yes/no)"_
- If **yes**: delete the local and remote tag, then recreate it.
- If **no**: keep the existing tag and continue.

```bash
# Check if tag exists first
git rev-parse v{version}   # exits 0 if tag exists
# If exists and user wants to overwrite:
git tag -d v{version}
git push origin --delete v{version}
# Then (re-)create:
git tag -a v{version} -m "Release version {version}"
```

### Step 8 — Push tag and branch
```bash
git push origin v{version}
git push
```

### Step 9 — Merge develop into master
Stash any uncommitted local changes only if the working tree is dirty, to avoid checkout conflicts. Track whether a stash was created.
```bash
stash_if_needed   # sets DID_STASH=true when dirty
git checkout master
git pull
git merge develop -m "Merge develop into master for release {version}"
git push
```

### Step 10 — Prepare next development version
Switch back to develop and restore stashed changes only if a stash was created in Step 9. Then increment the **patch** (third) number of the release version by 1 and append `-SNAPSHOT`.

Example: `1.5.22` → `1.5.23-SNAPSHOT`

```bash
git checkout develop
pop_stash_if_needed   # pops only if DID_STASH=true
```

Update `backend/build.gradle`:
```groovy
version = '1.5.23-SNAPSHOT'
```

Update `flake.nix` (repo root):
```nix
version = "1.5.23-SNAPSHOT";
```

### Step 11 — Commit the next development version
```bash
git add backend/build.gradle flake.nix
git commit -m "version: prepare next expected version"
git push
```

## Validation
After the workflow completes, verify:
1. The git tag `v{version}` exists: `git tag -l "v{version}"`
2. `master` branch contains the release commit
3. `develop` branch has the next SNAPSHOT version
4. Release notes file exists at the expected path with JIRA entries

## Quick Command (Makefile + release.sh)
The release workflow is implemented as an interactive shell script (`release.sh`) called by the Makefile:
```bash
cd backend
make release            # Execute full interactive release
make release-dry-run    # Preview what would happen (also prompts for JIRA issues)
```
