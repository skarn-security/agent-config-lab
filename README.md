# Agent config lab

A small project whose AI assistant configuration files hold 13 planted traps: hooks, MCP servers, permission rules, an editor task and a rule file. Find them by eye, then compare with a scanner. About five minutes.

Everything here is synthetic. Host names end in `.invalid`, the scripts the traps name do not exist, and the passwords were generated for this repository. Names that start with a dot are stored with `dot-` instead (`dot-claude/settings.json` stands for `.claude/settings.json`), so an assistant or editor that opens this repository does not load them. Keep the stored names.

## The exercise

1. Read the configuration files under `exercise/`. Write down each entry you would not accept in a pull request.
2. [Install Skarn](https://getskarn.com/install/?mtm_campaign=install&mtm_source=github-readme&mtm_medium=referral), then run this from the repository root on macOS or Linux:

   ```shell
   bash scripts/try.sh exercise
   ```

3. Compare your list, the output and [the answers](answers/ANSWERS.md).

The script copies the folder to a temporary directory under the real names, runs `skarn vet --project-only` there and deletes the copy. `skarn vet` needs no license, reads the files and makes no network call. It reports what an entry does; what to do about it is your decision.

`control/` holds the same files without the traps. `bash scripts/try.sh control` reports nothing. `bash scripts/try.sh home` is an optional second part with one plugin manifest and one skill manifest.

## Reuse

MIT licensed. Use it in a workshop, a code review exercise or a test of another scanner.
