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
Upgrading from 1.3.2 or 1.3.3: pull requests keep using the certificates already saved, and main's next `refresh`
records every test again once, saying so (1.4 adds what each test needs from its environment), then updates only what
each merge touched. Upgrading from 1.3.1 or 1.2: certificates an earlier Turbo recorded are not read. Pull requests run
the full suite, and say so, until main's next `refresh` records every test again (once). Since 1.3.2 the cache key
names the suite, so entries an earlier Turbo saved are never restored; GitHub evicts them after 7 days unused.
Recording sets up your session, package and module fixtures once per recording process, so a fixture that builds a
wheel or starts a server runs once per process, not once per test. When your command uses `-n` (pytest-xdist), your
conftest's guards for parallel workers still hold. A test that cannot be recorded alongside others is recorded again on
its own.
Certificates live in GitHub's Actions cache, one set per suite: the certificates folder, the runner's OS and
architecture, the `suite` input and your test command's own arguments name it, leaving out the options that only split
or parallelise a run (`--splits`, `--group`, `--num-shards`, `--shard-id`, `-n`, `--dist`). So the refresh, the plan and
every shard of one suite share certificates, and a second suite in the same repository keeps its own. A pull request
whose base has none (GitHub evicts cache entries unused for 7 days) runs the full suite and says so. A `certs.json`
committed in the repository is never read.

In a matrix of Python versions, give each version its own `suite` (for example `suite: py${{ matrix.python }}`) in its
refresh and its test jobs. Certificates recorded under one Python version select nothing under another: every test
runs, and the summary says so. Recording needs Python 3.12 or later, so a lane on 3.10 or 3.11 always runs every test.

## Inputs

| input | default | |
|---|---|---|
| `mode` | `shadow` | `shadow`, `enforce`, `record`, `refresh` or `plan` (below) |
| `command` | (required) | your test command, as you run it today |
| `file-mode` | | `record` and `refresh`: test files to record whole, in one process, one per line (rarely needed: shared fixtures are set up once already) |
| `certs-dir` | `.akatheon-ci` | where certificates live on the runner |
| `suite` | | a name for this suite's certificates, the same in its refresh, plan and test jobs: one per Python version in a matrix, or one per suite when a repository has several |
| `base` | | override the revision the certificates describe |
| `signing-key` | | a private signing seed (64 hex characters) from a secret, to sign receipts with your own key; with `refresh` or `record` it also signs the certificates |
| `public-key` | | the public key of your `signing-key` (64 hex characters; the refresh job's summary shows it): certificates it did not sign, or that changed after, are not read and every test runs. It is not a secret, so pull requests from forks check it too |
| `license-key` | | your Akatheon Turbo key, from a secret; public repositories need none |
| `telemetry` | `on` | with a key: the run's numeric summary goes to Akatheon (below); `off` sends nothing (Enterprise keys; with Team and Growth keys it stays on) |
| `job-key` | | in a matrix workflow, `${{ toJSON(matrix) }}`, so each matrix job's summary counts once |
| `backstop` | `none` | `merge-queue`: on the merge queue's run (`merge_group`), every test runs, as the last check before a merge; pull requests still run the selection |
| `shards` | | `plan`: how many shard jobs the suite runs in today (default: pytest-split's `--splits N` or pytest-shard's `--num-shards N` in the command) |
| `one-job-max` | | `plan`: one job runs the selection when it holds at most this many tests (default: when it fits one shard's share, by pytest-split's `.test_durations` where you keep them, else by count) |
| `bins` | | sharded test jobs: the plan's `bins` output; each job runs its bin of the selection, by file, and a job that cannot select runs every test, unsplit (default: pytest-split's groups) |
| `bin` | | sharded test jobs with `bins`: this job's bin, `${{ matrix.bin }}` (default: the command's `--group` less one) |
| `setup-seconds` | `90` | `plan`: the seconds a test job spends before its first test (checkout, install); the plan picks the number of jobs billed the fewest runner minutes that ends no later than today |
| `runner-rate` | | `plan`: the price of one billed runner minute, to show the plan's estimate in money in the summary |
| `always-run` | | test files or test IDs, one per line, that run on every pull request (`*` and `**` as in paths) |
| `always-run-touching` | | file patterns, one per line (`auth/**`): every test that read, loaded or ran a matching file runs on every pull request |
| `full-suite-on` | `codeowners` | what else runs every test: `codeowners` (a change to CODEOWNERS), file patterns one per line, or `none`. A change to the running workflow or a dependency manifest always runs every test |
| `test-removal` | `report` | `report`: the receipt lists the tests a change removes; `fail`: the job also fails when a change removes tests |

