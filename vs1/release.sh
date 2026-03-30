#!/bin/zsh
# ============================================================================
# release.sh — Interactive release workflow for TYKON 4.0 Vehicle Services
# ============================================================================
# Usage:  ./release.sh [--dry-run]
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# Paths (relative to dev-tools-jg/)
BUILD_GRADLE="../build.gradle"
FLAKE_NIX="../../flake.nix"
RELEASE_NOTES_DIR="../src/main/resources/release-notes"

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
fi

# ============================================================================
# Helpers
# ============================================================================
increment_patch() {
    local ver="$1"
    local major minor patch
    major=$(echo "$ver" | cut -d. -f1)
    minor=$(echo "$ver" | cut -d. -f2)
    patch=$(echo "$ver" | cut -d. -f3)
    echo "${major}.${minor}.$((patch + 1))"
}

# Stash local changes only when the working tree is dirty.
# Sets DID_STASH=true so we know whether to pop later.
DID_STASH=false
stash_if_needed() {
    DID_STASH=false
    if ! git diff --quiet HEAD 2>/dev/null || [[ -n "$(git ls-files --others --exclude-standard)" ]]; then
        git stash --include-untracked
        DID_STASH=true
    fi
}

pop_stash_if_needed() {
    if [[ "$DID_STASH" == true ]]; then
        git stash pop
        DID_STASH=false
    fi
}

# ============================================================================
# Step 1 — Checkout develop and pull
# ============================================================================
echo ""
echo "============================================"
echo "  TYKON VS Release Workflow"
echo "============================================"
echo ""
echo ">>> Step 1: Checkout develop and pull latest..."
if [[ "$DRY_RUN" == false ]]; then
    stash_if_needed
    git checkout develop
    git pull
    pop_stash_if_needed
else
    echo "  [dry-run] stash if needed && git checkout develop && git pull && pop stash if needed"
fi

# ============================================================================
# Step 2 — Read version from build.gradle
# ============================================================================
RAW_VERSION=$(grep "^version = " "$BUILD_GRADLE" | sed "s/version = '//;s/'//")
BASE_VERSION=$(echo "$RAW_VERSION" | sed "s/-SNAPSHOT//")

echo ""
echo ">>> Step 2: Current version in build.gradle: $RAW_VERSION"
echo "            Base version (without SNAPSHOT):  $BASE_VERSION"

# ============================================================================
# Step 3 — Handle SNAPSHOT / patch increment logic
# ============================================================================
echo ""
echo ">>> Step 3: Preparing release version..."

HAS_SNAPSHOT=false
if echo "$RAW_VERSION" | grep -q "\-SNAPSHOT"; then
    HAS_SNAPSHOT=true
fi

RELEASE_VERSION="$BASE_VERSION"

if [[ "$HAS_SNAPSHOT" == false ]]; then
    echo ""
    echo "  ⚠  No -SNAPSHOT suffix found in current version ($RAW_VERSION)."
    echo -n "  Do you still want to increment the patch version? (yes/no): "
    read ANSWER
    if [[ "$ANSWER" == "yes" || "$ANSWER" == "y" ]]; then
        RELEASE_VERSION=$(increment_patch "$BASE_VERSION")
        echo "  → Incrementing patch: $BASE_VERSION → $RELEASE_VERSION"
    else
        RELEASE_VERSION="$BASE_VERSION"
        echo "  → Keeping current version: $RELEASE_VERSION"
    fi
fi

echo "  Release version: $RELEASE_VERSION"

# Update build.gradle
if [[ "$DRY_RUN" == false ]]; then
    sed -i '' "s/^version = '.*'/version = '${RELEASE_VERSION}'/" "$BUILD_GRADLE"
    echo "  build.gradle updated."
else
    echo "  [dry-run] Would set build.gradle → version = '${RELEASE_VERSION}'"
fi

# ============================================================================
# Step 4 — Create / update release-notes with interactive JIRA prompts
# ============================================================================
RELEASE_NOTES_FILE="${RELEASE_NOTES_DIR}/v${RELEASE_VERSION}.md"

echo ""
echo ">>> Step 4: Handling release notes ($RELEASE_NOTES_FILE)..."

# Build the JIRA entries by prompting the user
JIRA_ENTRIES=""
echo ""
echo "  📝 Let's collect the JIRA issues for this release."
echo ""

ADD_MORE="yes"
while [[ "$ADD_MORE" == "yes" || "$ADD_MORE" == "y" ]]; do
    echo -n "  JIRA issue key (e.g. TYWW-12345): "
    read JIRA_KEY
    echo -n "  Description: "
    read JIRA_DESC

    ENTRY="* [${JIRA_KEY}](https://devstack.vwgroup.com/jira/browse/${JIRA_KEY}): ${JIRA_DESC}"
    if [[ -z "$JIRA_ENTRIES" ]]; then
        JIRA_ENTRIES="$ENTRY"
    else
        JIRA_ENTRIES="${JIRA_ENTRIES}\n${ENTRY}"
    fi
    echo "  ✓ Added: $ENTRY"
    echo ""
    echo -n "  Add another JIRA issue? (yes/no): "
    read ADD_MORE
    echo ""
done

