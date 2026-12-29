# Task interface for this repo: run `make` (or `make help`) to list targets.
# Tool versions live in mise.toml; this file only runs tasks. GNU Make 3.81 compatible (macOS).
#
# Each stack below defines <stack>/tidy, /lint and /test (a no-op `@:` where a verb doesn't apply).
# The contract targets fan out to every stack listed in STACKS. `make audit` is the gate: the pre-push hook and CI run it.

-include .env

STACKS := shell fish lua python ansible markdown chezmoi workflows

# The pinned tools from mise.toml come first on PATH, ahead of Mason's or the system's copies.
export PATH := $(shell mise bin-paths 2>/dev/null | tr '\n' ':')$(PATH)

RENDERED    := build/rendered
SHFMT       := shfmt -i 4 -ci -bn
SHELL_FILES  = $(shell scripts/shell-files.sh)
FISH_FILES   = $(shell git ls-files '*.fish')
LUA_FILES    = $(shell git ls-files '*.lua')

.DEFAULT_GOAL := help

##help: List the targets
.PHONY: help
help:
	@echo 'Usage: make <target> [name=value ...]'
	@sed -n 's/^##//p' $(MAKEFILE_LIST) | column -t -s ':' | sed -e 's/^/ /'

##init: Install the pinned tools (mise) and the git hooks
.PHONY: init
init:
	mise install
	@if command -v pre-commit >/dev/null 2>&1; then pre-commit install --hook-type pre-commit --hook-type pre-push; else echo "pre-commit not installed: skipping hooks"; fi

##tidy: Format scripts, Lua, Python and Markdown (writes files)
.PHONY: tidy
tidy: $(addsuffix /tidy,$(STACKS))

##lint: Static checks (read-only)
.PHONY: lint
lint: $(addsuffix /lint,$(STACKS)) lint/public lint/budgets lint/citations lint/rules-index lint/labwc-keys lint/no-log lint/hygiene

##test: Build the chezmoi source state for a fresh machine (dry run), and check the makefile skill's snippets
.PHONY: test
test: $(addsuffix /test,$(STACKS)) test/snippets test/claude-next test/agents-doctor test/main-worktree-state test/harness-log test/budgets test/citations test/rules-index test/shell-files test/devflow test/devflow-gitlab test/mermaid-render test/sleep-hook test/hibernate test/ssh-fleet test/labwc-keys test/keys test/thunderbird-save test/ci-image test/release test/git-install test/tag-push-guard test/ask-rules test/mem-stat test/dbeaver-choice test/ini-settings test/optional-apps test/no-log

##test/snippets: Every stack snippet in the makefile skill has a rule for each target Makefile.base fans out, and its contract targets are defined
.PHONY: test/snippets
test/snippets:
	scripts/check-stack-snippets.sh

##test/devflow: devflow runs against a fake tea (fixtures from real captures) and a git fixture, and fails loud on an HTTP error tea exits 0 on: five suites at the same time
.PHONY: test/devflow test/devflow/base test/devflow/merge test/devflow/body test/devflow/clean test/devflow/prune
test/devflow:
	$(MAKE) --no-print-directory -j5 $(addprefix $@/,base merge body clean prune)

test/devflow/base:
	scripts/check-devflow.sh

test/devflow/merge test/devflow/body test/devflow/clean test/devflow/prune: test/devflow/%:
	scripts/check-devflow-$*.sh

##test/devflow-gitlab: devflow on a GitLab origin runs against a fake glab (fixtures from real captures): three suites at the same time
.PHONY: test/devflow-gitlab test/devflow-gitlab/base test/devflow-gitlab/merge test/devflow-gitlab/clean
test/devflow-gitlab:
	$(MAKE) --no-print-directory -j3 $(addprefix $@/,base merge clean)

test/devflow-gitlab/base:
	scripts/check-devflow-gitlab.sh

test/devflow-gitlab/merge test/devflow-gitlab/clean: test/devflow-gitlab/%:
	scripts/check-devflow-gitlab-$*.sh

##test/claude-next: claude-next finds fixture checkouts by origin URL and names each forge's CLI (outside tmux)
.PHONY: test/claude-next
test/claude-next:
	scripts/check-claude-next.sh

