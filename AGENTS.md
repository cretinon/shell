# AGENTS.md — shell

This file governs this repository and is the base file of every shell project: a project file inherits it by setting `LIB` to the name of its own library. Sections marked **(base)** apply to every library of the fleet; the others describe this repository alone.

## Project Overview (base)

- The foundation of the bash libraries of this fleet: the orchestrator `code/my_warp.sh` and the runtime library `code/lib_shell.sh`.
- Feature libraries live in sibling projects and load on top of it; each keeps its domain code in a library file named after its project and runs it through the same wrapper.
- The orchestrator loads the configuration of the account, sources the base library, loads the installed libraries, then parses the CLI and runs the requested action.
- A library is discovered under the fleet directory as its `code/` library file, with a flat file at the project root kept as the fallback for one not yet migrated.

## Project Layout

| Path | Edit it to... |
|------|---------------|
| `code/my_warp.sh` | change the orchestrator: configuration loading, global defaults, dispatch |
| `code/lib_shell.sh` | change a runtime helper |
| `code/bats/tests.bats` | change the tests |
| `plugins/shell/skills/troubleshoot/` | change the three-step diagnosis |
| `plugins/shell/agents/shell-reviewer.md` | change what the read-only reviewer checks, or its severity table |
| `plugins/shell/rules/code_shell.md` | change the constraint every shell file of the fleet is held to |
| `plugins/shell/rules/code_general_coding_rules.md` | change the rule every code file of the fleet is held to |
| `install/shell.yaml` | change how the plugin is registered on the controller |
| `code/functions.md` | never: it is generated from the doc markers, and a test fails when it drifts |

- Helper families of `code/lib_shell.sh`: runtime (telemetry, logging, validation), data (JSON and YAML, arrays, strings, time), integration (git, HTTP, network), orchestration (option parsing, usage, test harness, terminal UI).

## Prerequisites (base)

- `bash` 5 or later, `jq`, and `yq` v4 as the release asset, never the distribution package that wraps `jq`.
- `bats` with `bats-support`, `bats-assert` and `bats-file`, plus `shellcheck` and `kcov`: the play of the `bats` repository installs all of them on this controller.
- `MY_GIT_DIR` set to the directory that holds the checkouts, and the configuration file of the account present.

## Commands (base)

```shell
./code/my_warp.sh --lib shell -s
./code/my_warp.sh --lib shell -b
./code/my_warp.sh --lib shell -k
./code/my_warp.sh --doc code/functions.md
./code/my_warp.sh --list-libs
```

- Every command goes through the wrapper. Never call `shellcheck`, `bats` or `kcov` directly.
- `-s` lints with ShellCheck, `-b` runs the suite with an optional regex on the test names, `-k` measures coverage, and `--list-libs` names the libraries the host carries.
- `--doc` writes the reference from the doc markers, at the path it is given relative to the directory it runs from: from the root of the library, the target is `code/functions.md`.

## Configuration (base)

- Precedence: the environment, then the configuration file of the library, then the default.
- A library auto-loads and exports its own configuration when a variable is unset.
- Secrets come from the environment or a git-ignored configuration file, never from the code.

| Variable | Read by | Purpose |
|----------|---------|---------|
| `MY_GIT_DIR` | `code/my_warp.sh` | the directory of the checkouts, from which a library is discovered |
| `VERBOSE` | the logging helpers | step-by-step logs |
| `DEBUG` | the logging helpers | trace logs |
| `CURL_TIMEOUT` | the HTTP helpers | the bound of one request; reaching it returns a timeout status and logs the duration |

## External Access

| Component | Reaches | Through |
|-----------|---------|---------|
| the HTTP helpers | any URL the caller gives | `curl`, bounded by the timeout variable |
| the git helpers | the GitHub REST API | the HTTP helpers |
| the plugin of this repository | nothing | no server is declared, and no skill calls an endpoint |

- Nothing runs on the network unless a caller asks for it.

## Testing (base)

- The gate is `-s`, then `-b`, then `-k`, and every exit code must be `0`. It runs before any commit, any pull request and any task completion.
- Add a function and test its nominal path and every error branch; change one and update its tests in the same change; remove one and remove the tests that only covered it.
- Tests never reach a live network: mock the HTTP helper and the external binaries through function overrides or the path. Tests write only to the per-test temporary directory.
- Coverage floor: **80%**, which is the target of the project status in `.codecov.yml`; `-k` itself enforces no threshold and exits `0` whenever the tool ran.
- CI runs the same gate and uploads the coverage report.

| Role | Runs |
|------|------|
| Implementing agent | `-s`, and `-b` with a regex on its own test names only |
| `code_reviewer` | the full gate, `-s` then `-b` then `-k` |

- A repository that ships a linter configuration adds it to its gate: the implementing agent lints the files it changed, the reviewer lints the whole change, and a linter failure is at least a Major finding.

## Code Style (base)

- `code/lib_shell.sh` holds no domain logic: domain code belongs to a feature library.
- Return codes: `0` success, `1` failure, `10` an invalid argument. stdout carries the function result only, and logs go to stderr.
- Group functions under banner comments, one section name centred.
- The doc markers above each function are the source of truth: regenerate the reference after any marker change. Read it before calling, editing or testing a function.
- A comment is not written inside a function, and code is never explained in prose: a markdown file says how to use the thing.
- Lint exemptions are added by the code owner only.
- Temporary files go under the shared temporary directory of the fleet, never inside a repository.

## Git Workflow (base)

- Commit only when asked. Never push.
- Stage only the files of the change. No `git add .`.
- Write a why-focused commit message, and never amend, force-push or rewrite history.
- An `AGENTS.md` is read-only for an agent: it changes only on the owner's explicit instruction.

## Open Issues

- On a host where the `bats` play has not run, three tests fail on the presence of a binary rather than on a regression of the library, and the coverage run cannot start. A preview does not dodge them, since the tool is probed before the dry-run flag is read.
- The coverage floor lives in the CI provider alone: the local run reports the figures and always exits `0` when the tool ran, so a green local gate is not a coverage pass.
- The orchestrator loads the libraries from the directory the account configures, so a checkout outside that directory is invisible to it.
