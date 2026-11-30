# AWS Lambda Node.js MSSQL Layer

AWS Lambda Layer providing [mssql](https://www.npmjs.com/package/mssql) for SQL Server connectivity in Node.js Lambda functions.

## Supported Runtimes

- Node.js 20.x
- Node.js 22.x
- Node.js 24.x

## Usage

### In Your Lambda Function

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

### Attach Layer to Lambda

```bash
aws lambda update-function-configuration \
  --function-name my-function \
  --layers "arn:aws:lambda:us-east-1:344349181969:layer:nodejs-mssql-layer:${LAYER_VERSION}"
```

Set `LAYER_VERSION` to the published layer version for your runtime from the
release you intend to use. AWS layer version numbers differ from repository
release tags.

## Local Development

### Build Layer Locally

```bash
# Build for Node.js 22 (default)
./build.sh

# Build for specific version
./build.sh 20
```

### Run Tests

The SQL Server connection test (`test/connection-test.js`) runs in GitHub
Actions, on GitHub's own runners. Do not run it on the Mac (no Docker or SQL
Server containers there), and not on the XPS: this repo is public, so it never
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

## CI/CD

The GitHub Actions workflow automatically:

1. Builds layers for the runtimes in `versions.json` (20, 22, and 24), on every
   PR to `main`, on pushes to `main` that change the layer files (`package.json`,
   `package-lock.json`, `versions.json`, `Dockerfile` or the workflow itself),
   and when started by hand (see [Run Tests](#run-tests))
2. Tests each layer against SQL Server in CI
3. Publishes to Production AWS account (344349181969) on version tags

### Enable automated update pull requests

In repository **Settings > Actions > General > Workflow permissions**, enable
**Allow GitHub Actions to create and approve pull requests**. If the setting is
locked, an organization administrator must enable it in the organization Actions
policy first. The workflow already requests `contents: write` and
`pull-requests: write`; those token scopes do not override this policy.

After enabling the setting, run **Check for Runtime Updates** manually and verify
that it creates an update PR when changes are available. That PR is opened with
`GITHUB_TOKEN`, so its build and SQL Server test runs start in an
approval-required state: someone with write access must select **Approve
workflows to run** on the PR before they run and before it can merge.

## Package Versions

| Package | Version |
|---------|---------|
| mssql   | ^12.5.0 |
