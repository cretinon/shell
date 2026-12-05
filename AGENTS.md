# AGENTS.md — shell

> Base file of every shell project. A project file inherits it with `LIB="<name>"`. Sections marked **(base)** apply to every library. The other sections describe `shell` itself.

## Project Overview

- `shell` is the foundation of the bash libraries: the orchestrator `code/my_warp.sh` and the runtime library `code/lib_shell.sh`.
- Feature libraries (`mcp`, `storm`, `tofu`...) live in sibling projects and load on top of it.
- `code/my_warp.sh`:
  1. loads `${HOME}/conf/my_warp.conf`
  2. sources `code/lib_shell.sh`
  3. loads the installed libraries
  4. parses the CLI and runs the requested action
- A library is discovered when `${MY_GIT_DIR}/<lib>/code/lib_<lib>.sh` exists, the flat `${MY_GIT_DIR}/<lib>/lib_<lib>.sh` staying the fallback for a library not yet migrated (`_lib_file`).

## Project Layout

| Path | Edit it to... |
|------|---------------|
| `code/my_warp.sh` | change the orchestrator: conf loading, global defaults |
| `code/lib_shell.sh` | change a runtime helper |
| `code/bats/tests.bats` | change the tests |
| `plugins/shell/` | change the ECA plugin: its skill and its manifest |
| `install/shell.yaml` | change how the plugin is registered on the controller |
| `README.md` | document installation and usage for users |

- Generated, never edited by hand: `code/functions.md`.
- Helper families of `code/lib_shell.sh`:
  - runtime: telemetry, logging, validation
  - data: JSON/YAML, arrays, strings, time
  - integration: git and GitHub, HTTP, network
  - orchestration: option parsing, usage, test harness, TUI
- `code/functions.md` lists every function.

## Invariants

- **Library-agnostic**: `code/lib_shell.sh` holds no domain logic. Domain code belongs to a feature library.
- **AGENTS.md is read-only for agents**: agents never modify an `AGENTS.md` file unless the user explicitly asks.

## Prerequisites (base)

- `bash` 5 or later, `jq`, `yq` v4
- `bats` with `bats-support`, `bats-assert`, `bats-file`: `bats/install/bats.yaml`
- `shellcheck`, `kcov`
- `MY_GIT_DIR` set, `${HOME}/conf/my_warp.conf` present
- This controller carries `yq` v4 and `kcov` because `bats/install/bats.yaml` installs them: see the prerequisite under Testing.

## Configuration (base)

- Precedence: environment > `<LIB>/conf/<LIB>.conf` > default.
- A library auto-loads and exports its own conf when a variable is unset.
- Secrets come from the environment or a git-ignored conf, never from the code.

Runtime variables:

| Variable | Default | Purpose |
|----------|---------|---------|
| `MY_GIT_DIR` | from conf | Base directory of the repositories |
| `VERBOSE` | `false` | Step-by-step logs |
| `DEBUG` | `false` | Trace logs |
| `YUBIKEY` | from conf | A YubiKey is available |
| `CURL_TIMEOUT` | `10` | Bound of every `_curl` request, in seconds |

- `CURL_TIMEOUT`: a request that reaches it fails with return code `28` and logs `CURL_TIMEOUT: timeout after <n>s` (`code/lib_shell.sh:2684`).

## External Access

| Component | Reaches | Through |
|-----------|---------|---------|
| `_curl` | any URL the caller gives | `curl` |
| `_git_issue_*`, `_git_issue_count` | GitHub REST API | `_curl` |

- Nothing runs on the network unless a caller asks for it.

## Commands (base)

Every command goes through the wrapper. Never call `shellcheck`, `bats` or `kcov` directly.

```shell
${MY_GIT_DIR}/shell/code/my_warp.sh --lib <LIB> <action> [args]
```