# Create or update the release notes file
if [[ "$DRY_RUN" == false ]]; then
    if [[ ! -f "$RELEASE_NOTES_FILE" ]]; then
        echo "  File does not exist — creating..."
        echo "# Tykon 4.0 VEHICLE SERVICES ${RELEASE_VERSION}" > "$RELEASE_NOTES_FILE"
        echo "" >> "$RELEASE_NOTES_FILE"
        echo "## Changes" >> "$RELEASE_NOTES_FILE"
        echo -e "$JIRA_ENTRIES" >> "$RELEASE_NOTES_FILE"
    else
        echo "  File already exists — appending JIRA entries after '## Changes'..."
        # Insert JIRA entries right after the "## Changes" line
        # Use a temp file approach for reliability
        TMPFILE=$(mktemp)
        while IFS= read -r line; do
            echo "$line" >> "$TMPFILE"
            if [[ "$line" == "## Changes" ]]; then
                echo -e "$JIRA_ENTRIES" >> "$TMPFILE"
            fi
        done < "$RELEASE_NOTES_FILE"
        mv "$TMPFILE" "$RELEASE_NOTES_FILE"
    fi
    echo "  Release notes updated."
else
    echo "  [dry-run] Would write to $RELEASE_NOTES_FILE:"
    echo "    # Tykon 4.0 VEHICLE SERVICES ${RELEASE_VERSION}"
    echo "    "
    echo "    ## Changes"
    echo -e "    $JIRA_ENTRIES" | sed 's/^/    /'
fi

# ============================================================================
# Step 5 — Update flake.nix
# ============================================================================
echo ""
echo ">>> Step 5: Updating flake.nix to version ${RELEASE_VERSION}..."
if [[ "$DRY_RUN" == false ]]; then
    sed -i '' "s/version = \".*\";/version = \"${RELEASE_VERSION}\";/" "$FLAKE_NIX"
    echo "  flake.nix updated."
else
    echo "  [dry-run] Would set flake.nix → version = \"${RELEASE_VERSION}\";"
fi

# ============================================================================
# Step 6 — Commit release version
# ============================================================================
echo ""
echo ">>> Step 6: Committing release version..."
if [[ "$DRY_RUN" == false ]]; then
    git add "$BUILD_GRADLE" "$FLAKE_NIX" "$RELEASE_NOTES_FILE"
    git commit -m "version: release ${RELEASE_VERSION}"
else
    echo "  [dry-run] git add + git commit -m \"version: release ${RELEASE_VERSION}\""
fi

# ============================================================================
# Step 7 — Create annotated git tag
# ============================================================================
echo ""
echo ">>> Step 7: Creating git tag v${RELEASE_VERSION}..."
if [[ "$DRY_RUN" == false ]]; then
    if git rev-parse "v${RELEASE_VERSION}" >/dev/null 2>&1; then
        echo ""
        echo "  ⚠  Tag 'v${RELEASE_VERSION}' already exists."
        echo -n "  Do you want to overwrite (force-replace) the existing tag? (yes/no): "
        read OVERWRITE_TAG
        if [[ "$OVERWRITE_TAG" == "yes" || "$OVERWRITE_TAG" == "y" ]]; then
            git tag -d "v${RELEASE_VERSION}"
            git push origin --delete "v${RELEASE_VERSION}" 2>/dev/null || true
            git tag -a "v${RELEASE_VERSION}" -m "Release version ${RELEASE_VERSION}"
            echo "  → Tag replaced."
        else
            echo "  → Keeping existing tag."
        fi
    else
        git tag -a "v${RELEASE_VERSION}" -m "Release version ${RELEASE_VERSION}"
    fi
else
    echo "  [dry-run] git tag -a v${RELEASE_VERSION} -m \"Release version ${RELEASE_VERSION}\""
fi

# ============================================================================
# Step 8 — Push tag and branch
# ============================================================================
echo ""
echo ">>> Step 8: Pushing tag and branch..."
if [[ "$DRY_RUN" == false ]]; then
    git push origin "v${RELEASE_VERSION}"
    git push
else
    echo "  [dry-run] git push origin v${RELEASE_VERSION} && git push"
fi

# ============================================================================
# Step 9 — Merge develop into master
# ============================================================================
echo ""
echo ">>> Step 9: Merging develop into master..."
if [[ "$DRY_RUN" == false ]]; then
    stash_if_needed
    git checkout master
    git pull
    git merge develop -m "Merge develop into master for release ${RELEASE_VERSION}"
    git push
else
    echo "  [dry-run] stash if needed && git checkout master && git pull && git merge develop && git push"
fi

# ============================================================================
# Step 10 — Prepare next SNAPSHOT version
# ============================================================================
echo ""
echo ">>> Step 10: Preparing next development version..."
if [[ "$DRY_RUN" == false ]]; then
    git checkout develop
    pop_stash_if_needed
fi

NEXT_VERSION=$(increment_patch "$RELEASE_VERSION")
echo "  Next development version: ${NEXT_VERSION}-SNAPSHOT"

if [[ "$DRY_RUN" == false ]]; then
    sed -i '' "s/^version = '.*'/version = '${NEXT_VERSION}-SNAPSHOT'/" "$BUILD_GRADLE"
    sed -i '' "s/version = \".*\";/version = \"${NEXT_VERSION}-SNAPSHOT\";/" "$FLAKE_NIX"
else
    echo "  [dry-run] Would set build.gradle → version = '${NEXT_VERSION}-SNAPSHOT'"
    echo "  [dry-run] Would set flake.nix    → version = \"${NEXT_VERSION}-SNAPSHOT\";"
fi

# ============================================================================
# Step 11 — Commit next version
# ============================================================================
echo ""
echo ">>> Step 11: Committing next development version..."
if [[ "$DRY_RUN" == false ]]; then
    git add "$BUILD_GRADLE" "$FLAKE_NIX"
    git commit -m "version: prepare next expected version"
    git push
else
    echo "  [dry-run] git add + git commit -m \"version: prepare next expected version\" && git push"
fi

echo ""
echo "============================================"
echo "  Release ${RELEASE_VERSION} complete!"
echo "  develop is now at ${NEXT_VERSION}-SNAPSHOT"
echo "============================================"

