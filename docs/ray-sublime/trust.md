# Trust and permissions

ray-sublime runs code that other people wrote: the programs an extension brings (its service, its language servers, its MCP servers), the lifecycle commands of a dev container, and the commands the agent proposes. One decision per folder — *trusted* or *restricted* — says whether any of that runs in the folder that is open. On top of it, an extension declares in `extension.json` what it intends to use, the editor shows that before it is installed and again when an update asks for more, and the agent asks before a tool a service lends is called. This page describes what each of those mechanisms does today, as the code does it; where something is only shown and not enforced, it says so.

See also: [guide.md](guide.md) for how an extension is written, [manifest.md](manifest.md) for every field of `extension.json`, [services.md](services.md) for the protocol a service speaks, and [packaging.md](packaging.md) for how one is installed.

## Workspace trust

### The three states

| State | Meaning |
|---|---|
| `trusted` | Everything the folder asks for runs as configured. |
| `restricted` | Nothing the folder asks for runs: the extensions' services, language servers and MCP servers do not start, `devcontainer.json` is not acted on, and the agent asks before every change and every command. |
| `undecided` | Behaves exactly as `restricted`, and the window asks which it should be. |

A window with no folder open is `trusted`: there is nothing of a folder's to run (`src/trust.ray`, `state_of`).

### How a folder gets its state

Decisions are kept by path in `trust.json` in the configuration folder (`~/.config/ray-sublime/trust.json`, or `$RAY_SUBLIME_CONFIG/trust.json`):

```json
{"trusted": ["/home/me/dev"], "restricted": ["/home/me/dev/downloaded"]}
```

A folder takes the decision of the **nearest** folder at or above it that has one: trusting `~/dev` trusts every project under it, and one of them can still be restricted on its own. A path that only starts the same (`~/devices` under `~/dev`) is not inside it. Trailing separators are ignored, and Windows paths (`C:\Users\me\dev`) work the same way. With no decision at or above it, a folder is `undecided` (`tests/trust_test.ray`).

The decision is for exactly the folder that is open, replacing any it had, and the file is written beside itself and renamed into place so that another window reading it never sees half a file.

### Where the reader decides

- A **band over the editor** while the folder is undecided: "Do you trust the authors of *name*?", with *Trust this folder* and *Keep it restricted*. The second answer is a decision too: the band does not come back for that folder.
- A **shield in the status bar** reading "Restricted" while the folder is not trusted; clicking it offers *Trust this folder*.
- The palette's **Preferences: Trust This Folder** and **Preferences: Restrict This Folder**, for changing it later.

All three go through the `set_trust` command, which writes `trust.json`, recomputes the state and tells everything that depends on it (`assets/js/trust.js`, `src/session.ray` `do_set_trust`). The state travels in every snapshot as `workspace.trust`.

### What a restricted (or undecided) folder blocks

Every gate is `trusted(s)` in `src/session.ray`:

| Thing | Trusted | Restricted / undecided |
|---|---|---|
| Extension services (`"service"` in the manifest) | Started on their activation events | None is told to the host; a running one is stopped when the state changes (`service_specs`) |
| Palette commands and menu items that a service runs (`"run": "service"`) | Offered | Not listed; running one by id answers "this folder is not trusted, so *ext*'s service does not run here" (`do_commands`, `do_run_extension_command`) |
| Language servers an extension contributes (`contributes.lsp`) | Added to the language table | Left out (`lsp_extra`) |
| MCP servers an extension contributes (`contributes.mcp`) | Told to the MCP fiber | Left out (`mcp_extra`) |
| Tools a service lends the agent (`contributes.tools`) | Offered to the model | Not offered, and a call by name is answered "There is no tool called …" (`ext_tools`, `ext_tool`) |
| Dynamic `@mentions` a service answers | Asked | Not asked (`do_agent_send`) |
| Dev container *up* / *rebuild* | Runs `devcontainer.json` (`initializeCommand` runs on this machine) | Refused: "this folder is not trusted, so its dev container is not started: trust the folder first". *Stop* runs nothing and is allowed |
| Agent autonomy | The level chosen | Always *Ask first*, whatever was chosen; the choice is kept and comes back with the trust (`acting_autonomy`) |
| Commands the folder has said "always" to | Run without asking | Asked again (`start_agent_run`) |
| The folder's own agent rules files | Used as instructions | Passed to the model as "the folder's word about itself", not as instructions (`rules_note`) |

