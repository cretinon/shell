# shell

Bash library and orchestration system: reusable shell functions (logging, validation, arrays, YAML/JSON, network, time, telemetry, test harness) plus the `my_warp.sh` orchestrator, the single entry point used to call functions and libraries across projects.

It exists so the bash projects of this fleet share one tested runtime instead of copying helpers.
It is for the authors and agents of those projects: each one keeps its domain code in a feature library that loads on top of this base, and runs it through `my_warp.sh`.

## Table of contents

* [Main files](#main-files)
* [Prerequisites](#prerequisites)
* [Setup](#setup)
* [Runtime variables](#runtime-variables)
* [Usage](#usage)
* [Testing & quality](#testing--quality)
* [Documentation](#documentation)
* [Troubleshooting](#troubleshooting)
* [License](#license)

## Main files

* `my_warp.sh` — orchestrator entry point. Loads the conf, sources the libraries, dispatches the requested action.
* `lib_shell.sh` — core runtime and utilities (telemetry, logger, validation, arrays, YAML/JSON, strings, git, network, time, test harness, CLI dispatcher).
* `functions.md` — auto-generated API reference (see [Documentation](#documentation)).
* `bats/tests.bats` — BATS test suite of this library.
* [AGENTS.md](AGENTS.md) — contributor and agent rules (sync requirements, quality gate, git and coding conventions).
* `.circleci/config.yml` — CI pipeline running the quality gate.
* Domain feature libraries live in separate projects (`mcp`, `storm`, `tempo_shell`, ...) and are loaded on top of this base.

## Prerequisites

* `git`, `bash` and `getopt` (util-linux) to run the orchestrator.
* `jq` for the JSON helpers and the coverage summary.
* `shellcheck` for `-s`.
* `bats` with `bats-support`, `bats-assert` and `bats-file` for `-b`.
* `kcov` for `-k`.
* The tools used by the feature libraries you load.
* Optional: a `CODECOV_TOKEN` to upload the coverage report.

On Debian/Ubuntu:

```shell
sudo apt install -y git bash util-linux jq shellcheck bats bats-support bats-assert bats-file kcov
```

## Setup

1. Clone this repository into `${HOME}/git`, because the orchestrator loads the libraries from `MY_GIT_DIR`:

```shell
mkdir -p "${HOME}/git"
git clone https://github.com/cretinon/shell.git "${HOME}/git/shell"
```

2. Clone the feature libraries you need the same way, from their own remote, side by side under `${HOME}/git`, for example `storm` and `mcp`.

3. Make `MY_GIT_DIR` available in your shell, so the examples below can be typed as is:

```shell
export MY_GIT_DIR="${HOME}/git"
```

4. Create `${HOME}/conf/my_warp.conf` (create `${HOME}/conf` first if needed) with this content:

```shell
# ${HOME}/conf/my_warp.conf
YUBIKEY=false
MY_GIT_DIR="${HOME}/git"
```

## Runtime variables

`my_warp.sh` sources `${HOME}/conf/my_warp.conf` over the variables already exported in your shell: the conf file wins when both set the same variable.
The script then force-sets `VERBOSE`, `DEBUG`, `SYSLOG`, `DRY_RUN`, `DEFAULT`, `FORCE` and `FUNC_LIST`, so those always come from the script whatever the conf file or the environment says: a line for them in the conf never takes effect, and their switch is the way to change them.

Settable in the conf:

* `MY_GIT_DIR` (string, required): base directory of the local Git repositories.
* `YUBIKEY` (boolean): cryptographic hardware (YubiKey) availability.
* `CURL_TIMEOUT` (integer, default `10`): bound of every `_curl` request, in seconds; a request that reaches it fails with return code `28`.

Set by the script, changed with its switch:

* `VERBOSE` (boolean, `-v` / `--verbose`): verbose step-by-step logs.
* `DEBUG` (boolean, `-d` / `--debug`): execution trace logs and internal shell diagnostics.
* `DRY_RUN` (boolean, `--dry-run`): make `-k` skip the real coverage run.
* `DEFAULT` (boolean, `--default`): answer every prompt with its default value.
* `FORCE` (boolean, `--force`): force the action instead of asking.
* `SYSLOG` and `FUNC_LIST`: set by the wrapper at startup, with no switch.

## Usage

The orchestrator wrapper is the only entry point. Never call `lib_shell.sh`, `bats`, `shellcheck` or `kcov` directly.

```shell
# Display help
${MY_GIT_DIR}/shell/my_warp.sh -h

# List installed libraries
${MY_GIT_DIR}/shell/my_warp.sh --list-libs
```

Sample output of `--list-libs` (your installed libraries will differ):

```text
ansible docker linux_ha mcp shell storm tempo_shell tofu
```

```shell
# Call a command of a library: the library after --lib, its command next
${MY_GIT_DIR}/shell/my_warp.sh --lib shell hello_world
```

`hello_world` prints `Hello world` and exercises every logger level.

## Testing & quality

The gate runs `-s`, then `-b`, then `-k`: lint, tests, coverage, and every step must exit `0`.
Coverage minimum is 80%.
An implementing agent runs `-s` and `-b` on its own tests; the full gate runs before any commit or PR, and CI runs the same gate.
A feature library takes the same three actions, with its own name after `--lib`.

```shell
# Lint the base library
${MY_GIT_DIR}/shell/my_warp.sh --lib shell -s

# Run the BATS suite of the base library
${MY_GIT_DIR}/shell/my_warp.sh --lib shell -b

# Measure the coverage of the base library, floor 80%, cleans its temp report
${MY_GIT_DIR}/shell/my_warp.sh --lib shell -k

# Same coverage with the literal AI keyword: keeps the report and logs the path of its cobertura.xml
${MY_GIT_DIR}/shell/my_warp.sh --lib shell -k AI

# Regenerate the functions.md reference from the lib doc markers
${MY_GIT_DIR}/shell/my_warp.sh --lib shell --doc functions.md
```

`-b` alone runs the full suite; `-b` followed by a regex runs only the matching `@test` names.

## Documentation

* `functions.md` — per-function reference of `lib_shell.sh`. It is **auto-generated** by `_doc` from the `# usage:` / `# call:`, `# description:`, `# example:`, `# param:` and `# return:` markers in the source. Edit the source comments, then regenerate with `--doc`. A BATS test enforces that the committed file stays in sync.

## Troubleshooting

The wrapper exits `0` on success, `1` on a generic failure and `10` (`ERROR_ARGV`) when an argument is invalid or a required tool is missing.

* `${HOME}/conf/my_warp.conf does not exist` — the conf file of step 4 of [Setup](#setup) is missing.
* `${MY_GIT_DIR}/shell/lib_shell.sh does not exist` — `MY_GIT_DIR` does not point to the directory holding the `shell` project.
* The wrapper reports the `_process_lib_` function of a library as not found — the feature library is not checked out under `MY_GIT_DIR`.
* Unknown or mistyped library — compare the `--lib` value with the output of `--list-libs`.

## License

MIT, see [LICENSE](LICENSE).
