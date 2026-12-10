# extension.json reference

`extension.json` sits at the root of an extension's folder and is the extension's whole first contact with the editor: who it is, which editor versions it was written for, when its service should be woken, what it asks to touch, and what it contributes. This page lists every field as `src/ext/manifest.ray` and `src/ext/contrib.ray` read it. A manifest that cannot be used is reported and the extension stays off; a part that is not understood is reported and the rest is used. The matching JSON Schema is [extension.schema.json](extension.schema.json). For how an extension is found, loaded and reloaded see [guide.md](guide.md).

## The file

The manifest is parsed with the editor's relaxed JSON reader (`src/formats/json_relaxed.ray`), the dialect Sublime's own files use: JSON plus `//` and `/* */` comments and trailing commas. Every path that reads it (loading, *Install from File/Folder…*, *Load from Folder…*) uses that reader.

Top-level keys the editor does not know are ignored without a warning. That includes `"$schema"`: put `"$schema": "./extension.schema.json"` (or a URL to it) in the file for your editor's validation and completion; ray-sublime does not read it.

Only the `id` is required. Every text field is trimmed.

### Errors and warnings

| Kind | Effect | Causes |
|---|---|---|
| Error | The extension is not loaded at all. The card on the Extensions sheet says *Not loaded* | The file does not parse or is not an object; no `id`; an `id` that is not well formed; an `id` that differs from the folder's name; `engines["ray-sublime"]` not satisfied by this editor |
| Warning | The offending part is left out and the rest is used | Everything else on this page that says "warning": unknown activation events, permissions, events or contribution points; a contribution entry that cannot be used; a `version` that is not `major.minor.patch`; an unreadable `engines` range; a bad `icon` path |

Both are shown on the extension's card in the Extensions sheet and added to the engine's problem list as `extension <id>: …`. A warning from a contribution (`contributes.*`, `service`) is raised when the contributions are gathered, that is on every load and reload, after the manifest itself has been read.

## Top-level fields

