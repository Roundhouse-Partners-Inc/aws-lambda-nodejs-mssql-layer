# AWS Lambda Node.js MSSQL Layer

## What it is

An AWS Lambda Layer that ships the [mssql](https://www.npmjs.com/package/mssql) npm package (SQL Server client) so
Node.js Lambda functions can connect to SQL Server without bundling the driver. It holds no application code: each
build is a zip containing only `node_modules`. Roundhouse Lambda functions attach it. Status: active. Published layers live in the Production AWS account (344349181969), region us-east-1,
under the layer name `nodejs-mssql-layer`.

Supported runtimes: Node.js 22.x and 24.x (the list is `versions.json`). Node.js 20 was dropped because tedious 20
(pulled in by mssql 12.8) needs Node.js 22 or newer.

## How it works

- Language and versions: Node.js 22 and 24 on Amazon Linux (AWS Lambda base images from `public.ecr.aws/lambda/nodejs`),
  built for `linux/amd64`. Single dependency: `mssql` (`^12.8.4`); the lockfile pins about 70 transitive packages
  (tedious, Azure identity SDK and others).
- Layout:
  - `versions.json`: the source of truth for supported Node.js runtimes; CI builds a matrix from it.
  - `package.json`, `package-lock.json`: the dependency and its pinned tree.
  - `Dockerfile`: two stages. Stage 1 installs native build tools and runs `npm ci --production`; stage 2 copies
    `node_modules` to `/opt/nodejs`.
  - `build.sh`: wraps the Docker build and extracts `dist/nodejs-mssql-layer-node<VERSION>.zip`. Refuses versions below 22.
  - `test/connection-test.js`: standalone script (exit 0 or 1) that connects to SQL Server and runs queries. No test framework.
  - `lambda/example-handler.js`: reference handler, not part of the layer.
  - `.github/workflows/`: `build-and-release.yml`, `check-updates.yml`, `dependabot-auto-merge.yml`; `.github/dependabot.yml`.
  - `SECURITY.md`: how to report a vulnerability.

```mermaid
flowchart LR
  V[versions.json] --> CI[build-and-release.yml]
  P[package.json + lockfile] --> D[Dockerfile]
  D --> CI
  CI -->|zip per Node version| T[SQL Server test]
  T -->|v*.*.* tag only| AWS[(Layer in Production AWS)]
  AWS --> L[Lambda function]
```

## Setup

You need Git and, to build locally, Docker (Linux/amd64 images) plus `zip`. Build the layer:

```bash
# Default is Node.js 22 (the default in build.sh)
./build.sh
# A specific version
./build.sh 24
```

Output: `dist/nodejs-mssql-layer-node<VERSION>.zip`. The SQL Server test needs a database, so it is normally run in CI
(see Tests and CI).

## Using the layer in a function

### Code

```javascript
const sql = require('mssql');

const config = {
  user: process.env.DB_USER,
  password: process.env.DB_PWD,
  server: process.env.DB_SERVER,
  database: process.env.DB_NAME,
  port: parseInt(process.env.DB_PORT) || 1433,
  options: {
    encrypt: true,
    trustServerCertificate: false,
  },
};

exports.handler = async (event) => {
  const pool = await sql.connect(config);
  const result = await pool.request().query('SELECT * FROM Products');
  return { statusCode: 200, body: JSON.stringify(result.recordset) };
};
```

### Attach the layer

```bash
aws lambda update-function-configuration \
  --function-name my-function \
  --layers "arn:aws:lambda:us-east-1:344349181969:layer:nodejs-mssql-layer:${LAYER_VERSION}"
```

Set `LAYER_VERSION` to the published layer version for your runtime from the
release you intend to use. AWS layer version numbers differ from repository
release tags.

## Config and secrets

The layer needs no configuration. A function using it reads its connection settings from its own environment; the
example handler and the test use these names (values come from the function's own configuration, never from this repo):

| Variable | Meaning |
|----------|---------|
| `DB_SERVER` | SQL Server host |
| `DB_PORT` | Port (default 1433) |
| `DB_NAME` | Database name |
| `DB_USER` | Login |
| `DB_PWD` | Password |

CI uses a throwaway `sa` password for a SQL Server service container that exists only for the job. Publishing uses
GitHub OIDC, with no stored AWS keys: `GitHubActionsDeployRole` in SharedServices (386930771048) assumes
`GitHubActionsCrossAccountRole` in Production (344349181969).

## Tests and CI

The SQL Server connection test (`test/connection-test.js`) runs in GitHub
Actions, on GitHub's own runners. Docker is not run on the maintainer's Mac, so builds and tests normally run in CI
(you can still build locally, see Setup). Do not run it on the XPS: this repo is public, so it never
uses the self-hosted XPS runners (Roundhouse-Infrastructure
`docs/xps-github-runners.md`, "What runs where").

To test a branch, start the **Build and Release Lambda Layer** workflow by hand
on it. You need write access to this repo, the branch must be pushed here (not
to a fork), and GitHub CLI 2.87.0 or newer (`gh --version`): older versions
start the run but do not print its URL, so the watch step below stops with "no
run ID". Pushing a branch alone starts nothing.

The commands name this repository and github.com outright, so a different
`origin`, `gh repo set-default`, `GH_REPO` or `GH_HOST` cannot send the push or
the run somewhere else. The push goes over HTTPS; if Git has no GitHub login
for that, run `gh auth setup-git` once.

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

To build and test only some runtimes (default: every runtime in
`versions.json`), use this block instead:

```bash
REPO=Roundhouse-Partners-Inc/aws-lambda-nodejs-mssql-layer
BRANCH=my-branch
RUN_URL=
git push --no-follow-tags "https://github.com/${REPO}.git" "refs/heads/${BRANCH}:refs/heads/${BRANCH}" \
  && RUN_URL=$(gh workflow run build-and-release.yml -R "github.com/${REPO}" --ref "$BRANCH" -f node_versions='["22"]') && echo "$RUN_URL"
RUN_ID="${RUN_URL##*/}"
gh run watch -R "github.com/${REPO}" "${RUN_ID:?no run ID: the push or dispatch failed, or gh printed no run URL}" --exit-status
```

Or on GitHub: **Actions** > **Build and Release Lambda Layer** > **Run
workflow**, pick the branch under **Use workflow from**, and select **Run
workflow**.

Always pick a branch, never a tag: on a `v*.*.*` tag the same workflow creates
a GitHub Release and publishes the layers to production AWS.

Where the result appears:

- The run URL printed above, or the **Actions** tab > **Build and Release
  Lambda Layer**, filtered to your branch. To list your branch's manual runs:

  ```bash
  gh run list -R github.com/Roundhouse-Partners-Inc/aws-lambda-nodejs-mssql-layer --workflow build-and-release.yml --branch my-branch --event workflow_dispatch
  ```

- Inside the run, each `test (<version>)` job's **Run Tests** step shows the
  test output; it ends with `All tests passed!` or `Test failed: <reason>`.
  The **Layer checks passed** job is green only when every build and test
  passed.
- The built zips are attached to the run as `layer-node<version>` artifacts
  for 30 days.

Opening a PR against `main` runs the same build and test automatically. The
**Layer checks passed** job is the status check `main` requires before a PR can
merge. Dependabot auto-merge relies on the repository's **Allow auto-merge**
setting (Settings > General); it must stay on, or `gh pr merge --auto` fails.

### Workflows

- **Build and Release Lambda Layer** (`build-and-release.yml`): builds each runtime in `versions.json` (22 and 24) on
  every PR to `main`, on pushes to `main` that change the layer files (`package.json`, `package-lock.json`,
  `versions.json`, `Dockerfile` or the workflow itself), and when started by hand (`workflow_dispatch`, any branch).
  It tests each layer against SQL Server 2022 in CI. On a `v*.*.*` tag it also creates a GitHub Release and publishes
  to production AWS.
- **Check for Runtime Updates** (`check-updates.yml`): weekly (Mondays 09:00 UTC) checks for new Lambda runtimes and
  new mssql major versions. If it finds any, it opens one issue, or updates the one that is open. It never changes code.
- **Dependabot auto-merge** (`dependabot-auto-merge.yml`): auto-merges minor and patch Dependabot PRs once required
  checks pass (`gh pr merge --auto`). Dependabot itself is configured in `.github/dependabot.yml` (npm and GitHub
  Actions, weekly).

### Automatic updates

- Minor and patch Dependabot PRs merge by themselves after **Layer checks passed** succeeds. No approval is involved, so
  **Allow GitHub Actions to create and approve pull requests** stays off.
- A daily run picks up minor and patch updates that are open without auto-merge, for example after a failed run. To hold
  an update back, convert its PR to a draft; turning off auto-merge alone lasts only until the next daily run.
- Keep **Layer checks passed** required on `main` (Settings > Branches). Without it, auto-merge does not wait for the
  tests.
- Major updates, which include the GitHub Actions updates, stay open for a person to review and merge. A minor update can
  still bring in a new major version of an indirect dependency; the tests are the guard there.
- The runtime check reports in the issue "Runtime updates available". Close it to skip a proposal; a new issue opens only
  when the list of versions changes.
- An auto-merged update starts no build on `main`; its PR was tested, and the release tag builds and tests again. A merge
  publishes nothing. See [Release](#release).

## Release

Create and push a version tag, for example `git tag v1.2.0 && git push origin v1.2.0`. The workflow builds, tests,
creates a GitHub Release and publishes a new layer version per runtime to Production. Never push a tag to test
something.

## Gotchas and history

- Node.js 20 support was removed with the mssql 12.8.4 update, which also fixed tedious, semver and msal-node CVEs (PR #33, December 2026).
- mssql 12.7.2 tightened parameter validation, so `test/connection-test.js` also covers `.input()` with Int and VarChar(255) parameters.
- AWS layer version numbers differ from repository release tags: take the version for your runtime from the release you intend to use.
- The `Dockerfile` comment still mentions Node 18 and AL2 (yum); only Node.js 22 and newer are built now, on AL2023 (dnf).
- Only the latest deployed version receives security updates (`SECURITY.md`).

## Where to read more

- `SECURITY.md`: reporting vulnerabilities.
- `lambda/example-handler.js`: a fuller handler with pooling.
- `CLAUDE.md`: the same build, test and release notes, for coding agents.

## Package Versions

| Package | Version |
|---------|---------|
| mssql   | ^12.8.4 |
