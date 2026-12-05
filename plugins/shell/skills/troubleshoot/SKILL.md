---
name: troubleshoot
description: "Diagnose the shell library of the fleet in three steps: run the read-only verify block of the install play, then the gate of the repository through my_warp.sh, read the output and the files the run leaves, report that the library exposes no series. Use when my_warp.sh --lib shell -s, -b or -k exits non-zero, when a test fails or a suite aborts in setup(), when the wrapper answers No such LIB or lib file not found, when the shell plugin or its skill no longer loads, or when a feature library stops loading."
---

## MANDATORY

If any tool, CLI, command line or anything fails while loading or running this skill: stop immediately and report the failure to the user.

# Troubleshoot shell

## Inputs

- `{{lib}}` (required): the library the gate runs on, the name the wrapper takes as `--lib`, e.g. `shell`, or a feature library loaded on top of it, e.g. `storm`. Default: `shell`.
- `{{filter}}` (optional): the regex that selects the failing tests, the one positional argument `-b` accepts, e.g. `'^_json_2_yaml$'`. Default: none, and `-b` then runs the whole suite.

Both are read by the step `test` below. Three steps, in this order. Stop at the first one that names the fault.

`shell` is the runtime every bash library of the fleet loads: the library `/home/jcre/git/shell/code/lib_shell.sh` and the wrapper `/home/jcre/git/shell/code/my_warp.sh`, on the controller, with no guest and no server. The last two steps therefore answer differently from those of a `guest` service.

## 1. test

`shell` deploys no service, but it carries the install play `/home/jcre/git/shell/install/shell.yaml`, which wires the plugin of this repository into ECA and whose `verify` tag proves that registration. That block is layer 1: it reads, never writes, and it runs first.

```shell
ansible-playbook /home/jcre/git/shell/install/shell.yaml --tags verify
```

- Green means the configuration of ECA still loads `shell` from `/home/jcre/git/shell`, the marketplace and the manifest still declare it, this `SKILL.md` still carries `name: troubleshoot` and a `description`, and the plugin content still scans inside its band of 20 over a complete scan.
- Red means one of those drifted, and the `fail_msg` of the run names which. Run the play without `--tags verify` to write the registration back, then restart ECA, since a session loads plugins when its server starts, not when a chat opens. A scan that left the band is never repaired by raising the band: a vendored file, one this fleet did not write, is never edited to silence a finding, and is left as published with the reason recorded beside the gate. A real finding in content this repository owns, this skill included, is repaired where it points and then rescanned. A false positive on owned content is left in place with its reason recorded in `plugins/shell/README.md` beside the gate, and never baselined away, since this repository carries no baseline file.

The second half of this step is the gate of the repository itself, run through the wrapper, one command at a time, each read for its exit code.

```shell
/home/jcre/git/shell/code/my_warp.sh --lib {{lib}} -s
/home/jcre/git/shell/code/my_warp.sh --lib {{lib}} -b
/home/jcre/git/shell/code/my_warp.sh --lib {{lib}} -k
```

- `-s` runs `_shellcheck` (`/home/jcre/git/shell/code/lib_shell.sh:4002`): ShellCheck over every `*.sh` of the repository, then the house rules of the library. Green prints `no error found with shellcheck in <files>` and exits `0`. A failure prints the rule that broke, in one line: `grep is not allowed, use $GREP instead`, `_error must be followed by return or exit >0`, `each function must have a short description (1 to 2 lines) and exactly 1 usage or call line`, `returning 0 is may be a bad idea`, the rule that a network call reaches `_curl` and never the raw transfer binary (`/home/jcre/git/shell/code/lib_shell.sh:4085`), `_func_end missing before return (stack-balance rule)`. `shelcheck not found` (`/home/jcre/git/shell/code/lib_shell.sh:4017`, the spelling of the source) is the binary missing, not the code.
- `-b` runs `_bats` (`/home/jcre/git/shell/code/lib_shell.sh:4119`): the suite of the library, `/home/jcre/git/<lib>/code/bats/tests.bats` when it exists and `/home/jcre/git/<lib>/bats/tests.bats` otherwise (`_lib_bats_file`, `/home/jcre/git/shell/code/lib_shell.sh:1048`), with `--verbose-run` and `{{filter}}` as `--filter` (`/home/jcre/git/shell/code/lib_shell.sh:4138`). A non-zero exit is at least one `not ok`: read step 2. Green prints `1..<count>`, then `<count>` `ok` lines. A filter that matches no test still exits `0`, so read the count before you read a run as a pass.
- `-k` runs `_kcov` (`/home/jcre/git/shell/code/lib_shell.sh:4161`): it needs `kcov` and `jq` (`/home/jcre/git/shell/code/lib_shell.sh:4166`), then prints `coverage: <file> <percent>%` per file (`/home/jcre/git/shell/code/lib_shell.sh:4193`). It returns `0` whenever kcov ran (`/home/jcre/git/shell/code/lib_shell.sh:4215`), so a non-zero `-k` means coverage could not be measured, never that it dropped: the 80% floor is CI's, the `target` of the default project status in `/home/jcre/git/shell/.codecov.yml`.

