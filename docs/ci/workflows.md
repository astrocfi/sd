# The Workflows

Each repository has one workflow, `.github/workflows/run-tests.yml`, named
"Run Tests".

## When They Run

| Event | `sd` | `sd-regression` |
|---|---|---|
| A pull request is opened or updated | yes | no |
| A push to `main` or to a version branch (`39.99`) | yes | no |
| A push of a tag (`v39.85`) | yes | no |
| A manual run from the Actions tab | yes | yes |
| Weekly, on Monday at 06:00 UTC | yes | no |

A push to a work branch doesn't run anything by itself; the branch is tested
through its pull request. The weekly run of `sd` catches a change in GitHub's
runner images between releases.

`sd-regression`'s workflow runs only by hand. A change to the suite is still
tested on every pull request in `sd` that has a branch of the same name, since
`sd`'s regression job tests against that branch; to test it on its own, start
`sd-regression`'s workflow on the branch (see
[Running a Workflow by Hand](#running-a-workflow-by-hand)).

A newer run for the same pull request, or the same branch, cancels the one in
progress.

## The `sd` Workflow

### Lint

Installs the tools in `scripts/requirements.txt` with Python 3.12 and runs
`scripts/run-all-checks.sh --text`.

### Build

Builds and smoke-tests Sdtty with `scripts/run-all-checks.sh --code`, once for
each makefile in the matrix:

| Runner | Makefile |
|---|---|
| `ubuntu-latest` | `makefile.linux64` |
| `ubuntu-latest` | `makefile.linux64debug` |
| `ubuntu-latest` | `makefile.linuxnostatic64` |
| `macos-latest` | `makefile.mac` |

The Windows builds (MinGW and Visual Studio) are not in the matrix.

### Docs

Installs Texinfo, TeX, and the packages in `docs/requirements.txt`, and runs
`scripts/run-all-checks.sh --docs-build --dev-guide`. It runs on
`ubuntu-24.04` rather than `ubuntu-latest`: the warnings baseline was recorded
with that release's Texinfo (7.1), and a newer Texinfo reports warnings that
are not in it. It uploads two artifacts, kept for 14 days:

- `manuals`: the manuals in every format, from `.build/docs/output`.
- `dev-guide`: this guide as HTML, from `.build/dev-guide/html`.

### Regression Tests

Checks out `sd-regression` with the deploy key, chooses the branch to test
against, and runs `scripts/run-all-checks.sh --regression`. It takes about
fifteen minutes. See [The Regression Suite in CI](regression.md).

### Package (Linux) and Package (Mac)

After the docs job, each runs a package script with the manuals that job built.
The script builds Sdtty and packs it with `sd_calls.dat`, the manuals (every
format but PostScript), `README.md`, `LICENSE`, and a short `README.txt`. It
then runs Sdtty from the unpacked archive, as a caller would. The two scripts
share `scripts/package-lib.sh`.

| Job | Script | Archive | Runs Sdtty |
|---|---|---|---|
| Package (Linux) | `scripts/package-linux.sh` | `sd-<version>-linux-x86_64.tar.gz` | on the runner, and in a `debian:oldstable` container |
| Package (Mac) | `scripts/package-mac.sh` | `sd-<version>-macos-universal.tar.gz` | on the runner, as Apple silicon, and as Intel if the runner has Rosetta |

- **Linux:** a static binary built with `makefile.linux64`. The script checks
  that it doesn't need any shared libraries, so it runs on any x86-64
  distribution.
- **Mac:** a universal binary for Apple silicon and Intel, built with
  `makefile.mac`, for macOS 11 or later. The script checks both architectures,
  the minimum macOS version, and that it needs only libraries that are part of
  macOS. When it can run the Intel half, it also checks that the Intel
  `mkcalls` writes the same `sd_calls.dat`. The binary isn't signed or
  notarized, so a caller who downloads it with a web browser has to clear
  macOS's download flag before running it (see the archive's `README.txt`).

For a release tag (`v39.87`) the archives are named for the tag, and the jobs
fail unless Sdtty reports the same version. Any other run names them for
Sdtty's version and the commit (`sd-39.87-1a2b3c4-linux-x86_64.tar.gz`). They
are uploaded as the artifacts `release-linux-x86_64` and
`release-macos-universal`, kept for 14 days, so they can be downloaded from any
run, including a pull request's.

To build an archive locally, build the manuals and then run the package script
for the system you're on:

```bash
scripts/build-docs.sh
scripts/package-linux.sh --test-image debian:oldstable
```

### Release

Runs only for a release tag, or for a test (see
[Testing the Release Job](#testing-the-release-job)), and only after every other
job has passed. It downloads the `release-*` artifacts, writes `SHA256SUMS`, and
attaches them all to a **draft** GitHub Release for the tag, titled "Sd 39.87".
A maintainer then writes the release notes and publishes it. The job never
publishes a Release, and it is the only job with permission to write to the
repository.

If a draft Release for the tag already exists, the job replaces its archives. If
the Release is already published, the job fails rather than change it.

A tag that starts with `v` but isn't a release tag (`v39.87-rc1`) is tested and
packaged, but doesn't get a Release.

## Testing the Release Job

The package job runs on every pull request, so its archive can be downloaded
from the pull request's checks (the run's Summary page, under Artifacts) and
tried. To try the release job too, without making a release, use either:

- **A label:** add the label `test-release` to a pull request from a branch in
  this repository, then push to the branch, or close and reopen the pull
  request. Adding the label alone doesn't start a run.
- **A manual run** with `test_release` set (see
  [Running a Workflow by Hand](#running-a-workflow-by-hand)). GitHub offers a
  manual run only for a workflow that is on the default branch.

The release job then makes a draft Release named
`test-<branch>-<run number>`, aimed at the branch's last commit. A draft is
visible only to people with write access, and GitHub creates its tag only when
it is published, so nothing public appears; the job fails if a tag was created
all the same. Look it over on the Releases page, then delete it:

```bash
gh release delete test-39.99-menu-fix-123 --repo astrocfi/sd --yes
```

Don't publish a test Release: that would create its tag.

## The `sd-regression` Workflow

It has two jobs:

- **Lint** runs PyMarkdown over this repository's Markdown, ShellCheck over
  its scripts, and actionlint over its workflow.
- **Regression tests** checks out the public `sd` repository (no key is
  needed), chooses the `sd` branch to test, and runs the suite, all with
  `sd`'s scripts. This repository
  is private, so the job sets `REGRESSION_SHOW_DIFFS` and its log shows the
  differences for each failing test.

## Running a Workflow by Hand

On the Actions tab, choose "Run Tests" and "Run workflow", and pick the branch.
Each workflow takes an optional input, the ref of the other repository to test
against, and `sd`'s also takes `test_release`:

| Repository | Input | Default |
|---|---|---|
| `sd` | `regression_ref` | the `sd-regression` branch with the same name, else `main` |
| `sd` | `test_release` | off; on makes a test draft Release (see [Testing the Release Job](#testing-the-release-job)) |
| `sd-regression` | `sd_ref` | the `sd` branch with the same name, else `main` |

The same run from the command line:

```bash
gh workflow run run-tests.yml --repo astrocfi/sd --ref 39.99 -f regression_ref=39.99-menu-fix
```

## Action Versions

Each action is pinned to a major version (`actions/checkout@v5`). Dependabot
(`.github/dependabot.yml`) opens a pull request each week when a new major
version is released. Its pull requests don't receive Actions secrets, so the
regression job skips them.