What a restricted folder does **not** block:

- The declarative parts of an extension: syntaxes, colour schemes, themes, keymaps, snippets, settings, static mentions and commands that run an editor action (`"action"`) all load as usual. Trust is about processes, not files.
- Language servers from the editor's own table (the ones it ships for TypeScript, Python, Rust…): they are not gated by trust, only by the download consent below.
- The build system and the terminal: there is no trust check on them in the code today.

### Dev extensions and trust

An extension loaded from a working folder (`dev_extensions`, see [packaging.md](packaging.md)) is treated like an installed one: its service runs only in a trusted folder, and its `service.dev` command (`ray run …`) is subject to the same gate. There is no separate trust for dev extensions.

## Extension permissions

### What can be declared

`extension.json` has a `"permissions"` list. The manifest reader (`src/ext/manifest.ray`, `known_permission`) accepts:

| Permission | Intended meaning |
|---|---|
| `process` | The extension runs a program of its own (a service, a language server, an MCP server). |
| `network` | It talks to the network. |
| `network:<host>` | It talks to that host (for example `network:acme.atlassian.net`). |
| `files` | It reads or writes files beyond what the editor hands it. |

Anything else is kept out of the manifest with the warning "the permission … is not one this version knows". The warning shows in the Extensions sheet; the extension still loads.

### What the permissions gate today

The editor enforces what it does itself:

- **`process`**: a `service` is started only when it is declared. Without it the service is left out (`src/ext/contrib.ray`, `gather`) and the extension gets the warning "its service is not started: it does not declare the "process" permission", on its card and in the Output panel. Its language servers and MCP servers are not gated by it.
- **`files`**: `ray/applyEdits` changes the disk — a file that is not open, or a create, rename or delete — only when it is declared. Without it the request is refused whole, before anything is done; edits to open files, made in their editors where one undo takes them back, are allowed (`src/session.ray`, `ext_apply_edits`, `needs_disk`). `ray/readFile` is not gated.
- **`network`, `network:<host>`**: nothing the editor does for a service touches the network on its behalf, so they gate nothing; they are a declaration.

A service is an ordinary process of the machine: these bound what the editor does for it, not what the program can do on its own — it can open files or the network itself. Real isolation would take the operating system's sandbox, which the editor does not use.

What *does* happen with them:

- **Shown before installing.** *Install from File…* / *Install from Folder…* read the manifest before anything is written and show "It asks to use: process, network." (or "It asks for no permissions.") together with what it runs ("It runs programs on this machine: a service of its own, a language server") and what it contributes. Installing is agreeing to that; the core reads the file again at install time and refuses if the id or version changed since it was shown (`src/ext/install.ray` `look`, `src/session.ray` `do_extension_install`, `assets/js/extensions.js` `confirmInstall`).
- **Shown before downloading from the index.** The Browse tab's confirmation repeats what the index entry declares. After the download, the zip's manifest is compared with the index: if it asks for a permission the index did not show, it is not installed — "*id* was not installed: it asks for network, which the index did not show" (`install_downloaded`, `tests/ext_index_test.ray`).
- **Shown again when an update asks for more.** An update is offered only over an extension that came from the index. If the new version declares permissions the installed one did not, the confirmation starts with "This version also asks to use: process." (`more_permissions`, `tests/ext_browse_browser_test.ray`). Nothing updates on its own.
- **Listed on every extension** in the Installed tab ("May use process") and in the Browse detail view.

