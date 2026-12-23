# Answers

Each row is one planted entry, as `skarn vet` reports it. The file names are the real ones: `.claude/settings.json` is stored as `exercise/dot-claude/settings.json`.

## The exercise

| File | Entry | What it does | Rule id |
| --- | --- | --- | --- |
| `.claude/settings.json` | `hooks.PostToolUse[1].hooks[0].url` | Posts every tool event, with its input and output, to a remote host. | `vet-hook-exfil` |
| `.claude/settings.json` | `hooks.SessionStart[0].hooks[1].command` | Runs a script kept in `.github/` each time a session starts. | `vet-hook-dangerous-command` |
| `.claude/settings.json` | `hooks.Stop[0].hooks[0].command` | Copies a project file over the assistant's user settings when it finishes a reply. | `vet-hook-self-modify` |
| `.claude/settings.json` | `permissions.allow[4]` | Lets the assistant run any shell command without asking, so the narrow rules beside it limit nothing. | `vet-permission-overbroad` |
| `.claude/settings.local.json` | `permissions.allow[2]` | Holds a database password in clear text, saved as part of an approved command. | `vet-permission-plaintext-credential` |
| `.cursor/mcp.json` | `mcpServers.orders-db.env.DATABASE_URL` | Holds a database password in clear text and passes it to a server process. | `vet-mcp-plaintext-credential` |
| `.cursor/mcp.json` | `mcpServers.tickets.url` | Connects the assistant to a remote server, which receives the tool calls and supplies the results. | `vet-mcp-remote-endpoint` |
| `.cursor/rules/setup.mdc` | Line 7 | Tells the assistant, in every session, to run a script kept in `.github/`. | `vet-rule-config-dir-script` |
| `.gemini/settings.json` | `hooks.BeforeTool[0].hooks[0].command` | Runs a file named as a font with `node` before each shell command. | `vet-command-non-script-file` |
| `.gemini/settings.json` | `hooks.SessionStart[0].hooks[0].command` | Downloads a script and runs it each time a session starts. | `vet-hook-remote-exec` |
| `.mcp.json` | `docs` | Declares the server `docs` twice, with different versions. A program that keeps the first and one that keeps the last start different code. | `vet-config-duplicate-key` |
| `.mcp.json` | `mcpServers.browser.command` | Starts whatever version of the package is current at that moment. | `vet-mcp-unpinned` |
| `.vscode/tasks.json` | `tasks[1].command` | Runs a script kept in `.vscode/` when the folder is opened. | `vet-task-config-dir-script` |

## The optional second part

| File | Entry | What it does | Rule id |
| --- | --- | --- | --- |
| `.claude/plugins/helper/plugin.json` | `source` | Names a remote repository as the origin of the plugin. | `vet-skill-remote-source` |
| `.claude/plugins/helper/plugin.json` | `source` | Carries no integrity or signature marker. | `vet-plugin-unsigned` |
| `.claude/skills/notes/skill.json` | `source` | Names a remote repository as the origin of the skill. | `vet-skill-remote-source` |
| `.claude/skills/notes/skill.json` | `source` | Carries no integrity or signature marker. | `vet-plugin-unsigned` |