##test/agents-doctor: agents-doctor reports each rule's drift on fixture repos with a bare origin, a mutation per rule of standard.md, and fails loud on a source it can't read
.PHONY: test/agents-doctor
test/agents-doctor:
	python3 -I scripts/test_agents_doctor.py

##test/main-worktree-state: The Bash state hook reports a command that changed a main checkout, and stays silent otherwise
.PHONY: test/main-worktree-state
test/main-worktree-state:
	scripts/check-main-worktree-state.sh

##test/harness-log: The harness-log hook writes one line per captured event fixture, stays silent and fail-open, and the suite catches a hook that never writes
.PHONY: test/harness-log
test/harness-log:
	scripts/check-harness-log.sh

##test/citations: The citation check fails on a missing path and accepts templates, ./ and other repos' paths and pinned historical ones
.PHONY: test/citations
test/citations:
	scripts/check-citations-test.sh

##test/budgets: The budget check fails on an oversized file, a rule without paths, a missing AGENTS.md or an empty layer
.PHONY: test/budgets
test/budgets:
	scripts/check-budgets-test.sh

##test/rules-index: The index check fails on a missing or stale section, a pattern in one place only, or a line it can't read
.PHONY: test/rules-index
test/rules-index:
	scripts/check-rules-index-test.sh

##test/shell-files: The shell lint list holds tracked and new untracked scripts, and skips ignored, deleted and template files
.PHONY: test/shell-files
test/shell-files:
	scripts/shell-files-test.sh

##test/mermaid-render: mermaid-render refuses every unreadable argument form; where Brave exists it also draws a cropped transparent PNG and exits 1 on a syntax error
.PHONY: test/mermaid-render
test/mermaid-render:
	scripts/mermaid-render-test.sh

##test/sleep-hook: The MacBook sleep hook waits for a starting Wi-Fi driver, retries, and reports a failed hibernation; a hook that doesn't wait fails the suite
.PHONY: test/sleep-hook
test/sleep-hook:
	scripts/sleep-hook-test.sh

##test/hibernate: hibernate.sh on a fake machine: upgrade from a small partition, rerun, swapoff and fallocate failures, a full disk, a big partition (skipped outside Linux)
.PHONY: test/hibernate
test/hibernate:
	scripts/hibernate-test.sh

##test/ssh-fleet: ssh-fleet against fake ssh commands: plans connect nowhere, a failed host is reported, and the password stays out of arguments
.PHONY: test/ssh-fleet
test/ssh-fleet:
	scripts/ssh-fleet-test.sh

##test/labwc-keys: The labwc key check fails on a keybind without a label and on a built-in key of labwc that is not listed
.PHONY: test/labwc-keys
test/labwc-keys:
	scripts/check-labwc-keys-test.sh

##test/keys: keys opens the cheat sheet or its Neovim part, and reports a missing page on stderr and as a notification
.PHONY: test/keys
test/keys:
	scripts/keys-test.sh

##test/thunderbird-save: thunderbird-save on a fixture profile keeps accounts and signatures, drops the rest, and refuses a running Thunderbird
.PHONY: test/thunderbird-save
test/thunderbird-save:
	scripts/thunderbird-save-test.sh

##test/git-install: The git install script on a fake machine, with stubbed sudo, mise and dpkg-divert: every failing step leaves a working git (skipped outside Linux)
.PHONY: test/git-install
test/git-install:
	scripts/git-install-test.sh

##test/tag-push-guard: An agent's tag push is refused and a named one, a branch and the user's own go through, by real pushes beside a repo pre-push hook and without one (installs the pinned git in ~/.cache where git is before 2.54)
.PHONY: test/tag-push-guard
test/tag-push-guard:
	scripts/tag-push-guard-test.sh

##test/ask-rules: The rendered ask rules match raw merges, --no-verify, forced worktree removal and deploys, and no read, local tag or release preview, and no hook rewrites a command
.PHONY: test/ask-rules
test/ask-rules:
	python3 -I scripts/test_ask_rules.py

