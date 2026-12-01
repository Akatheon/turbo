# Akatheon Turbo

Runs only the tests a pull request can affect, with cryptographically signed receipts of what ran, what was skipped
and why.

Start in **shadow** mode: your full suite still runs, and the job summary shows what Akatheon Turbo would have skipped
and whether skipping it would have missed a failure. Switch a job to **enforce** when you trust what you see.

## Use

```yaml
name: tests
on:
  push:
    branches: [main]
  pull_request:

jobs:
  certificates:            # keeps the certificates of main current
    if: github.event_name == 'push'
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v4
      # ... install your project as you do today ...
      - uses: akatheon/turbo@v1
        with:
          mode: refresh
          command: python -m pytest -n 4 tests
          license-key: ${{ secrets.AKATHEON_CI_TOKEN }}   # private repositories only

  tests:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v4
      # ... install your project as you do today ...
      - uses: akatheon/turbo@v1
        with:
          mode: shadow       # then: enforce
          command: python -m pytest -n 4 tests
          license-key: ${{ secrets.AKATHEON_CI_TOKEN }}   # private repositories only
```

The first `refresh` on main records certificates for every test; later ones update only what each merge touched.
Upgrading from 1.2: certificates an earlier Turbo recorded are not read. Pull requests run the full suite, and say so,
until main's next `refresh` records every test again (once).
Recording sets up your session, package and module fixtures once per recording process, so a fixture that builds a
wheel or starts a server runs once per process, not once per test. When your command uses `-n` (pytest-xdist), your
conftest's guards for parallel workers still hold. A test that cannot be recorded alongside others is recorded again on
its own.
Certificates live in GitHub's Actions cache. A pull request whose base has none (GitHub evicts cache entries unused
for 7 days) runs the full suite and says so.

## Inputs

| input | default | |
|---|---|---|
| `mode` | `shadow` | `shadow`, `enforce`, `record`, `refresh` or `plan` (below) |
| `command` | (required) | your test command, as you run it today |
| `file-mode` | | `record` and `refresh`: test files to record whole, in one process, one per line (rarely needed: shared fixtures are set up once already) |
| `certs-dir` | `.akatheon-ci` | where certificates live on the runner |
| `base` | | override the revision the certificates describe |
| `signing-key` | | a private signing seed (64 hex characters) from a secret, to sign receipts with your own key |
| `license-key` | | your Akatheon Turbo key, from a secret; public repositories need none |
| `telemetry` | `on` | with a key: the run's numeric summary goes to Akatheon (below); `off` sends nothing (Enterprise keys; with Team and Growth keys it stays on) |
| `job-key` | | in a matrix workflow, `${{ toJSON(matrix) }}`, so each matrix job's summary counts once |
| `backstop` | `none` | `merge-queue`: on the merge queue's run (`merge_group`), every test runs, as the last check before a merge; pull requests still run the selection |
| `shards` | | `plan`: how many shard jobs the suite runs in today (default: pytest-split's `--splits N` or pytest-shard's `--num-shards N` in the command) |
| `one-job-max` | | `plan`: one job runs the selection when it holds at most this many tests (default: when it fits one shard's share, by pytest-split's `.test_durations` where you keep them, else by count) |