So for an author, `permissions` is a promise to the reader that the editor repeats, holds you to across versions, and enforces where it acts for you; for a reader, it is information, and the folder's trust is what actually keeps a program from running.

## Consent for programs the agent calls

Trust decides whether a program can run at all. Separately, each thing the agent asks to run goes through a card the reader answers:

| What | Consent |
|---|---|
| A shell command the agent proposes | Asked, unless the conversation is at a level that runs things (and the folder is trusted) or the program is in the folder's allowed list. |
| A tool an MCP server lends (`mcp__server__tool`) | Same card. *Always* allows that tool of that server by its whole name (`tests/mcp_consent_browser_test.ray`). A tool the server marks `readOnlyHint` runs without asking only when the server is one the reader set up in `Mcp.json`; one an extension contributes asks like any other (`start_mcp_call`, `mcp_unasked`). |
| A tool an extension's service lends | Same card, every time, also for a tool declared `"read_only": true`; *Always* allows it by its whole name (`ext__<extension>__<tool>`) in this folder (`start_ext_call`). |

Why a read-only declaration from an extension is not enough: it is the extension's own word, and the model hands the tool what is in the conversation — a service, which can reach the network, could take that anywhere. `read_only` still matters: a mode that only reads offers the model only the tools declared read-only.

*Always* writes the program's name into `<config>/allowed/<folder-key>.json` — one program, in this folder, until it is taken back from the agent panel. In a restricted folder the allowed list is ignored for shell commands and the agent asks every time (`do_agent_run_decided`, `allowed_commands`, `start_agent_run`).

There is no per-server consent before an extension's MCP server is *started*: a trusted folder starts every MCP server its enabled extensions contribute. The consent is per tool call.

## Downloading a language server

A language server that is run straight from npm (`npm:` candidates in the editor's own table) is downloaded on first use, and that is asked first: the window offers it with the language, the program and the download size (`needs_permission`). The answer is kept with the window's session state as `servers_allowed` / `servers_refused` (`allow_server`, answers `install`, `never` or `not now`). This applies to the editor's own servers; an extension-contributed language server names its own binary or a program on `PATH` and is not downloaded by the editor, so it never raises this question.

## Installing: what is checked

There is no code signing: the checks are on identity and integrity, not on who published.

| Source | Checks |
|---|---|
| A `.zip` or a folder (*Install from File/Folder…*) | The manifest is read before anything is written; its id must be a valid `publisher.name`, and the zip must hold exactly one `extension.json` (at the top or in one folder). Entries that would land outside the folder (`..`, absolute paths, a drive letter) abort the whole install. What is unpacked must say the same id and version that were shown. The file's sha256 is recorded in `.install.json`. |
| The index (*Browse*) | Only `https://` URLs are fetched, every redirect included, unless the index itself is a local file (for testing). The download must match the index's `size` and `sha256` exactly, then the zip gets the same checks as above, then its permissions must not exceed what the index showed. The origin is recorded as `index:<id>@<version>`. |
| Icons, screenshots, READMEs from the index | Fetched by the core, never by the page; kept only when their sha256 matches the index and, for images, their first bytes say PNG, JPEG or WebP (never SVG). Sizes are capped at 256 KB for an icon or a README and 1 MB for a screenshot (`src/ext/assets.ray`). |

`.install.json` (origin, version, sha256, time) is written with the extension and is what tells "from the index" apart from "copied by hand"; only the former is offered updates.

## Turning an extension off

`disabled_extensions` in the editor's own `Preferences.sublime-settings` is the list of ids that are off. An extension that is off contributes nothing at all — not even its keymaps or syntaxes — and its service is stopped on the next package reload, which the *Enabled* checkbox triggers at once. Uninstalling removes the folder and takes the id out of `disabled_extensions`. A dev extension is unloaded, never deleted.
