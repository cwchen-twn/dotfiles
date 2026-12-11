# CI jobs tied to an image

Moved from the CI part of SKILL.md, with the mirror rule added (cwchen-twn/dotfiles#266).

## 1. A job in the repo's own image has to bootstrap

The image workflow pushes `:main` only from `main` (pull requests build it without pushing), so the PR that points
`ci.yaml` at the image can't run until the image exists. Land the image workflow first, in its own PR; the PR that
switches `ci.yaml` follows.

## 2. A job that mirrors an image build pins everything that build pins

A CI job that stands in for a Dockerfile stage (it builds or tests what the stage builds, without the image) copies
the stage's unpinned tools along with its pinned ones. Pin in the job everything the build pins: the base image, the
package manager, each tool's version. Where neither the build nor the job pins a tool, the brief says so and proposes
the pin, or says why it is left out. An unpinned tool's next major can break the gate on a PR that never touched
dependencies.

Example: hispydevelopteam/PoliciaAPI!313 (#182). Its `test:spa` job pinned the Node image to match
`Dockerfile.hisag`'s frontend stage, but pnpm floated in both: `package.json` has no `packageManager` field, so
corepack downloaded whatever pnpm it defaulted to on each run. `/code-review` caught it after the brief was written.
