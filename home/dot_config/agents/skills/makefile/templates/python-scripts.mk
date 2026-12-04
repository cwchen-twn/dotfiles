# ---- python scripts: standard library only, no uv or pyproject; ruff pinned in mise.toml ----
# For repos whose Python is scripts and their tests (run as `python3 -I scripts/<name>`), not a package. Add from
# the first script, not after fifty:
#   mise.toml     ruff = "<version>"   (a gate linter, so CI and local runs use the same one)
#   ruff.toml     line-length, target-version, [lint] select; [lint.isort] known-first-party for local modules
#   pyrefly.toml  search-path = ["scripts", "tests"]: the import roots, for the editor's pyrefly (Mason), not the gate
# ruff finds only *.py by itself, so name the extension-less entry points explicitly.
PY_SRC := scripts tests $(addprefix scripts/,<script> <script>)

.PHONY: python/init python/tidy python/lint python/test python/audit python/build python/updatedep
python/init python/audit python/build python/updatedep:
	@:
python/tidy:
	ruff check --fix $(PY_SRC)
	ruff format $(PY_SRC)
python/lint:
	ruff check $(PY_SRC)
	ruff format --check $(PY_SRC)
python/test:
	python3 -I -m unittest discover -s tests
