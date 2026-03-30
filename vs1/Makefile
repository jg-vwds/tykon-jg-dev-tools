# ============================================================================
# Release Makefile for TYKON 4.0 Vehicle Services
# ============================================================================
# Usage:
#   make release          - Full interactive release workflow
#   make release-dry-run  - Print what would happen without executing git commands
# ============================================================================

SHELL := /bin/zsh

.PHONY: release release-dry-run

# ============================================================================
# release — full interactive release (delegates to release.sh)
# ============================================================================
release:
	@./release.sh

# ============================================================================
# release-dry-run — preview what would happen (no git commands)
# ============================================================================
release-dry-run:
	@./release.sh --dry-run