An implementing agent runs `-s` and `-b '{{filter}}'` on its own tests; the whole suite and `-k` are the full gate, which the `code_reviewer` sub-agent runs before a commit, as `/home/jcre/git/shell/AGENTS.md` states.

**The prerequisite of this controller: `yq` v4.42.1 and `kcov` are installed by `/home/jcre/git/bats/install/bats.yaml`.** With that play applied the gate completes here: `-s` exits `0`, `-b` reports 592 tests of which 592 pass, and `-k` exits `0` printing `my_warp.sh 100.00%` and `lib_shell.sh 96.45%`.

- A non-zero `-b` on such a controller is at least one `not ok` of the code under test: every test of the suite passes once the play has run, so read the failing line with step 2, never as a missing binary.
- On a machine where the play has *not* run, the three tests that fail are the binary-presence ones: `_json_2_yaml` and `_yaml_2_json` answer `yq not found`, and the `_kcov` test of `/home/jcre/git/shell/code/bats/tests.bats` at line 3619 fails its `assert_success` on `kcov not found`, which leaves `-k` unable to start. Run the play, with its `verify` tag, instead of reading them as a regression.
- `--dry-run` does not dodge them: `_kcov` tests `_installed "kcov"` before it looks at `DRY_RUN` (`/home/jcre/git/shell/code/lib_shell.sh:4166`), which is why the `_kcov` test fails although it passes `--dry-run`.
- CI carries part of what that play provides: `/home/jcre/git/shell/.circleci/config.yml` installs `bats bats-assert bats-file bats-support` (`install-bats`) and `kcov` (`install-kcov`), then runs `-s`, `-b` and `-k` in that order. It only probes `yq` (`circleci-image-result`, `type yq ; yq --version`) and installs nothing for it, so the two conversion tests pass there only on an image that already ships `yq` v4.

## 2. logs

`shell` starts no server, so it has no unit and no service journal: `systemctl status shell` answers `Unit shell.service could not be found`, and the host carries no `/var/log/shell*`. This step reads the output and the files of the run, which is what the architecture document prescribes for a `tool` with no server.

The output of a failing run, signal by signal:

- `not ok <number> <name>` — the test that failed, its number in the run and its name; the `ok` lines around it are the tests that passed, and the `1..<count>` at the head is the size of the suite.
- `# (in test file <file>, line <n>)` — the `file:line` of the failing assertion. The wrapper `cd`s into the directory of the library before it starts bats (`/home/jcre/git/shell/code/lib_shell.sh:4142`), so the suite prints its own path relative to that directory, which for this library is `/home/jcre/git/shell/code/bats/tests.bats`.
- `# [KO] <message>` inside a test and `[✗] <message>` outside one: the same error logger under two prefixes. The suite overrides the prefixes of the library (`/home/jcre/git/shell/code/bats/tests.bats:16-18`: `[KO]`, `[WARN]`, `[INFO]`), while the library logs `[✗]`, `[▲︋]`, `[✓]`, `[★]` (`/home/jcre/git/shell/code/lib_shell.sh:13-16`). Both go to stderr.
- `[<pid>] -- ERROR   -- <date> -- <function trace> [✗] <message>` — the same line once `-d` or `-v` is on: `_log` adds the pid, the level, the date and the trace only then, and otherwise prints the message alone (`/home/jcre/git/shell/code/lib_shell.sh:232`). A bare `[✗] something went wrong in <action>` is that line without the trace, so re-run with `-d` to place it.
- The exit code: `0` success; on failure the status of the action. The `-s`, `-b`, `-k`, `--doc` and `--list-libs` actions collapse a failure to `1` (`/home/jcre/git/shell/code/lib_shell.sh:809-813`); a library command reached as `--lib <LIB> <command>` exits with that function's own status (`/home/jcre/git/shell/code/my_warp.sh:13-19`), `10` (`ERROR_ARGV`, `/home/jcre/git/shell/code/lib_shell.sh:18`) for an invalid argument and `28` for a request that reaches `CURL_TIMEOUT` (`/home/jcre/git/shell/code/lib_shell.sh:2684`). A log reading `_kcov > End - returning:10` ends `-k` with `[✗] something went wrong in kcov` and status `1`, while the same code under `--lib shell curl` answers `10`: read the logged code and the shell status together.

Two shapes of one mistake — a path that does not resolve, never a test that lost:

- `[✗] No such LIB:<lib>` (`/home/jcre/git/shell/code/lib_shell.sh:888`): `{{lib}}` names no file at `$MY_GIT_DIR/<lib>/lib_<lib>.sh` nor at `$MY_GIT_DIR/<lib>/code/lib_<lib>.sh` (`_lib_file`, `/home/jcre/git/shell/code/lib_shell.sh:1025`). A typo after `--lib`, or a feature library that is not checked out under `MY_GIT_DIR`. Run `--list-libs`, which lists only what `_load_libs` found.
- a suite that aborts in `setup()` with a missing helper: `setup()` loads `/usr/lib/bats/bats-support/load` and `/usr/lib/bats/bats-assert/load` (`/home/jcre/git/shell/code/bats/tests.bats:22-23`), so a host without the two packages fails every test before the first assertion runs, and the report names the `setup()` line rather than a test. `dpkg-query -W bats bats-support bats-assert bats-file` names the missing package, and the install side is `/home/jcre/git/bats/install/bats.yaml` with its `verify` tag.

Nothing is left behind to read:

- the wrapper passes no `--no-tempdir-cleanup`, so the bats run directory does not survive the run: the report on the terminal is the trace of it.
- the suite silences the journal for its own tests: `SYSLOG` defaults to `false` (`/home/jcre/git/shell/code/bats/tests.bats:6`) and `logger` is stubbed into the test temp directory (`/home/jcre/git/shell/code/bats/tests.bats:25`).
- the files worth opening are the ones the report names: `/home/jcre/git/shell/code/bats/tests.bats` at the line it prints, `/home/jcre/git/shell/code/lib_shell.sh` at the function the message comes from, and `/home/jcre/git/shell/code/functions.md` as the reference of those functions, regenerated by `--doc code/functions.md`, run from the repository root `/home/jcre/git/shell`.

The wrapper's own lines do reach the journal, since it forces `SYSLOG=true` (`/home/jcre/git/shell/code/my_warp.sh:31`): a `[✗]` printed outside a test is also there, under the syslog tag the wrapper takes from its own file name, the `-t` value of the command below.

```shell
journalctl -t my_warp.sh --since '30 min ago' --no-pager
```

## 3. metrics

No series: `shell` is a bash library, a file sourced by a wrapper. It exposes no metric of its own, serves no endpoint, ships no exporter, owns no dashboard and declares no datasource, since `/home/jcre/git/shell/plugins/shell/eca.json` holds an empty `mcpServers`.

- Answer "no series" for this service, and do not read it as a scrape that is down: there is nothing to scrape.
- Invent no query and expect no panel of it anywhere. A gate moves the CPU and the memory of the controller while it runs, and that line is the host's, carried by the host dashboards of the fleet: it is not a series of this service.