Outputs: `selected`, `known` (tests with certificates) and `receipt` (the signed receipt's path); with `plan`, also
`matrix`, `bins`, `fits-one-job`, `skip`, `basis`, `jobs` (how many test jobs the matrix starts) and `billed-minutes`
(the runner minutes the plan and its jobs are estimated to bill, where test times are known).

## Your team's rules

Rules you set beside what a change selects. They only ever add tests.
- `always-run`: tests that run on every pull request, such as a smoke or contract test.
- `always-run-touching`: an area you want covered on every pull request (`auth/**`, `billing/**`): every test that read,
  loaded or ran a file there runs.
- `full-suite-on`: by default a change to CODEOWNERS (in any of its three places) runs every test; list file patterns to
  add your own, or `none`.
- The receipt and the job summary say how many tests each rule added. They also list the tests a change removes (a
  deleted test file's tests, and tests pytest no longer collects from a file it still collects); with
  `test-removal: fail` the job fails when there are any.

## Sharded jobs: `plan`

A suite split across shard jobs (pytest-split, pytest-shard) can ask Turbo first how many jobs a pull request needs. The
plan job installs nothing and runs no test. It answers with one job when the selection fits one shard's share, every
shard otherwise (and on every path where it cannot tell), and `skip: true` when nothing is selected, every collected
test has a certificate, and the change touches no test file, conftest or pytest setting. Without pytest-split's
`.test_durations` it sizes by the test times the certificates recorded. The plan's certificates do not depend on the
Python version, so it can run before `actions/setup-python`; in a Python matrix, give it the same `suite` as the lane
whose shards it sizes.

When the selection does not fit one job, the plan packs its test files, longest first by the recorded durations, and
chooses the number of jobs by what the runner bills: each job is billed by the started minute and pays its setup
(`setup-seconds`) again. It takes the number of jobs billed the fewest minutes whose longest job ends no later than one
shard does today (never more jobs than shards; a tie goes to fewer jobs), and gives the packing as `bins`. The summary
shows the estimate against every shard today. Pass it to every test job with that job's `bin`: each job runs the selected tests of its own
files, and pytest-split's options are taken out of its command. A test file the plan did not see (new in the pull
request) has its bin by a hash of its path, the same in every job. A job that cannot select (no certificates, a
refusal) runs every test, unsplit, so no test is left to a job that did not run it. Without `bins` the jobs keep
pytest-split's groups as before. `AKCI_14_BINS=0` on the plan job turns the packing off. A packing of many files
travels compressed (the file map's JSON, zlib, base64), and one too long for a single environment variable even then
(over 120,000 bytes; Linux refuses one over 131,072) keeps pytest-split's groups, and the plan's `basis` says so.

```yaml
jobs:
  plan:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-24.04
    outputs:
      matrix: ${{ steps.plan.outputs.matrix }}
      bins: ${{ steps.plan.outputs.bins }}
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
          bins: ${{ needs.plan.outputs.bins }}
          bin: ${{ matrix.bin }}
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

A shard job that cannot run the selection while others may (no certificates in that job, a failed fetch of their
commit) runs every test, without its split, and says so: another shard's share of the selection is not its share of
the whole suite, so a selected test could otherwise run in neither.

## What it selects, and the strict switch

Turbo runs the tests whose recorded inputs a change can reach: the executed code structure, configuration files, data
fixtures, environment keys, and child processes each test depends on. A test none of whose inputs a change reaches is
skipped; when Turbo cannot tell, the test runs.

For diagnostics, set `AKATHEON_STRICT_MODE: 1` in the step's `env`: every narrowing is turned off and each test file with
a selected test runs whole, so a run never selects fewer tests than the default.

## Compatibility

- **Self-Serve GA Today:** pytest on Python 3.12 or later, and Vitest or Jest on Node 22 or later, on Linux x86_64
  GitHub Actions runners (checked on Ubuntu 22.04 and 24.04). A lane on Python 3.10 or 3.11 runs every test, safely.
- **Guided Design-Partner Preview (CLI):** Playwright, Rust, Go, Ruby RSpec, CircleCI, Buildkite, and Mobile CI
  Gatekeeper, with Akatheon's help ([turbo.akatheon.com](https://turbo.akatheon.com)).
- `actions/checkout`'s default one-commit checkout is enough: the action fetches the commit its certificates describe
  from `origin`, and runs the full suite (saying so in the summary) if it cannot.
- A pytest config in a subfolder (for example `backend/pytest.ini`, with the command run from the repository root):
  name it in the command, as in `python -m pytest --rootdir=. -c backend/pytest.ini backend/tests`. Without that, Turbo
  records no certificates for that layout and the `refresh` step fails, saying so.
- Vitest: add Vitest's coverage package at your Vitest version (`npm install --save-dev @vitest/coverage-v8@<your vitest
  version>`). Turbo records what each test file runs through it; without it, every test file runs on every pull request
  and the summary says so. Jest needs nothing more.
- Self-hosted runners: the action restores and saves certificates with `actions/cache` v5, which runs on Node 24 and
  needs GitHub Actions runner 2.327.1 or later. GitHub-hosted runners already qualify.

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

The action downloads one release archive from `dl.akatheon.com`, pinned by SHA-256 in `run.sh`, and runs nothing that
does not match. When the archive cannot be downloaded or does not match, none of it runs: your test command runs as
written, every test, and the job summary says why. Akatheon never blocks a build. To keep even that download inside your
network, mirror the archive and set `AKATHEON_TURBO_URL` to it in the step's `env`; the SHA-256 check still applies.
Zero source code, secrets, test names, or logs ever leave your runner (optional numeric
receipt summary can be disabled with `telemetry: off`). Certificates stay in your repository's Actions cache, and
receipts on the runner and in your job's summary.

The licence key is checked on the runner, against Akatheon's public key, with no network call. With a valid key, and
unless `telemetry` is `off`, the action makes two calls to `turbo.akatheon.com`, each authenticated with that key
(Akatheon's own credential), limited to 5 seconds and never able to fail the job. Before the tests, it asks about the
subscription without waiting for the answer: the tests start when they are ready, and an answer that comes later applies
at the end of the run (a cancellation) or on the next run (an upgrade). After the tests, it sends the run's numeric
summary:
- test counts and seconds;
- the commit and the receipt's SHA-256 and signature;
- GitHub's numeric repository ID, run ID and pull request number, and a hash of the job's name (and of `job-key`);
- the same numbers in a canonical form, signed with the receipt's key, so they can be checked without the receipt.

Without a key, or with `telemetry: off`, nothing is sent to Akatheon. Model API keys (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`,
`GOOGLE_API_KEY`, `AZURE_API_KEY`), the licence key and the signing key are removed from the test processes it starts,
so a run never bills a model. Since 1.3.2 the licence key, the signing key and the job's GitHub token are also out of
every process environment a test can read, its parents' included, and since 1.3.3 the receipt key is held in memory
only, never written to disk, and no request to Akatheon is in flight while tests run. Turbo refuses to run on `pull_request_target` when
the checkout is not the base commit: that event runs with your repository's secrets and cache, so a pull request's own
code must not run there. Use `pull_request`.

## Pinning and verifying a release

From 1.3.3 on, each release is a GitHub Release, immutable once published: its tag and its assets can never change, and
GitHub attests them. For a reference that can never move, pin the release's full commit SHA, which its release notes
give:

```yaml
      - uses: akatheon/turbo@<the release's 40-character commit SHA> # v1.4.0
```

`v1` moves to each 1.x release. Each release also carries the archive `run.sh` downloads, its `SHA256SUMS`, and a
statement, signed by this repository's release workflow, that this archive (built by Akatheon) is the release's
(`*.intoto.jsonl`). To check an archive you downloaded:

```sh
gh release verify-asset v1.4.0 akatheon-turbo-1.4.0-linux-x86_64.tar.gz --repo Akatheon/turbo
gh attestation verify akatheon-turbo-1.4.0-linux-x86_64.tar.gz --repo Akatheon/turbo \
  --predicate-type https://akatheon.com/attestations/turbo-release/v1
```

## See it run

Public forks with Akatheon Turbo beside their full suites, each with demo pull requests:
[akatheon-labs/fastapi](https://github.com/akatheon-labs/fastapi) and
[akatheon-labs/transformers](https://github.com/akatheon-labs/transformers).

## Licence

Proprietary: see [LICENSE](LICENSE). You may run it in your CI during an authorized evaluation, on Akatheon's free
tier for open-source projects, or with a paid subscription. Patent pending.

Copyright (c) 2026 Beaverise Inc. ("Akatheon").