| Field | Type | Required | Read as |
|---|---|---|---|
| `id` | string | yes | The extension's identity and its folder's name. See [id](#id) |
| `name` | string | no | What the sheet, the Settings page section and the Output panel call it. Defaults to the `id` |
| `version` | string | no | Shown on the card and checked against the index when installing. Warning if it is not `major.minor.patch` (a `-pre` or `+build` suffix is allowed and ignored) |
| `description` | string | no | One line under the name on the card |
| `engines` | object | no | `{"ray-sublime": "<range>"}`. See [engines](#engines) |
| `activation` | string[] | no | When to wake the service. See [activation](#activation) |
| `permissions` | string[] | no | What it declares it may use. See [permissions](#permissions) |
| `contributes` | object | no | One key per contribution point. See [contributes](#contributes) |
| `service` | object | no | The extension's own program. See [service](#service) |
| `events` | string[] | no | What the service wants to be told. See [events](#events) |
| `icon` | string | no | A PNG, JPEG or WebP inside the extension. See [icon](#icon) |

### id

`publisher.name`: two or more parts joined by dots, each made of lower-case ASCII letters, digits and dashes, not empty and not starting with a dash (`valid_id`). `acme.jira`, `rayala.hello-world` and `a.b.c` are valid; `hello`, `Acme.hello` and `acme.-x` are not. An id that is not well formed is an error, and so is an id that differs from the name of the folder the extension is in (the folder is how it is found again and how two extensions are told apart on disk). When loaded from a folder for development the folder may be named anything; the id comes from the manifest.

The last part of the id, `name` in `publisher.name`, is the prefix every command id and setting key of the extension must start with (`jira.` for `acme.jira`).

### engines

```json
"engines": { "ray-sublime": "^0.1.0" }
```

Only the `ray-sublime` key is read. When absent the extension loads in any version. When present it must be one of the ranges below (`satisfies`); anything else ("latest", "1.x", ">1.0.0") is a warning and the range is not checked.

| Range | Matches |
|---|---|
| `*` | Every version |
| `1.2.3` | Exactly 1.2.3 |
| `>=1.2.3` | 1.2.3 or later |
| `^1.2.3` | 1.2.3 or later with the same major (`^0.1.0`: the same minor while the major is 0) |
| `~1.2.3` | 1.2.3 or later with the same major and minor |

Versions compare as three numbers; a pre-release or build suffix is read past. An editor built from source has the version `dev`, which is inside every range, so an extension being written against it always loads. An editor outside the range is an error: "it is for ray-sublime ^0.1.0, and this is 1.0.0".

### activation

The events that wake the service, each a string. A service with no activation events is never started (a warning). Unknown events are left out with a warning. An extension with no service may list them; they do nothing until it has one.

| Event | Fires |
|---|---|
| `onStartup` | When the window's services are first set up, and again when the open folder changes |
| `onFolder:<file>` | At the same moments, when `<file>` exists at the root of the open folder (`onFolder:package.json`) |
| `onLanguage:<language>` | When a file of that language is opened. The language is the id the language-server table gives the file (its own rows and the ones extensions add) or, when the table does not know it, the file's extension in lower case (`onLanguage:hello`, `onLanguage:md`) |
| `onCommand:<id>` | When the command `<id>`, one of the extension's own with `"run": "service"`, is run |
| `onMention:@<name>` | When a question mentioning the dynamic `@<name>` is sent to the agent. The `@` is part of the event name |
| `onTool:<name>` | When the agent calls the tool `<name>`, one the extension lends with `tools` |
| `onSheet:<id>` | When one of the extension's [sheets](#sheets) asks for rows |
| `onPanel:<id>` | When one of the extension's [panels](#panels) asks for nodes |
| `onFormat` | When a file one of the extension's [formatters](#formatters) with `"run": "service"` formats is formatted |
| `onCompletion`, `onHover` | When the completion list, or the hover card, is asked for in a file the extension [provides for](#completions-and-hovers) |

The text after the colon must not be empty. Which events a service asked for is only consulted for `onStartup`, `onFolder:` and `onLanguage:`; a service command, a tool call, a dynamic mention or a sheet always wakes the service that answers it, whether or not the matching event is listed.

### permissions

What the extension says it may use. Known values are `process`, `network`, `network:<host>` and `files`; anything else is a warning and left out. They are shown on the card ("May use process, network:example.com") and, when installing from the index, a downloaded archive that asks for a permission the index did not list for it is refused.

Two are enforced, on what the editor itself does: a `service` is started only when `process` is declared (otherwise it is left out with the warning "its service is not started: it does not declare the "process" permission"), and `ray/applyEdits` reaches the disk — a file that is not open, or a create, rename or delete — only when `files` is declared. `network` and `network:<host>` are a declaration only. Above all of them, what gates an extension's processes (its service, its language servers, its MCP servers) is the trust decision for the open folder: in a trusted folder they run as declared, in a restricted or undecided one none of them starts. A service is an ordinary process of the machine, so the permissions bound what the editor does for it, not what the program can do on its own. See [trust.md](trust.md).

### service

```json
"service": {
    "command": { "macos-aarch64": ["bin/macos-aarch64/wordcount"], "linux-x86_64": ["bin/linux-x86_64/wordcount"] },
    "dev": ["ray", "run", "server/wordcount.ray"]
}
```

| Field | Type | Read as |
|---|---|---|
| `command` | string, string[], or object of those by `<platform>-<arch>` | The program and its arguments, written as an `lsp` entry's command is. A string is a program with no arguments. The object form picks the entry for this machine (`macos-aarch64`, `macos-x86_64`, `linux-x86_64`, `linux-aarch64`, `windows-x86_64`) and no entry for it is a warning: "has no command for macos-aarch64" |
| `dev` | string[] | Used only when the extension is loaded from a folder for development, in place of `command`. Ignored otherwise |
| `protocol` | integer | The version of the service protocol the program was written for; `1` when absent. A version this editor does not speak keeps the service from starting, with a warning that says which side to update: "it speaks protocol 2, and this ray-sublime speaks up to 1 — it needs a newer ray-sublime". A value that is not a whole number is a warning too. See [services.md](services.md#versions-and-capabilities) |

The first element of the command is the program: a bare name is looked up on `PATH`; a relative path with a `/` in it is taken inside the extension's folder; an absolute path is used as is. Each following argument that names a file inside the extension's folder (`service.js`, `server/main.py`) is replaced by that file's full path, since the program runs with the *open folder* as its working directory; other arguments are left as written.

A `service` that is not an object is a warning, and so is a service without activation events ("nothing would start it"). The program must speak JSON-RPC 2.0 over stdin/stdout with LSP's `Content-Length` framing; what it is sent and may send is in [services.md](services.md). Its stderr goes to the Output panel. It is started in a trusted folder only.

### events

```json
"events": ["save", "change"]
```

What the service wants to be told about, each a notification sent only while the service is running (events never start it). Unknown names are a warning; `events` on an extension without a `service` is a warning.

| Event | Notification | Params |
|---|---|---|
| `open` | `ray/didOpen` | `{"path", "language"}` |
| `save` | `ray/didSave` | `{"path", "language"}` |
| `close` | `ray/didClose` | `{"path", "language"}` |
| `change` | `ray/didChange` | `{"path", "language"}`, held back until the file has been still for 300 ms, one per path; released early when something else about files is told |
| `settings` | `ray/didChangeSettings` | `{"settings": {…}}`, every setting the extension declared with its value in force, whenever one of them is set |
| `selection` | `ray/didChangeSelection` | `{"path", "language", "selection": {"start", "end", "text"}}`, the main selection once the caret has rested for 300 ms, never the same place twice; `text` is cut at 65 536 characters, with `"truncated": true` |

`path` is absolute; `language` is what the language-server table calls the file, or `""`. Files that are not on disk (`ray://` sheets) are not told.

### icon

A path, relative to the extension's folder, to a `.png`, `.jpg`, `.jpeg` or `.webp` file; no leading `/` and no `..` (either is a warning and the icon is dropped). The file is read when the sheet is drawn, identified by its first bytes (an SVG is never shown), and must be at most 256 KB; a file that cannot be read or is not an image gives no icon, without a warning.

## contributes

An object with one key per contribution point. Points this version reads:

| Point | Value | Read by |
|---|---|---|
| [`commands`](#commands) | array | `contrib.ray` |
| [`menus`](#menus) | object | `contrib.ray` |
| [`tools`](#tools) | array | `contrib.ray` |
| [`settings`](#settings) | object | `contrib.ray` |
| [`mentions`](#mentions) | array | `contrib.ray` |
| [`lsp`](#lsp) | array | `contrib.ray`, `lsp/servers.ray` |
| [`mcp`](#mcp) | array | `contrib.ray` |
| [`sheets`](#sheets) | array | `contrib.ray` |
| [`panels`](#panels) | array | `contrib.ray` |
| [`formatters`](#formatters) | array | `contrib.ray` |
| [`completions`, `hovers`](#completions-and-hovers) | array | `contrib.ray` |
| [`keymaps`](#keymaps-syntaxes-themes-color_schemes-snippets), [`syntaxes`](#keymaps-syntaxes-themes-color_schemes-snippets), [`themes`](#keymaps-syntaxes-themes-color_schemes-snippets), [`color_schemes`](#keymaps-syntaxes-themes-color_schemes-snippets), [`snippets`](#keymaps-syntaxes-themes-color_schemes-snippets) | any | Accepted and listed; the value is not read |

`status` is reserved for a later version: each is left out with the warning "is not read by this version yet". Any other key is a warning: "is not something an extension can contribute". A `contributes` that is not an object is a warning. A point that should be a list but is not (`"mcp": {}`) is the warning "is not a list"; `menus` and `settings` that are not objects likewise.

### commands

```json
"commands": [
    { "id": "hello.side_by_side", "title": "Hello: Two Columns", "action": "set_layout", "arg": "columns-2" },
    { "id": "wordcount.count", "title": "Word Count: Count", "run": "service" }
]
```

| Field | Type | Read as |
|---|---|---|
| `id` | string | Required. Must start with the extension's name prefix (`hello.` for `rayala.hello`) and have something after it |
| `title` | string | Required. What the palette and the menus show |
| `action` | string | An editor action, from [actions.md](actions.md). Required unless `run` is `"service"`. An action this version does not know is a warning and the command is left out |
| `arg` | any | The action's argument. A string is passed as is; any other JSON value is passed as its JSON text. Default `""` |
| `run` | `"service"` | The command is answered by the extension's service (`ray/runCommand` with `{"command", "context"}`, the context holding the file's `path` and, from the editor, the `selection`). Requires a `service`; otherwise a warning |

What the editor does: the command appears in the command palette under its title. One with an `action` runs that window action in the page, exactly as a `.sublime-commands` entry would; one with `"run": "service"` wakes the service with `onCommand:<id>` and asks it. A service command is refused in a folder that is not trusted.

### menus

```json
"menus": { "tab_context": ["wordcount.count"], "editor_context": ["todos.find"] }
```

An object from a place to the ids of the extension's own commands to show there. Places: `tab_context` (a tab's context menu), `file_context` (a file's menu in the side bar), `editor_context` (the editor's own menu). An unknown place is a warning; an id that is not one of the extension's commands (including one left out for another reason) is a warning. There is no way to add to the menu bar or to the palette beyond `commands` itself.

An entry can also be an object, to offer the command only on some files:

```json
"menus": { "file_context": [{ "command": "sqlite.browse", "files": ["*.sqlite", "*.db"] }] }
```

`files` are patterns on the file's name (not its path): `*` is any run of characters, `?` one, and case does not matter. The file is the one clicked (a tab, a side-bar entry) or, in `editor_context`, the focused editor's; an entry with `files` is not offered where there is no file (an untitled buffer). Without `files`, or with an empty list, the command is offered on every file (`menuOffersFor`, `assets/js/extensions.js`).

### settings

```json
"settings": {
    "hello.greeting": { "type": "string", "default": "Hello", "title": "Greeting", "description": "The word the greeting tool starts with." },
    "jira.mode": { "type": "string", "enum": ["cloud", "server"], "default": "cloud" }
}
```

An object from the setting's key to its schema. The key must start with the extension's name prefix (`hello.`), which keeps two extensions, and the editor, from writing the same key.

| Field | Type | Read as |
|---|---|---|
| `type` | `"boolean"`, `"integer"`, `"number"`, `"string"` | Required. Anything else is a warning ("no type this editor draws"). A `string` with `enum` is a choice |
| `enum` | string[] | With `type: "string"`, the values the setting may take |
| `default` | matching `type` | A boolean, a whole number, a number, a string, or one of `enum`. Defaults to `false`, `0`, `""` or the first `enum` value. A default of the wrong type is a warning and the setting is left out |
| `title` | string | The label on the Settings page. Defaults to the key without its prefix |
| `description` | string | The note under it |

What the editor does: the setting is a row of the Settings page under a section named after the extension, drawn by its type with its default and description; `set_setting` rejects a value of the wrong type. The value in force (the user's, or the default) is handed to the service in `initialize` and in the answer to `ray/getSettings`, and in `ray/didChangeSettings` when the service asked for the `settings` event. A key another extension loaded earlier already declared is a warning.

### mentions

```json
"mentions": [
    { "name": "hello-guide", "note": "how the Hello language is written", "file": "docs/guide.md" },
    { "name": "tone", "note": "how we write", "text": "Short sentences." },
    { "name": "todos", "note": "the TODOs of the file you are in", "dynamic": true }
]
```

| Field | Type | Read as |
|---|---|---|
| `name` | string | Required. What follows the `@`, without the `@`, no spaces, no slashes. `file`, `selection`, `git`, `problems` and `terminal` are the editor's own and cannot be taken |
| `note` | string | Shown next to the name in the `@` menu |
| `file` | string | A file inside the extension (relative, no leading `/`, no `..`), read once when the extension loads. Unreadable is a warning. Takes precedence over `text` |
| `text` | string | The text to send, when there is no `file` |
| `dynamic` | boolean | The content is asked of the service when the question is sent (`ray/resolveMention` with `{"name", "question", "path"}`). Requires a `service` |

A mention that is not dynamic and has neither a readable `file` nor a non-blank `text` is a warning ("sends nothing"). A name another extension already took is a warning. The `@` menu offers each mention with its note, and the core sends its content with the question before looking for a path of that name.

### tools

```json
"tools": [
    {
        "name": "count_words",
        "description": "How many words a file of the project has.",
        "read_only": true,
        "input_schema": { "type": "object", "properties": { "path": { "type": "string" } }, "required": ["path"] }
    }
]
```

Tools the service lends the agent; an extension without a `service` cannot have them (a warning).

| Field | Type | Read as |
|---|---|---|
| `name` | string | Required. Letters, digits, `_` and `-` only |
| `description` | string | Required: the model decides by it |
| `input_schema` | object | JSON Schema of the arguments. Defaults to `{"type": "object", "properties": {}}` |
| `read_only` | boolean | The service's word that the tool only reads, as an MCP server's `readOnlyHint`. It decides whether a read-only mode of the agent offers the tool; it does not spare the reader's consent — every call is asked about until the reader answers *Always* ([trust.md](trust.md#consent-for-programs-the-agent-calls)). Default `false` |

The model sees the tool as `ext__<id with dots as underscores>__<name>`, `ext__rayala_wordcount__count_words`; a full name longer than 64 characters is a warning. A call wakes the service and sends `ray/callTool` with `{"tool", "arguments"}`, with a 60 s deadline; the answer may be MCP's `{"content": [{"type": "text", "text"}], "isError"}` or `{"text"}`.

### sheets

```json
"sheets": [{ "id": "sqlite.database", "title": "SQLite Database", "kind": "table", "files": ["*.sqlite", "*.db"] }]
```

A sheet the editor draws and the extension's service fills with data (PLAN.md 9.4, F3a). Each entry:

| Key | Type | Meaning |
|---|---|---|
| `id` | string | Required. Starts with the extension's name and a dot, as a command's id does. |
| `title` | string | What the sheet is called while it waits for its first rows. Defaults to the id. |
| `kind` | string | `"table"` (default): rows of a file it claims. `"query"`: a text the reader writes over the rows of running it, opened by the service (`ray/openSheet`). `"web"`: a page of the extension's own (`html`), isolated, opened by the service. Anything else is a warning and the sheet is left out. |
| `files` | string[] | For a table: file-name patterns (`*` and `?`, case-insensitive, on the name) the sheet claims: such a file opens in it instead of as text or a binary. A query sheet claims none. |
| `language` | string | For a query: its syntax, a scope or an extension one claims (`"sql"`). |
| `html` | string | For a web sheet: its page, a file inside the extension's folder (`"ui/chart.html"`; no `/` at the start, no `..`), at most 1 MB. Missing or out of the folder is a warning and the sheet is left out. |

A web sheet's page runs in a frame sandboxed with scripts and nothing else: it cannot reach the window, the network or the disk, and loads nothing from anywhere (its CSP allows inline scripts and styles, and `data:` images and fonts). Put its script and its style in the file. It talks to its service with `ray.post(message)` and `ray.onMessage(fn)` ([services.md](services.md#web-sheets)), and the editor's theme reaches it as CSS variables on `:root`: `--fg`, `--bg`, `--panel`, `--panelhead`, `--border`, `--edge`, `--accent`, `--field`, `--outline`, `--danger`, `--warning`, `--font-mono`, `--font-ui`, kept up to date when the theme changes. `rayala.sqlite`'s `ui/chart.html` is the example.

The data comes from the service (`ray/tableRows`, [services.md](services.md#raytablerows-request)), so an extension whose service does not run — none, no `process` permission, no command for this machine — has its sheets left out with a warning. A claimed file opens in the sheet only in a trusted folder; in a restricted one it opens as it would without the extension. Opening the sheet wakes the service with `onSheet:<id>`.

### panels

```json
"panels": [
    { "id": "sqlite.schema", "title": "SQLite", "kind": "tree" },
    { "id": "sqlite.board", "title": "Board", "kind": "web", "html": "ui/board.html" }
]
```

A panel the editor draws and the extension's service fills — a tree — or the extension's own page — web —, shown as a section of the explorer (the left dock, under the folders and the symbols). Each entry:

| Key | Type | Meaning |
|---|---|---|
| `id` | string | Required. Starts with the extension's name and a dot. |
| `title` | string | The section's heading, in capitals as the editor's own are. Defaults to the id. |
| `kind` | string | `"tree"` (default) or `"web"`. Anything else is a warning and the panel is left out. |
| `html` | string | A web panel's page: a file inside the extension's folder, up to 1 MB, as a [web sheet](#sheets)'s. Required for `"web"`. |

A web panel is its page in the same isolated frame a web sheet has, over the panel's place in the dock; it talks to the service with `ray/viewMessage {panel, message}` and `ray/postMessage {panel, message}` ([services.md](services.md#web-sheets)). A tree's nodes come from the service a level at a time (`ray/treeChildren`, [services.md](services.md#raytreechildren-request)); like a sheet, it needs a service that runs, or it is left out with a warning. The panel is added after the editor's own panels, so the ones a saved session remembers keep their places, and it goes when the extension does. In a restricted folder it says the service does not run there. Opening it wakes the service with `onPanel:<id>`.

### formatters

What formats a file when the reader runs *Format Document* (and on save, with `lsp_format_on_save`): a program, or the extension's service.

```json
"formatters": [
    { "files": ["*.json", "*.jsonc"], "command": ["jq", "--indent", "2", "."] },
    { "files": ["*.js", "*.ts", "*.css"], "command": ["prettier", "--stdin-filepath", "${file}"] },
    { "files": ["*.sql"], "run": "service" }
]
```

| Field | Type | Read as |
|---|---|---|
| `files` | string[] | Required. Patterns of file names (`*` any run, `?` one character, case not counting), as a menu's `files` |
| `command` | string, string[], or object by `<platform>-<arch>` | The program and its arguments, written and found as a [service](#service)'s command is: on the reader's `PATH`, or inside the extension's folder, per platform. `${file}` in an argument is the file's path |
| `run` | `"service"` | Instead of `command`: the service formats it (`ray/formatDocument`, [services.md](services.md#rayformatdocument-request-5-s)) |

A program is given the text as the editor has it — saved or not — on stdin, in the open folder, and what it writes on stdout is the text formatted; it has 10 s and 16 MB (`host.ray`, `run_program`). One that exits with another code than 0 fails with the first line of its stderr, which the reader is told. It needs the `process` permission; one with `"run": "service"` needs a service that runs. Either is left out with a warning when it does not have what it needs, and so is one that names no `files`.

The editor makes the formatted text one edit, between what did not change at its start and at its end, so the caret stays where it was when the change is elsewhere. A file an extension formats is formatted by it, not by its language server: installing the formatter was the reader's choice. The first formatter whose `files` match the name wins. Like a service, a formatter runs only in a trusted folder.

### completions and hovers

What the extension's service adds to what the language server says about a file: rows of the completion list as one types, and a part of the card over a symbol.

```json
"completions": [{ "files": ["*.sql"] }],
"hovers": [{ "files": ["*.sql"] }]
```

`files` is required, patterns as a formatter's. Both are answered by the service (`ray/completion`, `ray/hover`, [services.md](services.md#raycompletion-and-rayhover-requests-5-s)), so each needs a service that runs, or it is left out with a warning. They do not replace the server: the list is the server's rows, the snippets and the extensions' rows together, and the card is the server's answer with each extension's part under it — or the extensions' parts alone where no server answers. Every extension that provides for the file is asked; one that does not answer within 4 s is left out. Only in a trusted folder.

### lsp

```json
"lsp": [
    {
        "id": "hello",
        "language_id": "hello",
        "extensions": ["hello", ".hi"],
        "command": ["bin/hello-ls", "--stdio"],
        "markers": ["hello.toml"],
        "initialization_options": { "strict": true },
        "install": "brew install hello-ls"
    }
]
```

One row of the language-server table per entry, placed ahead of the built-in rows, so an extension can take over a language the editor already knows.

| Field | Type | Read as |
|---|---|---|
| `id` | string | Required |
| `extensions` | string[] | Required, non-empty: the file extensions, with or without the dot, lower-cased |
| `command` | string, string[], or object by `<platform>-<arch>` | As in [service](#service): a program on `PATH`, one shipped relative to the extension's folder, or one per platform. None for this platform is a warning |
| `language_id` | string | The LSP language id. Defaults to `id` |
| `markers` | string[] | Files whose presence marks a project root |
| `initialization_options` | any | Passed as the server's `initializationOptions` |
| `install` | string | What to say when the program is not found |

Started only in a trusted folder. Inside a dev container a binary the extension ships does not exist there and is reported as any missing server is.

### mcp

```json
"mcp": [
    { "id": "jira", "command": ["bin/jira-mcp", "--quiet"], "env": { "JIRA_SITE": "https://acme.atlassian.net" } }
]
```

| Field | Type | Read as |
|---|---|---|
| `id` | string | Required |
| `command` | string, string[], or object by `<platform>-<arch>` | As in [service](#service). None for this platform is a warning |
| `env` | object of strings | Environment variables for the process; non-string values are skipped |

Added to the MCP servers from `Mcp.json`; the agents panel shows which extension a server comes from and offers the Extensions sheet instead of editing it. Started only in a trusted folder.

### keymaps, syntaxes, themes, color_schemes, snippets

These keys are accepted (and named on the card's "Contributes …" line) but their values are not read. The files themselves are what count: any `.sublime-keymap`, `.sublime-syntax`, `.sublime-theme`, `.sublime-color-scheme`, `.sublime-settings` or `.sublime-snippet` in the extension's folder (or archive) is found as `Packages/<id>/<path>`, as it would be in any package, whether or not the manifest mentions it. See ../sublime/syntaxes.md, ../sublime/keymaps.md, ../sublime/themes.md, ../sublime/color-schemes.md and ../sublime/snippets.md for how each is read. Listing them in `contributes` is optional and purely descriptive today.