Outputs: `selected`, `known` (tests with certificates) and `receipt` (the signed receipt's path); with `plan`, also
`matrix`, `fits-one-job`, `skip` and `basis`.

## Sharded jobs: `plan`

A suite split across shard jobs (pytest-split, pytest-shard) can ask Turbo first how many jobs a pull request needs. The
plan job installs nothing and runs no test. It answers with one job when the selection fits one shard's share, every
shard otherwise (and on every path where it cannot tell), and `skip: true` when nothing is selected and the change
touches no test file, conftest or pytest setting.

```yaml
jobs:
  plan:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-24.04
    outputs:
      matrix: ${{ steps.plan.outputs.matrix }}
      skip: ${{ steps.plan.outputs.skip }}
    steps:
      - uses: actions/checkout@v4
      - id: plan
        uses: akatheon/turbo@v1
        with:
          mode: plan
          command: python -m pytest --splits 4 --group 1 tests
          license-key: ${{ secrets.AKATHEON_CI_TOKEN }}   # private repositories only

  tests:
    needs: plan
    if: needs.plan.outputs.skip != 'true'
    strategy:
      matrix: ${{ fromJSON(needs.plan.outputs.matrix) }}
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v4
      # ... install your project as you do today ...
      - uses: akatheon/turbo@v1
        with:
          mode: enforce
          command: python -m pytest --splits ${{ matrix.splits }} --group ${{ matrix.group }} tests
          job-key: ${{ toJSON(matrix) }}
          license-key: ${{ secrets.AKATHEON_CI_TOKEN }}

  tests-done:        # make this the required status check: the shard jobs' names change with the plan
    needs: [plan, tests]
    if: always() && github.event_name == 'pull_request'
    runs-on: ubuntu-24.04
    steps:
      - run: |
          test "${{ needs.plan.result }}" = success
          test "${{ needs.tests.result }}" = success || test "${{ needs.tests.result }}" = skipped
```

A branch rule that requires each shard job by name ("tests (1)", "tests (2)", ...) waits forever for shards the plan
did not run. Require one job that needs them all, as `tests-done` above.

## What it selects, and the switches

Turbo runs the tests whose recorded inputs a change can reach: the code each test ran, the files it read, the folders
it listed and the files it looked for and did not find. Since 1.3.1 a change to module-level code, an import of the
standard library or of an installed package, a comment, or the manifest of a project your tests don't install narrows to
the tests it can reach. To turn these narrowings off, set `AKATHEON_CI_N131: none` in the step's `env`; to turn one
rule off, `AKATHEON_CI_N131_<RULE>: 0` (rules: `imports`, `consts`, `methods`, `pyproject`, `comments`, `siblings`,
`overloads`, `writers`, `scoped`).

## Requirements

- Linux x86_64 runners (checked on Ubuntu 22.04 and 24.04).
- pytest, with Python 3.12 or later in the test environment; or Vitest or Jest (checked on Node 22).
- `actions/checkout`'s default one-commit checkout is enough: the action fetches the commit its certificates describe
  from `origin`, and runs the full suite (saying so in the summary) if it cannot.

## Licence keys

- **Public repositories:** free, in every mode, with no key. Public means GitHub says so: without a valid key, the
  action asks GitHub's API about the repository before the tests (with the job's own token), and if GitHub cannot be
  reached the run counts as private.
- **Private repositories:** a key from [turbo.akatheon.com](https://turbo.akatheon.com), stored as the secret
  `AKATHEON_CI_TOKEN`. A trial key runs `shadow`, `record` and `refresh` (a trial's `enforce` runs as `shadow`); Team,
  Growth and Enterprise keys run everything. An upgrade or a renewal takes effect without changing the secret.
- **Without a valid key** (none, expired, another organization's, or a subscription that ended), every test runs and the
  job summary says why. The job's result is always your tests' result: Turbo never fails a build over its licence.

## What it downloads and what it sends

The action downloads one release archive from `dl.akatheon.com`, pinned by SHA-256 in `run.sh`, and refuses to run
anything that does not match. Zero source code, secrets, test names, or logs ever leave your runner (optional numeric
receipt summary can be disabled with `telemetry: off`). Certificates stay in your repository's Actions cache, and
receipts on the runner and in your job's summary.

With a valid key, and unless `telemetry` is `off`, the action makes two calls to `turbo.akatheon.com`, each authenticated
with that key (Akatheon's own credential), limited to 5 seconds and never able to fail the job. Before the tests, it checks the subscription. After them, it sends the run's
numeric summary:
- test counts and seconds;
- the commit and the receipt's SHA-256 and signature;
- GitHub's numeric repository ID, run ID and pull request number, and a hash of the job's name (and of `job-key`);
- the same numbers in a canonical form, signed with the receipt's key, so they can be checked without the receipt.

Without a key, nothing is sent to Akatheon. Model API keys (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`,
`GOOGLE_API_KEY`, `AZURE_API_KEY`), the licence key and the signing key are removed from the test processes it starts,
so a run never bills a model.

## See it run

Public forks with Akatheon Turbo beside their full suites, each with demo pull requests:
[akatheon-labs/fastapi](https://github.com/akatheon-labs/fastapi) and
[akatheon-labs/pydantic-ai](https://github.com/akatheon-labs/pydantic-ai).

## Licence

Proprietary: see [LICENSE](LICENSE). You may run it in your CI during an authorized evaluation, on Akatheon's free
tier for open-source projects, or with a paid subscription. Patent pending.

Copyright (c) 2026 Beaverise Inc. ("Akatheon").
