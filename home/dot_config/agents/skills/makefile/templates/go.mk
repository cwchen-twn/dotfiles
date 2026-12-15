# ---- go: needs go (mise); staticcheck and govulncheck are `tool` directives in go.mod, pinned there ----
# Add them once: go get -tool honnef.co/go/tools/cmd/staticcheck@latest
#                go get -tool golang.org/x/vuln/cmd/govulncheck@latest
# then `make tidy` (go get leaves go.sum untidy). Renovate's gomod manager bumps them like any dependency.
# Base's PATH line puts mise.toml's go first; a GOROOT/GOBIN exported by a shell's mise activation of
# another go version would still break it ("compile: version ... does not match"), under make and the commit hook.
# `go get -u ./...` skips tools, so updatedep upgrades them with `go get -u tool`.
unexport GOROOT GOBIN
.PHONY: go/init go/tidy go/lint go/test go/audit go/build go/updatedep
go/init:
	go mod download
go/tidy:
	go mod tidy
	go fmt ./...
go/lint:
	go vet ./...
	go tool staticcheck ./...
# gofmt over git's list, not `gofmt -l .`, which walks build/, bin/ and .claude/worktrees/ too (makefile skill,
# references/recipe-patterns.md, "A temp or cache dir inside a Go module"). The rev-parse line fails loud without
# a git work tree (sh has no pipefail, so a failing ls-files would pass); the sh filter drops tracked files deleted
# from disk, which gofmt can't open.
	git rev-parse --is-inside-work-tree >/dev/null
	files=$$(git ls-files -z -co --exclude-standard -- '*.go' \
		| xargs -0 sh -c 'for f; do [ ! -e "$$f" ] || printf "%s\0" "$$f"; done' sh \
		| xargs -0r gofmt -l) && test -z "$$files" || { echo "$$files"; echo "run: make tidy"; exit 1; }
go/test:
	go test -race ./...
go/audit:
	go mod tidy -diff
	go mod verify
	go tool govulncheck ./...
go/build:
	CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o ./bin/ ./cmd/...
go/updatedep:
	go get -u ./...
	go get -u tool
	go mod tidy
##run: Run the app (set the main package in the recipe)
.PHONY: run
run:
	go run ./cmd/$(notdir $(CURDIR))