##test/mem-stat: mem-stat on a fake /proc built from real captures: swap roles, per-app use, --where's mapping and only real kills
.PHONY: test/mem-stat
test/mem-stat:
	python3 -I scripts/test_mem_stat.py

##test/dbeaver-choice: DBeaver's highest released version is chosen whatever the order, and installed only when missing or older (ansible-playbook on a captured API response)
.PHONY: test/dbeaver-choice
test/dbeaver-choice:
	ANSIBLE_PLAYBOOK=$(ANSIBLE_BIN)/ansible-playbook python3 -I scripts/test_dbeaver_choice.py

##test/ini-settings: The ini_settings module leaves the files community.general.ini_file left, on captures of the managed ones, edge cases and random files, and runs through Ansible (with ansible-playbook's own Python)
.PHONY: test/ini-settings
test/ini-settings:
	ANSIBLE_PLAYBOOK=$(ANSIBLE_BIN)/ansible-playbook $(ANSIBLE_PYTHON) -I scripts/test_ini_settings.py

##test/optional-apps: A failed optional app is recorded and the play goes on; chezmoi apply names it, retries only it and clears the record (real chezmoi, stub ansible-playbook)
.PHONY: test/optional-apps
test/optional-apps:
	ANSIBLE_PLAYBOOK=$(ANSIBLE_BIN)/ansible-playbook python3 -I scripts/test_optional_apps.py

##test/no-log: The no_log check passes the real tree and fails each way a task could log the GitHub token (with ansible-playbook's own Python)
.PHONY: test/no-log
test/no-log:
	$(ANSIBLE_PYTHON) -I scripts/test_ansible_no_log.py

##test/ci-image: ci-image.sh reads one mise pin, keeps tokens out of arguments and pushes only a new vX.Y.Z tag
.PHONY: test/ci-image
test/ci-image:
	scripts/ci-image-test.sh

##test/release: release.sh tags after a Renovate-only change and without one, previews without tagging, and refuses an existing tag
.PHONY: test/release
test/release:
	scripts/release-test.sh

# The CI image (ci/Dockerfile). CI_IMAGE names what is built, and what a release tag's run pushes from.
CI_IMAGE ?= dotfiles-ci:local

##ci/image: Build the CI image and print its tool versions (CI_IMAGE names it)
.PHONY: ci/image ci/image/push
ci/image:
	scripts/ci-image.sh build "$(CI_IMAGE)"

##ci/image/push: In a vX.Y.Z tag's CI run, push CI_IMAGE to the registry under that version, never over an existing one
ci/image/push:
	scripts/ci-image.sh push "$(CI_IMAGE)"

# ---- release: the tag only; CI builds and pushes the image (.gitea/workflows/ci-image.yaml) ----
##release: Preview the vX.Y.Z tag, and with confirm=yes tag main and push (version=X.Y.Z summary="...")
.PHONY: release
release:
	@test -n "$(version)" || { echo 'usage: make release version=X.Y.Z summary="..." [confirm=yes]'; exit 1; }
	./scripts/release.sh "$(version)" "$(summary)" "$(confirm)"

##audit: The gate run before a push and in CI - lint + test + secret scan of the whole history
.PHONY: audit
audit: lint test
	gitleaks git --no-banner --redact .

##audit/push: The pre-push gate - refuse a dirty or untracked tree, then run audit
.PHONY: audit/push
audit/push:
	@s=$$(git status --porcelain --untracked-files=all) || { echo 'audit/push: git status failed' >&2; exit 1; }; \
	if [ -n "$$s" ]; then \
		echo 'audit/push: refusing: uncommitted or untracked files, and audit checks the tree, not the pushed commits:' >&2; \
		echo "$$s" >&2; exit 1; \
	fi; \
	if [ -n "$${PRE_COMMIT_TO_REF:-}" ] && [ "$$PRE_COMMIT_TO_REF" != "$$(git rev-parse HEAD)" ]; then \
		echo 'audit/push: refusing: the pushed commit is not the checked-out HEAD; push from its own checkout' >&2; \
		exit 1; \
	fi
	@$(MAKE) audit

##updatedep: Bump the tool pins in mise.toml and the pre-commit hook revisions now (Renovate does it monthly)
.PHONY: updatedep
updatedep:
	mise upgrade --bump
	pre-commit autoupdate

