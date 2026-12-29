# syntax=docker/dockerfile:1
#
# dotfiles-ci: the image the `ci` job runs in, so a run installs nothing. It holds tools only, no repo code: the build
# context is mise.toml and .pre-commit-config.yaml (ci/Dockerfile.dockerignore). Built by `make ci/image`, locally or
# from .gitea/workflows/ci-image.yaml, which pushes it only for a vX.Y.Z tag. A job still runs `mise install` first:
# a no-op while the image matches mise.toml, and just the difference when a PR bumps a pin before the next tag.
#
# debian:forky is the release the machines track, so the ansible and ansible-lint that check the playbook are the
# packages that run it there (#473).
FROM debian:forky

# Ansible with its bundled collections, and what the gate and the JavaScript actions need around the mise tools.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ansible ansible-lint ca-certificates curl git make \
 && rm -rf /var/lib/apt/lists/*

# mise at the version the machines pin (scripts/ci-image.sh reads it from the chezmoi install script and passes it),
# checked against the release's SHASUMS256.txt.
ARG MISE_VERSION
RUN test -n "$MISE_VERSION" \
 && cd /tmp \
 && curl -fsSLO --retry 5 --retry-all-errors \
      "https://github.com/jdx/mise/releases/download/v${MISE_VERSION}/mise-v${MISE_VERSION}-linux-x64" \
 && curl -fsSL --retry 5 --retry-all-errors \
      "https://github.com/jdx/mise/releases/download/v${MISE_VERSION}/SHASUMS256.txt" \
      | grep " ./mise-v${MISE_VERSION}-linux-x64\$" | sed 's| ./| |' | sha256sum -c - \
 && install -m 0755 "mise-v${MISE_VERSION}-linux-x64" /usr/local/bin/mise \
 && rm -f "mise-v${MISE_VERSION}-linux-x64"

# Tools and hook environments live outside any home directory, and the shims come first on PATH so every job resolves
# the repo's mise.toml. The job's checkout path is not known here, so every config is trusted: this image only ever
# runs CI.
ENV MISE_DATA_DIR=/opt/mise \
    MISE_CACHE_DIR=/opt/mise/cache \
    MISE_TRUSTED_CONFIG_PATHS=/ \
    MISE_YES=1 \
    PRE_COMMIT_HOME=/opt/pre-commit \
    PATH=/opt/mise/shims:$PATH

WORKDIR /opt/ci
COPY mise.toml .pre-commit-config.yaml ./
# GH_PUBLIC_TOKEN (a no-scope github.com token) lifts api.github.com's anonymous limit for the installs. It is a build
# secret, never in a layer, and optional. JavaScript actions run `node` from PATH outside any directory with a
# mise.toml, where the shim has no version: hence the real symlink.
RUN --mount=type=secret,id=gh_token,env=GITHUB_TOKEN \
    mise install \
 && ln -s "$(mise which node)" /usr/local/bin/node \
 && node --version \
 && rm -rf /opt/mise/cache /root/.cache

# The hook environments `make lint/hygiene` uses, which it would otherwise build on every run. The same hooks as
# there are skipped, so no Go toolchain is built for gitleaks (the gate runs the mise one). pre-commit wants a git
# repository; an empty one runs no hook.
RUN git init -q . \
 && SKIP=make-lint,make-audit,no-commit-to-branch,gitleaks pre-commit run --all-files \
 && rm -rf .git /root/.cache

WORKDIR /
