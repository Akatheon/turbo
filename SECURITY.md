# Security policy

## Reporting a vulnerability

Please report security issues privately, never in a public issue, discussion or pull request:

- **GitHub:** [report a vulnerability](https://github.com/Akatheon/turbo/security/advisories/new) through private
  vulnerability reporting on this repository; or
- **Email:** security@akatheon.com

We aim to acknowledge every report within 24 hours. We will keep you informed while we investigate and fix it, agree
the disclosure date with you, and credit you in the advisory if you wish.

Please include what you found, the version or commit SHA of the action you used, and the steps to reproduce it. Do not
access data that is not yours, and do not run tests that degrade service for others.

## Scope

- The action (`action.yml`, `run.sh`), the release archive it downloads from `dl.akatheon.com` (the `akatheon-ci`
  binary, the recorders and their runtime library), and the certificates and receipts they produce.
- The licence and telemetry calls the action makes to `turbo.akatheon.com`.
- A missed failure (a test the action left out of an `enforce` run that fails in a full-suite run of the same commit
  and environment) is a correctness bug. Report it the same way, with the commit SHA, your workflow and the steps to
  reproduce. On a public open-source repository you may also report it publicly (LICENSE, Section 2A(iii)).

## Supported versions

Security fixes ship in the latest 1.x release, which the `v1` tag follows. Pin a release by its full commit SHA (its
release notes give it) and move to the latest release when a fix is announced.

| Version | Supported |
|---|---|
| 1.4.x (latest) | yes |
| earlier | no: move to the latest release |

## Verifying what you run

- Each release from 1.3.3 on is an immutable GitHub Release with an attestation signed by this repository's release
  workflow; README, "Pinning and verifying a release", gives the commands.
- `run.sh` checks the archive's SHA-256 before running any of it; an archive that does not match never runs, and your
  test command runs as written.
- In an incident, `AKATHEON_TURBO_OFF=1` turns the action off without editing workflows (README, "Use").
