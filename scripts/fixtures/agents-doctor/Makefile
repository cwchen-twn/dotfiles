# Task interface for this repo: run `make` (or `make help`) to list targets.
# Tool versions live in mise.toml; this file only runs tasks. GNU Make 3.81 compatible (macOS).
#
# Started from the project-template repo (the makefile skill's Makefile.base, with no stack yet).
# Once the stack is chosen, add it to STACKS and paste its snippet from the makefile skill's templates/
# (go.mk, bun.mk, python-uv.mk, python-scripts.mk, ...). Each snippet defines <stack>/init, /tidy, /lint, /test,
# /audit, /build, /updatedep, and the contract targets below fan out to every stack in STACKS.

-include .env

# the pinned tools (mise.toml) come first on PATH, so make, pre-commit and CI run the same versions
export PATH := $(shell mise bin-paths 2>/dev/null | tr '\n' ':')$(PATH)

# Stacks in this repo, e.g. `go bun`, `python`, `rust`, `terraform helm`. Empty until the stack is chosen.
STACKS :=

.DEFAULT_GOAL := help

##help: List the targets
.PHONY: help
help:
	@echo 'Usage: make <target> [name=value ...]'
	@sed -n 's/^##//p' $(MAKEFILE_LIST) | column -t -s ':' | sed -e 's/^/ /'

##init: Install pinned tools (mise), dependencies and the git hooks
.PHONY: init
init: $(addsuffix /init,$(STACKS))
	mise install
	@if command -v pre-commit >/dev/null 2>&1; then pre-commit install --hook-type pre-commit --hook-type pre-push; else echo "pre-commit not installed: skipping hooks"; fi

##tidy: Format code and tidy modules/lockfiles (writes files)
.PHONY: tidy
tidy: $(addsuffix /tidy,$(STACKS))
	markdownlint-cli2 --fix

##lint: Static checks, read-only and quick (the pre-commit hook)
.PHONY: lint
lint: lint/markdown lint/hygiene $(addsuffix /lint,$(STACKS))

.PHONY: lint/markdown lint/hygiene
lint/markdown:
	markdownlint-cli2

# the pre-commit file checks on every file (make-lint and make-audit would recurse; the others only apply to a commit)
lint/hygiene:
	SKIP=make-lint,make-audit,no-commit-to-branch,gitleaks pre-commit run --all-files --show-diff-on-failure

##test: Unit and integration tests
.PHONY: test
test: $(addsuffix /test,$(STACKS))

##audit: The gate run by the pre-push hook and CI - lint + test + vulnerability and secret scans
.PHONY: audit
audit: lint test $(addsuffix /audit,$(STACKS))
	gitleaks git --no-banner --redact .

##build: Build artifacts
.PHONY: build
build: $(addsuffix /build,$(STACKS))

##updatedep: Update dependencies to their latest versions (writes files)
.PHONY: updatedep
updatedep: $(addsuffix /updatedep,$(STACKS))

##upgradeable: List pinned tools with newer versions
.PHONY: upgradeable
upgradeable:
	mise outdated --bump

##clean: Remove build output
.PHONY: clean
clean:
	rm -rf ./bin ./dist ./build

# ---- stack snippets below (paste from the makefile skill's templates/) ----