| Option | Action |
|--------|--------|
| `-s` | Lint with ShellCheck |
| `-b [regex]` | BATS suite, optionally filtered on `@test` names |
| `-k` | Coverage with kcov |
| `--doc code/functions.md` | Regenerate the function reference |
| `--list-libs` | List the installed libraries |
| `-h` | Help |

## Documentation (base)

- The doc markers above each function of `code/lib_<LIB>.sh` are the source of truth.
- After any marker change, run `--doc code/functions.md` and commit the result. A test of the suite fails when the committed file drifts.
- `--doc` writes the path it is given, relative to the directory you run it from: from the root of the library, the target is `code/functions.md`.
- Read `code/functions.md` before calling, editing or testing a function.
- `README.md` explains how to use the library, not how the code works.

## Testing (base)

- Add a function → test its nominal path and every error branch.
- Change a function → update its tests in the same change.
- Remove a function → remove the tests that only covered it.
- Tests never reach a live network: mock `_curl` and external binaries through function overrides or `PATH`.
- Tests write only to `$BATS_TEST_TMPDIR`.
- Coverage minimum: **80%**, the `target` of the Codecov project status in `.codecov.yml`; `-k` enforces no threshold and exits `0` whenever `kcov` ran (`_kcov`).

| Role | Runs |
|------|------|
| Implementing agent | `-s`, and `-b '<regex>'` on its own tests only |
| `code_reviewer` | Full gate: `-s` → `-b` → `-k`, every exit code `0` |

- The full gate runs before any commit, PR or task completion.
- A repository that ships `.ansible-lint` or `.yamllint` adds them to its gate: the implementing agent lints the files it changed, the `code_reviewer` lints the whole change. A linter failure is at least a **Major** finding.
- CI (CircleCI) runs the same gate and uploads coverage to Codecov.

Prerequisite of this controller: `yq` v4.42.1 and `kcov` (`43+dfsg-1+b4`) are installed by `bats/install/bats.yaml`, which removes Debian's `yq` (a `jq` wrapper) first. With that play applied the gate is complete here: `-s` exits `0`, `-b` reports 592 tests of which 592 pass, and `-k` exits `0` with `my_warp.sh 100.00%` and `lib_shell.sh 96.45%`.

- On a machine where that play has not run, `-b` still fails its three binary-presence tests: `_json_2_yaml` and `_yaml_2_json` answer `yq not found`, `_kcov` answers `kcov not found`, and `-k` cannot start.
- Those three fail on the presence of a binary, not on a regression of the library: `--dry-run` does not dodge them since `_kcov` tests `_installed "kcov"` before it looks at `DRY_RUN`.
- The CircleCI pipeline installs `kcov` (`install-kcov`) and the bats packages (`install-bats`) but only *probes* `yq` (`circleci-image-result`): it installs nothing for `yq`, so the two conversion tests pass there only on an image that ships `yq` v4 already. The play of the `bats` repository is what provides it here.
- The 80% floor is Codecov's alone: `-k` exits `0` with the figures above, whatever that score is, and Codecov scores the report the CI `run-kcov` step uploads against the `target` of `.codecov.yml`.

## Git Workflow (base)

- Commit only when asked. Never push.
- Stage only the files of the change. No `git add .`.
- Write a why-focused commit message.
- Never amend, force-push or rewrite history.

## Code Style (base)

- Conventions: `${MY_GIT_DIR}/agents/rules/05_code_shell.md` (naming, doc markers, validation, telemetry, return codes).
- Return codes: `0` success, `1` failure, `10` (`ERROR_ARGV`) invalid argument.
- stdout carries the function result only. Logs go to stderr.
- Group functions under banner comments: `#` lines spanning the terminal width, section name centred.
- Lint exemptions (`# no _shellcheck`) are added by the code owner only.
- Temp files go under `/tmp/ECA` (`mkdir -p /tmp/ECA` first), never inside a repository.

## Open Issues

See the open issues of the repository on GitHub.
