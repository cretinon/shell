# shell (ECA plugin)

Personal ECA plugin for the bash runtime of the fleet: the library `/home/jcre/git/shell/code/lib_shell.sh`, the wrapper `/home/jcre/git/shell/code/my_warp.sh`, and the one procedure that reads a red gate.
It is for the owner and the agents who change a bash library of the fleet: this plugin hands them the runtime they call, and the steps that diagnose it when it fails.

## Components

| Path | Role |
|------|------|
| `/home/jcre/git/shell/plugins/shell/.eca-plugin/plugin.json` | the plugin name alone, `shell`, which the loader prefixes the skill with |
| `/home/jcre/git/shell/plugins/shell/eca.json` | no MCP server (`"mcpServers": {}`) and no pre-approval entry: this plugin ships files, not a server |
| `/home/jcre/git/shell/plugins/shell/skills/troubleshoot/` | diagnose the gate: layer 1 through `ansible-playbook /home/jcre/git/shell/install/shell.yaml --tags verify`, then `-s`, `-b` and `-k` through the wrapper, the output of the run, then the answer "no series" |
| `/home/jcre/git/shell/plugins/shell/rules/` | the coding rules every agent follows: `code_general_coding_rules.md` path-scoped to `**` and `code_shell.md` to `**.sh`, both with `enforce: modify`, so ECA loads them before an edit |
| `/home/jcre/git/shell/plugins/shell/agents/shell-reviewer.md` | `shell-reviewer`, a read-only reviewer of a library change against the shell rules; the gate itself belongs to `code_reviewer` |
| `/home/jcre/git/shell/plugins/shell/hooks/` | absent: no hook |

## What it hands an agent

- The library: `/home/jcre/git/shell/code/lib_shell.sh`, sourced by the wrapper, with its per-function reference at `/home/jcre/git/shell/code/functions.md`.
- The wrapper: `/home/jcre/git/shell/code/my_warp.sh`, the only entry point — `/home/jcre/git/shell/code/lib_shell.sh`, `bats`, `shellcheck` and `kcov` are never called directly.
- The gate: three commands in a fixed order, every exit code `0` on this controller now that `/home/jcre/git/bats/install/bats.yaml` has installed `yq` v4 and `kcov`; where that play has not run, `-b` reports three failures and `-k` exits `1` for their absence.
- The procedure: `troubleshoot`, which reads a non-zero exit of those three.
- The coding rules, the copy of record of the rules every shell file of the fleet is held to, at `plugins/shell/rules/code_general_coding_rules.md` and `plugins/shell/rules/code_shell.md`: ECA loads a path-scoped rule before any agent or sub-agent edits a matching file, so the rules reach a coding turn even when no agent reads that directory.
- The reviewer: `shell-reviewer`, which reads a library change against those rules and reports findings by severity, and never edits a file nor runs the gate.

## Usage

- Load the skill with `eca__skill` and the name `troubleshoot`, or inside ECA as `/shell:troubleshoot`, the plugin namespace followed by the skill name.
- The gate, one command at a time, from anywhere once `MY_GIT_DIR` is set by `/home/jcre/conf/my_warp.conf`:

```shell
/home/jcre/git/shell/code/my_warp.sh --lib shell -s
/home/jcre/git/shell/code/my_warp.sh --lib shell -b
/home/jcre/git/shell/code/my_warp.sh --lib shell -k
```

- `-s` lints, `-b` runs the suite `/home/jcre/git/shell/code/bats/tests.bats`, `-k` measures coverage and prints it per file.
- `-b '<regex>'` narrows the suite to the matching `@test` names. A feature library loaded on top of this one takes the same three commands with its own name after `--lib`.
- `/home/jcre/git/shell/code/my_warp.sh --lib shell --doc code/functions.md`, run from the repository root `/home/jcre/git/shell`, regenerates the function reference from the doc markers of the library into `/home/jcre/git/shell/code/functions.md`.
- For the suite itself, writing a test and keeping it in step with the code, the skill of the separate `bats` plugin is `/bats:bats`, once that plugin is loaded.

## Install

Nothing to install: the plugin starts no server, so loading it is the registration `install/shell.yaml` writes.

1. Run the play of this repository. It registers the plugin in the configuration of ECA, `/home/jcre/.config/eca/config.json`, or under `XDG_CONFIG_HOME` when that variable is set: the source `shell-local` at `/home/jcre/git/shell`, and `shell` in `plugins.install`. The marketplace manifest `/home/jcre/git/shell/.eca-plugin/marketplace.json` of this repository lists the plugin with `source: plugins/shell`.

```shell
ansible-playbook /home/jcre/git/shell/install/shell.yaml
```

2. Restart ECA: a session loads its plugins when its server starts, not when a chat opens.
3. Check: `ansible-playbook /home/jcre/git/shell/install/shell.yaml --tags verify` prints its recap with `failed=0`, and `/shell:troubleshoot` answers.

## Testing

This plugin ships no test of its own. Layer 1 is the `verify` tag of the play of this repository: it reads the registration, the skill and the static scan of the plugin content, and changes nothing.

```shell
ansible-playbook /home/jcre/git/shell/install/shell.yaml --tags verify
```

The gate of the library itself is separate: three commands through the wrapper, run from the repository root with the full set before a commit and a PR:

```shell
/home/jcre/git/shell/code/my_warp.sh --lib shell -s
/home/jcre/git/shell/code/my_warp.sh --lib shell -b
/home/jcre/git/shell/code/my_warp.sh --lib shell -k
```

`/home/jcre/git/shell/AGENTS.md` says an implementing agent runs `-s` and `-b '<regex>'` on its own tests, and the `code_reviewer` sub-agent runs the whole gate. CI runs the same three, and the coverage floor of 80% is set in `/home/jcre/git/shell/.codecov.yml`.

`yq` v4 and `kcov` are both installed by `/home/jcre/git/bats/install/bats.yaml`, and with that play applied the gate completes here: `-s` exits `0`, `-b` reports 592 tests of which 592 pass, and `-k` exits `0` printing `my_warp.sh 100.00%` and `lib_shell.sh 96.45%`. On a machine where the play has not run, the three failures of `-b` are on binary presence and `-k` cannot start: that is the environment gap `/home/jcre/git/shell/plugins/shell/skills/troubleshoot/SKILL.md` covers, not a regression of the library.

The static scan of this plugin content is part of layer 1, and its findings are accepted with their reasons recorded here rather than edited away: `AS3` `Agent Snooping` / `Skill Enumeration` (`MEDIUM`, confidence 0.8) matches the path of this plugin's own `troubleshoot` skill, written in prose in the paragraph above. It enumerates no skills directory and reads no peer's file, so it is left in place. `PE2` `Privilege Escalation` / `Sudo/Root Execution` (`MEDIUM`, confidence 0.7) matches the `sudo apt install -y … kcov` line at `/home/jcre/git/shell/README.md:47`, the Debian/Ubuntu install block of that readme. That line is the documented install path of that section, where a human reads it, and no play of this repository runs it — `/home/jcre/git/bats/install/bats.yaml` installs the same packages — so it is left in place.
