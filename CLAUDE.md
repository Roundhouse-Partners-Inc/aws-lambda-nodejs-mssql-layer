# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

AWS Lambda Layer providing the `mssql` npm package for SQL Server connectivity in Node.js Lambda functions. The build produces a zip per Node.js version containing only `node_modules` — no application code.

## Build Commands

```bash
# Build layer for the default Node.js version (`NODE_VERSION` default in build.sh)
./build.sh

# Build for a specific version
./build.sh 24

# Output: dist/nodejs-mssql-layer-node{VERSION}.zip
```

Requires Docker, which is not run on the Mac: build through the workflow as described under Testing. Builds target `linux/amd64` using AWS Lambda base images from `public.ecr.aws/lambda/nodejs`.

## Testing

`test/connection-test.js` needs a running SQL Server, so it runs only in GitHub Actions on GitHub-hosted runners. Never start Docker (or a SQL Server container) on the Mac; a guard hook refuses local container starts. Do not use the XPS either: this repo is public, and public repos never use the self-hosted XPS runners (Roundhouse-Infrastructure `docs/xps-github-runners.md`).

To test a branch, push it to this repo and start the build workflow on it by hand. Needs write access and GitHub CLI 2.87.0 or newer (older versions print no run URL, so the watch step stops with "no run ID"); a branch push alone runs nothing. The commands name the repo outright (push URL and `gh -R github.com/...`), so a different `origin`, `gh repo set-default`, `GH_REPO` or `GH_HOST` cannot redirect them, and the push sends only the branch, never tags (a pushed `v*.*.*` tag publishes to production). If HTTPS push has no login, run `gh auth setup-git` once.

```bash
REPO=Roundhouse-Partners-Inc/aws-lambda-nodejs-mssql-layer
BRANCH=my-branch
RUN_URL=
# Push only the branch (never tags) to this repo; start the run only if the push succeeded.
# gh prints the new run's URL, which ends in its run ID.
git push --no-follow-tags "https://github.com/${REPO}.git" "refs/heads/${BRANCH}:refs/heads/${BRANCH}" \
  && RUN_URL=$(gh workflow run build-and-release.yml -R "github.com/${REPO}" --ref "$BRANCH") && echo "$RUN_URL"
RUN_ID="${RUN_URL##*/}"
# Follow that exact run; exits non-zero if any job fails
gh run watch -R "github.com/${REPO}" "${RUN_ID:?no run ID: the push or dispatch failed, or gh printed no run URL}" --exit-status
```

To run only some runtimes, use this block instead of the one above:

```bash
REPO=Roundhouse-Partners-Inc/aws-lambda-nodejs-mssql-layer
BRANCH=my-branch
RUN_URL=
git push --no-follow-tags "https://github.com/${REPO}.git" "refs/heads/${BRANCH}:refs/heads/${BRANCH}" \
  && RUN_URL=$(gh workflow run build-and-release.yml -R "github.com/${REPO}" --ref "$BRANCH" -f node_versions='["22"]') && echo "$RUN_URL"
RUN_ID="${RUN_URL##*/}"
gh run watch -R "github.com/${REPO}" "${RUN_ID:?no run ID: the push or dispatch failed, or gh printed no run URL}" --exit-status
```

Pick a branch, never a tag: on a `v*.*.*` tag the workflow also releases and publishes to production AWS. The result is in the Actions tab: each `test (<version>)` job's "Run Tests" step prints `All tests passed!` or `Test failed: ...`, and `Layer checks passed` is green only if every build and test passed. A PR against `main` runs the same jobs automatically; `Layer checks passed` is the required status check for branch protection.

There is no test framework — `test/connection-test.js` is a standalone script that exits 0/1.

## Architecture

- **`versions.json`** — Source of truth for supported Node.js runtimes. CI reads this to build a matrix. Update this file to add/remove runtime support.
- **`Dockerfile`** — Multi-stage build. Stage 1 installs native build tools (auto-detects AL2 yum vs AL2023 dnf) and runs `npm ci --production`. Stage 2 copies the built `node_modules` to `/opt/nodejs`.
- **`build.sh`** — Wraps Docker build + extract into a zip. Takes Node.js version as argument.
- **`package.json`** — Single dependency: `mssql`. The lockfile pins transitive deps (~50 packages including tedious, Azure identity SDK).

## CI/CD & Releases

Three GitHub Actions workflows:

1. **`build-and-release.yml`** — Builds and tests on every PR to main, on pushes to main that touch the layer files, and on a manual run (`workflow_dispatch`, any branch). On version tags (`v*.*.*`), also creates a GitHub Release and publishes layers to AWS (Production account via OIDC chain through SharedServices).
2. **`check-updates.yml`** — Weekly cron checks for new Lambda runtimes and mssql major versions; opens or updates one issue ("Runtime updates available"), never a PR.
3. **`dependabot-auto-merge.yml`** — Auto-merges minor/patch dependabot PRs once required checks pass (`gh pr merge --auto`); a daily run picks up open ones that job missed.

**To release:** Create and push a version tag (e.g., `git tag v1.2.0 && git push origin v1.2.0`).

## AWS Publishing Targets

Layers publish to Production via OIDC role chaining:
- Production (344349181969)

Authentication: GitHub OIDC → SharedServices (386930771048) `GitHubActionsDeployRole` → target account `GitHubActionsCrossAccountRole`.
