# Writing an extension

An extension is a folder in ray-sublime's `Extensions/` directory. At its simplest it is a Sublime package (a folder or a `.sublime-package` archive) with no manifest at all, and the editor picks up whatever files it holds: syntaxes, color schemes, themes, keymaps, settings, snippets. With an `extension.json` at its root it can also declare things the files cannot say (commands, settings with a schema, language servers, MCP servers, `@mentions`) and ship a program of its own, a *service*, that the editor starts on demand and talks to over JSON-RPC. This guide walks through both, using the three examples in `examples/extensions/` (the extensions this repository publishes, such as `rayala.sqlite`, are in `extensions/`), and says where every error ends up. To start one of your own in a repository of its own — with CI that builds it for every platform and publishes it — start from [ray-sublime-extension-template](https://github.com/ray-language/ray-sublime-extension-template), whose source is `templates/extension/` ([packaging.md](packaging.md#an-extension-in-a-repository-of-its-own)). The field-by-field reference is [manifest.md](manifest.md); the service protocol is [services.md](services.md).

## What an extension is

Each entry of the `Extensions/` folder is one extension (`src/ext/registry.ray`):

| On disk | What it is | Its id |
|---|---|---|
| `<id>/` with `extension.json` | A declared extension: the manifest says what it contributes, and may name a service | The `"id"` in the manifest, which must equal the folder's name |
| `<name>/` without `extension.json` | A *declarative* extension: a Sublime package, or any folder of resources. It contributes what its files do, nothing more | The folder's name |
| `<name>.sublime-package` | The same, zipped, as Package Control installs it | The file's name without the suffix |

Entries whose name starts with `.` are skipped. Extensions are loaded in name order, so the order in which two of them override each other does not depend on the disk.

Whatever an extension ships goes into the resource namespace as a package named after it, `Packages/<id>/…`, placed **above** the packages Package Control installed and **below** the user's own `Packages/User`. A keymap, a syntax, a color scheme or a snippet inside it is found exactly where one in any other package is, and the user can still override any single file of it from `Packages/User` (`src/resources.ray`, `tests/extensions_test.ray`). How each kind of Sublime file is read is covered in ../README.md (themes, color schemes, syntaxes, keymaps, snippets).

## Where extensions live

The folder is `Extensions/` under the editor's configuration folder. The Extensions sheet opens it for you: it is reached from the app menu (*Extensions…*), from the command palette (*Preferences: Extensions*), from the button on the Settings page, and from the agents panel. The sheet has:

- **Open Extensions Folder** reveals the folder in the system's file browser. Installing by hand is copying a folder in there.
- **Install from File…** / **Install from Folder…** read the manifest of a `.zip` or a folder *before* anything is written, show what it would run (a service, language servers, MCP servers) and the permissions it asks for, and then unpack it into `Extensions/<id>` (`src/ext/install.ray`).
- **Load from Folder…** loads an extension you are writing from where it is, without copying it (see [Developing](#developing-an-extension)).
- **Reload** reads every extension again and restarts every service.
- Two tabs, **Installed** and **Browse** (the index, see [packaging.md](packaging.md)).

Each installed extension is a card with its icon, name, version, description, what it contributes, the permissions it asks for, its errors and warnings, an *Enabled* checkbox, its state (*Loaded*, *Off* or *Not loaded*, plus the service's state when it has one) and *Uninstall* (or *Unload* for one loaded from a folder).

Turning an extension off writes its id to the `disabled_extensions` setting and rescans the packages at once: its files leave the resource namespace, its settings leave the Settings page, its service stops. Turning it on again is the same in reverse; no restart is needed (`tests/extensions_test.ray`).

## The layers

| Layer | What it is | Status |
|---|---|---|
| F1, declarative | The files the extension ships, plus the `contributes` object of its manifest: commands that run editor actions, menus, settings with a schema, language servers, MCP servers, static `@mentions`. Nothing of the extension runs inside the editor | Done |
| F2, a service | A program the extension ships (`"service"` in the manifest), started in the open folder the first time one of its activation events happens. It is told about files, answers commands, lends tools to the agent, resolves dynamic mentions, and can read files, apply edits, show diagnostics and decorations, set the status bar, and ask the user to pick or type something | Done |
| F3, UI in the page (JavaScript) | — | Not yet. `src/ext/host.ray` and `assets/js/extensions.js` have no way to run an extension's JavaScript; a `"ui"` field in the manifest is ignored |

The contribution point `status` is recognised by name and left out with a warning ("not read by this version yet"). `sheets` and `panels` are read: a table sheet the service fills, for the files whose name it claims, and a tree in the explorer ([manifest.md](manifest.md#sheets)).

## A first extension, step by step

The three examples build on each other. Copy any of them into `Extensions/` (or load it with *Load from Folder…*) to see it on the sheet; `make example-extension` builds the raylang programs for this machine.

### Step 1: a folder with a manifest

Pick an id: a publisher and a name, lower-case letters, digits and dashes, joined by a dot (`acme.jira`, `rayala.hello`). Make a folder with that exact name and put an `extension.json` in it:

```json
{
    "id": "rayala.hello",
    "name": "Hello",
    "version": "0.2.0",
    "description": "An example extension: the Hello language, its language server, and a greeting tool for the agent.",
    "engines": { "ray-sublime": "^0.1.0" }
}
```

`engines["ray-sublime"]` says which editor versions it was written for; an editor outside that range refuses to load it (an error), while an editor built from source (`dev`) loads everything. This is already a working extension. Drop a `Hello.sublime-syntax` next to the manifest and `.hello` files are highlighted: the syntax is found as `Packages/rayala.hello/Hello.sublime-syntax` without being named anywhere in the manifest.

### Step 2: declare what the files cannot say

`rayala.hello` (`examples/extensions/rayala.hello/extension.json`) adds a language server, an MCP server, a setting, a mention and a palette command:

```json
{
    "id": "rayala.hello",
    "name": "Hello",
    "version": "0.2.0",
    "icon": "icon.png",
    "description": "An example extension: the Hello language, its language server, and a greeting tool for the agent.",
    "engines": { "ray-sublime": "^0.1.0" },
    "activation": ["onLanguage:hello", "onMention:@hello-guide"],
    "permissions": ["process"],
    "contributes": {
        "lsp": [
            {
                "id": "hello",
                "extensions": ["hello"],
                "command": {
                    "macos-aarch64": ["bin/macos-aarch64/hello-ls"],
                    "macos-x86_64": ["bin/macos-x86_64/hello-ls"],
                    "linux-x86_64": ["bin/linux-x86_64/hello-ls"],
                    "linux-aarch64": ["bin/linux-aarch64/hello-ls"],
                    "windows-x86_64": ["bin/windows-x86_64/hello-ls.exe"]
                },
                "markers": ["hello.toml"]
            }
        ],
        "mcp": [
            {
                "id": "hello",
                "command": {
                    "macos-aarch64": ["bin/macos-aarch64/hello-mcp"],
                    "macos-x86_64": ["bin/macos-x86_64/hello-mcp"],
                    "linux-x86_64": ["bin/linux-x86_64/hello-mcp"],
                    "linux-aarch64": ["bin/linux-aarch64/hello-mcp"],
                    "windows-x86_64": ["bin/windows-x86_64/hello-mcp.exe"]
                }
            }
        ],
        "settings": {
            "hello.greeting": {
                "type": "string",
                "default": "Hello",
                "title": "Greeting",
                "description": "The word the greeting tool starts with."
            }
        },
        "mentions": [
            { "name": "hello-guide", "note": "how the Hello language is written", "file": "docs/guide.md" }
        ],
        "commands": [
            { "id": "hello.side_by_side", "title": "Hello: Two Columns", "action": "set_layout", "arg": "columns-2" }
        ]
    }
}
```

What the editor does with each part:

- **lsp**: one more row of the language-server table, ahead of the built-in ones, so `.hello` files are the language `hello` and the server in `bin/<platform>-<arch>/` is started for them. The command is per platform here because the server is a compiled binary; a program on `PATH` is just `["hello-ls", "--stdio"]`.
- **mcp**: an MCP server the agent can use, listed in the agents panel with the extension it comes from.
- **settings**: a row on the Settings page under the section *Hello*, typed, with its default and description. The key must start with the extension's name (the part of the id after the publisher) followed by a dot.
- **mentions**: `@hello-guide` in a question to the agent sends `docs/guide.md`, read once when the extension loads.
- **commands**: *Hello: Two Columns* in the command palette, running the editor action `set_layout` with the argument `columns-2`. The action must be one from [actions.md](actions.md); a command naming an unknown action is left out with a warning.

This extension has no `"service"`, so the `activation` list does nothing yet: activation events wake a service. They are kept so the same manifest works when a service is added.

### Step 3: a service

`rayala.wordcount` (`examples/extensions/rayala.wordcount/extension.json`) ships a program, written in raylang, that counts words:

```json
{
    "id": "rayala.wordcount",
    "name": "Word Count",
    "version": "0.1.0",
    "description": "An example service in raylang: counts the words of a file, on demand, on every save, and for the agent.",
    "engines": { "ray-sublime": "^0.1.0" },
    "activation": ["onCommand:wordcount.count"],
    "events": ["save"],
    "permissions": ["process"],
    "service": {
        "command": {
            "macos-aarch64": ["bin/macos-aarch64/wordcount"],
            "macos-x86_64": ["bin/macos-x86_64/wordcount"],
            "linux-x86_64": ["bin/linux-x86_64/wordcount"],
            "linux-aarch64": ["bin/linux-aarch64/wordcount"],
            "windows-x86_64": ["bin/windows-x86_64/wordcount.exe"]
        },
        "dev": ["ray", "run", "server/wordcount.ray"]
    },
    "contributes": {
        "commands": [
            { "id": "wordcount.count", "title": "Word Count: Count", "run": "service" }
        ],
        "menus": { "tab_context": ["wordcount.count"] },
        "tools": [
            {
                "name": "count_words",
                "description": "How many words a file of the project has, as the reader sees it (unsaved changes included).",
                "read_only": true,
                "input_schema": {
                    "type": "object",
                    "properties": { "path": { "type": "string", "description": "The file, relative to the project" } },
                    "required": ["path"]
                }
            }
        ]
    }
}
```

- **service.command** is written like an `lsp` command: a program on `PATH`, one shipped relative to the extension's folder, or an object by `<platform>-<arch>`. **service.dev** is used only when the extension is loaded from a folder for development: then the service runs from its sources with `ray run`, and no build is needed.
- **activation** is required for a service: a service with none is never started, and the sheet says so. Here the service wakes the first time *Word Count: Count* is run.
- **events**: `["save"]` asks to be told `ray/didSave` after every save. Events never start a service; they reach it only while it runs.
- **commands** with `"run": "service"` are answered by the service (`ray/runCommand`) instead of by an editor action. **menus** puts the command in the tab's context menu as well as in the palette; a menu may only name the extension's own commands.
- **tools** lends `count_words` to the agent, as an MCP server would. The model sees it as `ext__rayala_wordcount__count_words`; the service answers `ray/callTool`.

`rayala.todos` does the same in Node (`"service": { "command": ["node", "service.js"] }`: `node` is found on `PATH`, `service.js` is resolved to the extension's folder because it names a file there), puts its command in the editor's context menu, and adds a *dynamic* mention, `{ "name": "todos", "dynamic": true }`, that the service answers when the question is sent.

The messages a service receives and may send, with their shapes, are in [services.md](services.md).

## Loading and activation

An extension is read when the editor starts and whenever the packages are rescanned: an extension turned on or off, installed, uninstalled, loaded or unloaded for development, or *Reload*. Reading the manifest produces either a usable manifest with zero or more warnings, or errors:

- **Errors** keep the whole extension out: no `id`, an id that is not well formed, an id that differs from the folder's name, an `engines` range this editor is outside, a manifest that does not parse. The card says *Not loaded*.
- **Warnings** leave one part out and use the rest: an unknown activation event, permission, event or contribution point; a contribution that cannot be used (a command without a title, a setting with the wrong default, a mention naming a file that is not there, a service with no command for this platform…).

An extension that loads is *active* unless it is in `disabled_extensions`. Only active extensions contribute anything.

A service is started lazily, in the open folder as its working directory, the first time one of its activation events happens (`src/ext/host.ray`, `src/session.ray`):

| Event | When it happens |
|---|---|
| `onStartup` | When the services are first told to the host (window start), and again when the open folder changes |
| `onFolder:<file>` | Same moments, when `<file>` exists at the root of the open folder |
| `onLanguage:<language>` | When a file of that language opens: the id the language-server table gives it, or its file extension when the table has none |
| `onCommand:<id>` | When the command `<id>` (one with `"run": "service"`) is run |
| `onMention:@<name>` | When a question mentioning the dynamic `@<name>` is sent |

On start the service gets `initialize` (editor name, folder, platform, the events it asked for, its settings), then `initialized` and `ray/activate` with the event. A service that crashes is restarted after 1 s, 2 s, 4 s… up to a minute; after five crashes in a row it is left stopped and the card says *failed*. Each request the editor makes has a deadline (5 s; 60 s for a tool call), after which it is cancelled and reported as failed.

None of this happens in a folder that is not trusted: in a restricted (or not yet decided) folder no service, no extension language server and no extension MCP server is started, a service command is refused with "this folder is not trusted", and dynamic mentions are not resolved. Trust is a decision per folder, kept in `trust.json`; see [trust.md](trust.md).

## Where problems are reported

- **The Extensions sheet**: every error and warning of an extension is on its card, errors in red, under its description. The state reads *Not loaded* when there are errors, *Loaded* or *Off* otherwise, and `· service starting` / `running` / `restarting` / `failed` / `stopped` for one with a service that has been woken.
- **Install from File / Folder** refuses a manifest with errors before writing anything, and shows its warnings in the confirmation.
- **The Output panel**: what a service writes to stderr goes there, under the extension's name, as a language server's output does. The same is true of a service that could not be started ("could not start …").
- **The command line**: `ray-sublime --check-extension <folder>` says what the editor would, without a window: the extension's id and version, every error and warning, what it contributes, and for which platforms its service is built. It reads the folder as *Load from Folder…* does and gathers its contributions as installed (the built programs, not `dev`). The exit code is 1 with an error, 2 with warnings only, 0 when it is clean, so a CI step can refuse either (`src/ext/check.ray`).
- **The Output panel, for the manifest too**: every error and warning goes there as `extension <id>: <problem>` (`src/session.ray`, `extension_problems`). All of them are said each time a window's page loads; on a rescan, only the ones that were not there before, so turning another extension on does not repeat them. Everything an extension says there is on the panel's **Extensions** channel: the picker in the panel's bar shows that alone, apart from the language servers, Claude Code, the dev container and the problems.

## Developing an extension

Rather than copying your folder into `Extensions/` after every change, load it from where it is:

1. Extensions sheet → **Load from Folder…** (or *Extensions: Load from Folder…* in the palette) and pick the folder (it must hold an `extension.json`). This writes its path to the `dev_extensions` setting in the editor's own settings file; the list can also be edited there by hand.
2. The folder may be called anything: its id is what the manifest says. It takes the place of an installed extension of the same id, so the one being developed is the one that runs.
3. If the manifest has `"service": { "dev": [...] }`, the service is run with that command (for example `["ray", "run", "server/main.ray"]`) instead of the built one. `dev` is ignored for anything not loaded this way.
4. After editing, press **Reload** (*Extensions: Reload* in the command palette; the protocol request is `extensions_reload`): every manifest and file is read again and every service is stopped and started afresh, so a service picks up its newest build or sources.
5. The card of a dev extension shows **Unload** instead of *Uninstall*: it is taken off the list and out of `dev_extensions`, and its folder is never deleted. A folder that has gone, or whose manifest cannot be read, is still listed with the problem so it can be unloaded.

A note on the file format: `extension.json` is read with the same relaxed JSON reader as Sublime's own files, so `//` and `/* */` comments and trailing commas are accepted everywhere a manifest is read: on load, on *Install* and under *Load from Folder…*. The schema file is strict JSON, since validators are.

## Reference

- [manifest.md](manifest.md): every field of `extension.json`, and [extension.schema.json](extension.schema.json) for editors and validators.
- [services.md](services.md): the JSON-RPC protocol between the editor and a service.
- [trust.md](trust.md): folder trust and what the permissions mean.
- [actions.md](actions.md): the editor actions a `commands` entry may name.
- [packaging.md](packaging.md): zipping, the install record and the index.
- ../README.md: the index, with how themes, color schemes, syntaxes, keymaps and snippets are read.