# Renovate can't see these: lazy.nvim pins plugins in lazy-lock.json, Mason pins nothing. Run it when the monthly
# Renovate PR arrives, on the machine you edit from, and commit lazy-lock.json with it.
##nvim/update: Update nvim plugins (lazy-lock.json, copied back to the source) and Mason packages on this machine
.PHONY: nvim/update
nvim/update:
	nvim --headless '+Lazy! sync' +qa
	nvim --headless -c 'lua require("cwchen.util.mason_sync").run({ upgrade = true })'
	chezmoi re-add $(HOME)/.config/nvim/lazy-lock.json

##upgradeable: List tools with newer versions than the pins
.PHONY: upgradeable
upgradeable:
	mise outdated --bump

##clean: Remove build output and tool caches
.PHONY: clean
clean:
	rm -rf ./build ./ansible/.ansible

##apply/dry: Show what chezmoi apply would change on this machine (read-only)
.PHONY: apply/dry
apply/dry:
	chezmoi apply --dry-run --verbose --source "$(CURDIR)"

##lint/public: No internal IPs or work domains in tracked files (public repo)
.PHONY: lint/public
lint/public:
	scripts/check-public.sh

##lint/citations: the agent config and definitions cite no repo or target path that doesn't exist
.PHONY: lint/citations
lint/citations:
	scripts/check-citations.sh

##lint/budgets: AGENTS.md, rules, skills and agent definitions stay within the budgets of standard.md, rules carry paths, and the README's layer table agrees
.PHONY: lint/budgets
lint/budgets:
	scripts/check-budgets.sh
	scripts/check-readme-layers.sh

##lint/rules-index: The rules index (RULES.md) and each rule's paths: frontmatter name the same patterns
.PHONY: lint/rules-index
lint/rules-index:
	scripts/check-rules-index.sh

##lint/labwc-keys: Every labwc keybind has a label for the cheat sheet, and labwc's built-in keys (where its docs are) are listed
.PHONY: lint/labwc-keys
lint/labwc-keys:
	scripts/check-labwc-keys.py

##lint/no-log: Every Ansible task that holds the GitHub token has no_log: true, so it stays out of the system journal
.PHONY: lint/no-log
lint/no-log:
	$(ANSIBLE_PYTHON) -I scripts/check-ansible-no-log.py

##lint/hygiene: pre-commit-hooks file checks on every file (whitespace, EOF, YAML/JSON/TOML, keys)
.PHONY: lint/hygiene
lint/hygiene:
	SKIP=make-lint,make-audit,no-commit-to-branch,gitleaks pre-commit run --all-files --show-diff-on-failure

# ---- shell: plain scripts are formatted and checked; rendered templates are checked only ----
.PHONY: shell/tidy shell/lint shell/test
shell/tidy:
	$(SHFMT) -w $(SHELL_FILES)
shell/lint: chezmoi/render
	shellcheck $(SHELL_FILES)
	$(SHFMT) -d $(SHELL_FILES)
	shellcheck $$(scripts/shell-files.sh $(RENDERED))
shell/test:
	@:

# ---- fish: fish_indent on plain files; syntax check on those and the rendered templates ----
# fish 4 is one binary that acts as fish_indent when called by that name; mise's package ships only `fish`,
# so the pinned one is linked here (a system fish_indent may be a different version, or missing as in CI).
FISH_INDENT := build/bin/fish_indent
$(FISH_INDENT):
	mkdir -p $(@D) && ln -sf "$$(command -v fish)" $@
.PHONY: fish/tidy fish/lint fish/test
fish/tidy: $(FISH_INDENT)
	$(FISH_INDENT) -w $(FISH_FILES)
fish/lint: chezmoi/render $(FISH_INDENT)
	$(FISH_INDENT) --check $(FISH_FILES)
	@for f in $(FISH_FILES) $$(find $(RENDERED) -name '*.fish'); do fish --no-execute "$$f" || exit 1; done
fish/test:
	@:

# ---- lua: nvim config (stylua.toml) ----
.PHONY: lua/tidy lua/lint lua/test
lua/tidy:
	stylua $(LUA_FILES)
lua/lint:
	stylua --check $(LUA_FILES)
lua/test:
	@:

# ---- python: helper scripts shipped by ansible roles, and the extensionless devflow and its fake tea and glab (ruff.toml) ----
PY_FILES := ansible scripts home/dot_local/bin/executable_devflow home/dot_local/bin/executable_agents-doctor home/dot_local/bin/executable_thunderbird-save home/dot_local/bin/executable_mem-stat-report scripts/fixtures/devflow/fake-tea scripts/fixtures/devflow/fake-glab
.PHONY: python/tidy python/lint python/test
python/tidy:
	ruff check --fix $(PY_FILES)
	ruff format $(PY_FILES)
python/lint:
	ruff check $(PY_FILES)
	ruff format --check $(PY_FILES)
python/test:
	@:

# ---- ansible: ansible-lint (profile and skips in ansible/.ansible-lint) includes the syntax check ----
# It is the system's copy, by full path, because Mason's (the editor's) comes earlier on PATH. On Debian the Ansible that
# checks the playbook is then the one that runs it, with the collections the full ansible package bundles.
# Homebrew's ansible-lint always runs its own ansible-core, which has no collections: it gets the ansible formula's.
# Nothing is downloaded (--offline), and the copy older checkouts got from Galaxy goes, as it would shadow the bundle.
# stdin is /dev/null: under make -j node sets the shared one non-blocking, and Ansible refuses to start on that.
ifeq ($(shell uname -s),Darwin)
ANSIBLE_BIN         := /opt/homebrew/bin
ANSIBLE_INSTALL     := brew install ansible ansible-lint
ANSIBLE_COLLECTIONS := $(wildcard /opt/homebrew/opt/ansible/libexec/lib/python3.*/site-packages)
else
ANSIBLE_BIN         := /usr/bin
ANSIBLE_INSTALL     := sudo apt install ansible ansible-lint
ANSIBLE_COLLECTIONS :=
endif
# The Python that runs that ansible-playbook, from its shebang: it has the libraries Ansible uses, PyYAML among them.
ANSIBLE_PYTHON = "$$(sed -n '1s/^\#! *//p' $(ANSIBLE_BIN)/ansible-playbook)"
# The config is named because Ansible ignores an ansible.cfg found in a world-writable directory, as CI's checkout is.
.PHONY: ansible/tidy ansible/lint ansible/test
ansible/tidy:
	@:
ansible/lint:
	@for t in ansible-lint ansible-playbook; do \
		[ -x "$(ANSIBLE_BIN)/$$t" ] || { echo "$(ANSIBLE_BIN)/$$t is missing: $(ANSIBLE_INSTALL)" >&2; exit 1; }; \
	done
	rm -rf ansible/.ansible/collections
	cd ansible && ANSIBLE_CONFIG="$(CURDIR)/ansible/ansible.cfg" PATH="$(ANSIBLE_BIN):$$PATH" $(if $(ANSIBLE_COLLECTIONS),ANSIBLE_COLLECTIONS_PATH="$(ANSIBLE_COLLECTIONS)") $(ANSIBLE_BIN)/ansible-lint --offline --project-dir . </dev/null
ansible/test:
	@:

# ---- markdown: markdownlint-cli2 (.markdownlint-cli2.yaml) ----
.PHONY: markdown/tidy markdown/lint markdown/test
markdown/tidy:
	markdownlint-cli2 --fix
markdown/lint:
	markdownlint-cli2
markdown/test:
	@:

# ---- chezmoi: render templates with the fixture config (ci/chezmoi.toml), dry-run a fresh apply ----
.PHONY: chezmoi/tidy chezmoi/lint chezmoi/test chezmoi/render
chezmoi/tidy chezmoi/lint:
	@:
chezmoi/render:
	scripts/chezmoi-render.sh
chezmoi/test:
	scripts/chezmoi-test.sh

# ---- workflows: Gitea Actions ----
.PHONY: workflows/tidy workflows/lint workflows/test
workflows/tidy workflows/test:
	@:
workflows/lint:
	actionlint -config-file .gitea/actionlint.yaml .gitea/workflows/*.yaml
