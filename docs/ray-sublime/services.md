# Services: the protocol between an extension's program and the editor

An extension that needs code of its own ships a **service**: one program, named in `extension.json` under `"service"`, that the editor starts the first time one of the extension's activation events happens and keeps running, one process per window. The service speaks JSON-RPC 2.0 over its stdin/stdout with the language servers' `Content-Length` framing, so it can be written in any language with any LSP library. The editor sends it `initialize`, the event that woke it, its commands, the file events it asked for, the agent's tool calls and dynamic `@mention` questions; the service reads files through the editor, edits them, marks problems, puts a word in the status bar, asks the reader to pick or type, and runs editor actions. Everything here is read from `src/ext/host.ray` (the process and the wire), `src/session.ray` (what each message means in the window), `src/ext/contrib.ray` and `src/ext/manifest.ray` (the manifest), and the two example services. The manifest as a whole is in [manifest.md](manifest.md); folder trust in [trust.md](trust.md); the editor actions a service may run in [actions.md](actions.md); a walkthrough in [guide.md](guide.md).

## Declaring a service

### The `service` object

```json
{
    "id": "rayala.todos",
    "activation": ["onCommand:todos.find", "onMention:@todos"],
    "events": ["save"],
    "permissions": ["process"],
    "service": { "command": ["node", "service.js"] }
}
```

| Field | Type | Meaning |
|---|---|---|
| `service.command` | `string`, `[string]`, or an object `{ "<platform>-<arch>": [string] }` | The program and its arguments. An object is keyed by `"${platform()}-${arch()}"` (`macos-aarch64`, `linux-x86_64`, `windows-x86_64`, …); the key for this machine is taken, and an extension with no key for it has no service here. |
| `service.dev` | `[string]` | Used only when the extension was loaded from a folder with *Extensions: Load from Folder…* (a "dev" extension); then it replaces `command`, e.g. `["ray", "run", "server/wordcount.ray"]`. Ignored for an installed extension. |
| `service.protocol` | integer | The version of this protocol the program was written for; `1` when absent. See [Versions and capabilities](#versions-and-capabilities). |

Only `command`, `dev` and `protocol` are read (`src/ext/contrib.ray`, `service_of`). There is no `cwd` and no `env` field: the working directory is the open folder (below) and the environment is the editor's own, inherited, except `PATH` (next). A `"service"` that is not an object is a manifest warning and the extension has no service.

How the command is resolved (`contrib.ray`, `service_of`; `src/lsp/servers.ray`, `command_for_here`, `own_file`):

- The first element is the program. If it contains a `/` and is not absolute, it is taken relative to the extension's folder (`bin/macos-aarch64/wordcount` becomes `<extension folder>/bin/macos-aarch64/wordcount`). A bare name (`node`, `python3`) is found the way a language server is: on the editor's `PATH` and, for an app opened from Finder or the Dock (which is given `/usr/bin:/bin:/usr/sbin:/sbin` only), on the reader's shell's `PATH` (`shell_environment`) and in the places tools install themselves into. On macOS and Linux the program is started with that `PATH`, its own folder first, so a script it runs with `#!/usr/bin/env node` finds node too (`servers.launch_here`). On Windows the name is left to the system.
- Every other element is an argument. One that names a file inside the extension's folder (`service.js`) is rewritten to that file's absolute path, because the process does not run in the extension's folder. An argument starting with `-` or `/` is passed as is.

An extension whose service has no `activation` event is reported ("its service has no activation events, so nothing would start it") and has no service: nothing would ever start it.

### Activation events

The service is started the first time one of these happens, never before (`host.ray`, `handle`, kind `activate`):

| Event | When the session sends it |
|---|---|
| `onStartup` | When the window's services are (re)told to the host: at start, after *Extensions: Reload*, when trust changes, and after the open folder changes. |
| `onFolder:<file>` | Same moments as `onStartup`, when `<open folder>/<file>` exists. |
| `onLanguage:<language>` | When a file of that language is opened. The language is the LSP table's id for the file, or, when the table has none, the file's extension without the dot (`a.svc` → `svc`). |
| `onCommand:<id>` | When one of the extension's `"run": "service"` commands is run. |
| `onMention:@<name>` | When a question to the agent names one of the extension's dynamic mentions. |
| `onSheet:<id>` | When one of the extension's sheets asks for rows (it is opened, paged, sorted). |
| `onPanel:<id>` | When one of the extension's panels asks for nodes (it is shown, a node is opened). |

The manifest accepts those forms and `onTool:<tool>` (`manifest.ray`, `known_activation`); anything else is a warning and is dropped. Each time an activation event happens the session sends it to the host, which starts the service if it is not running and then tells it `ray/activate` (every time, running or not). When a tool of the extension is called the session sends `onTool:<tool>`, which starts the service like any other.

### Events

`"events"` lists what the service wants to be told about files and settings while it runs. Known values (`manifest.ray`, `known_events`): `open`, `save`, `close`, `change`, `selection`, `settings`. Nothing that is not listed is sent. Events never start a service: one that is not running is not told. `"events"` on an extension with no `"service"` is a warning.

### Where it is listed in the manifest's other points

- `contributes.commands`: an entry with `"run": "service"` (and no `"action"`) is routed to the service as `ray/runCommand`. It may be placed in `contributes.menus` (`tab_context`, `file_context`, `editor_context`).
- `contributes.tools`: each entry (`name`, `description`, `input_schema`, `read_only`) is a tool the agent can call; the service answers it as `ray/callTool`. Needs a service.
- `contributes.mentions`: an entry with `"dynamic": true` is answered live by the service as `ray/resolveMention`. Needs a service.

## Lifecycle

### Start

The process is spawned with stdin, stdout and stderr piped, with the open folder as its working directory when there is one (`host.ray`, `start`). The first thing it receives is the `initialize` request. Until the service answers it, everything else the editor wants to send (activation, notifications, requests) is queued and written right after `initialized`.

### Stop

A service is stopped when the window closes, when the extension is disabled, uninstalled or unloaded, when the open folder changes (every service of the window stops and starts again in the new folder on its next activation), when the folder becomes restricted, when the extension's spec changes (program, arguments, events or activation), and on *Extensions: Reload*. Stopping (`host.ray`, `stop`): if the service has finished `initialize`, it is sent a `shutdown` request and an `exit` notification; 50 ms later the process is killed and reaped. Requests still waiting are answered as failed ("`<id>`'s service stopped").

A change to the extension's settings does not restart it; the service is told (`ray/didChangeSettings`) if it asked for `settings`. Either way the host keeps the new values, so a service started again after a crash gets them in `initialize`, not the ones it first started with.

### Crashes

When the process exits on its own or cannot be started (`host.ray`, `crashed`): every pending request is failed, the crash is counted, and the service is started again after 1 s, then 2 s, 4 s, 8 s… up to 60 s (`backoff_ms`). When it starts again it is told `ray/activate` again for every event that woke it before. After five crashes in a row it is left stopped, the Output panel says "`<id>`: stopped after crashing 5 times in a row; it is not started again", and the Extensions sheet shows `service failed`; a request made of it then fails with "`<id>`'s service stopped after crashing 5 times: `<last stderr line>`". Running for 60 s without dying resets the count. *Extensions: Reload* starts it afresh.

### Deadlines

Every request the editor makes has a deadline: 5 s, or 60 s for `ray/callTool` (`DEADLINE_MS`, `TOOL_DEADLINE_MS`). Past it, the host sends the service `$/cancelRequest` with `{"id": <the request's id>}` and answers the editor with the error "`<id>`'s service took too long to answer". A late answer is ignored. Requests the service makes of the editor have no deadline on the editor's side; a `ray/quickPick` waits for the reader.

Work that takes longer says so: a `ray/progress` that names the request (`"request": <its id>`) gives it its whole deadline again, every time one arrives (`host.ray`, `progressed`). A query that reports every few seconds is waited on as long as it keeps reporting, and the reader, who sees it in the status bar, can cancel it.

### Trust

Services run only in a trusted folder (`src/trust.ray`; `session.ray`, `service_specs`). In a restricted or undecided folder the host is told there are no services at all, so none starts and running ones stop; the extension's `"run": "service"` commands are not offered in the palette or the menus and running one is refused ("this folder is not trusted, so `<id>`'s service does not run here"); its tools are not offered to the model; and a dynamic mention sends the model the line "(this folder is not trusted, so `<id>`'s service does not run here)". A window with no folder open counts as trusted. See [trust.md](trust.md).

### Permissions

A service declares `"permissions": ["process"]`; `network`, `network:<host>` and `files` are the other names the manifest knows (`manifest.ray`, `known_permission`; an unknown one is a warning). What the code does with them today: they are validated, shown to the reader before an install and before an update that asks for more than the installed version had, and checked against what the index declared (`src/ext/index.ray`, `more_permissions`). Two are enforced on what the editor does: without `process` the service is not started (`contrib.ray`, `gather`; the extension gets a warning, on its card and in Output), and without `files` `ray/applyEdits` edits only open files (below). Beyond that the process gets the editor's environment and network as any child process does: `network` is a declaration, and nothing stops a program from reading or writing files itself. The gate that decides whether a service runs at all is folder trust. Declare `process` whenever the extension has a service.

## Transport

- stdio: the editor writes to the service's stdin and reads its stdout. stderr is for logging (below).
- Framing: each message is `Content-Length: <bytes>\r\n\r\n<body>`; the body is UTF-8 JSON (`src/lsp/client.ray`, `frame`, `take_message`). Other headers are ignored; only `Content-Length` matters.
- JSON-RPC 2.0: a request has `jsonrpc`, `id`, `method`, `params`; a notification has no `id`; an answer has `id` and either `result` or `error`.
- Ids: the editor's requests use integers starting at 1 and counting up for the life of the process (`initialize` is usually 1); the service answers them under that same integer, and an answer under any other id is ignored. The service's own requests to the editor may use an integer or a string id, as JSON-RPC allows; the editor's answer comes back under exactly that id (`host.ray`, `id_text`). A message with no `id`, or with `"id": null`, is a notification and is never answered. A service's message without `method` is treated as an answer; one with `method` is passed to the session as a call. A call still unanswered when the service restarts is dropped: its answer would reach a process that never asked.
- Errors: an error answer is `{"jsonrpc": "2.0", "id": …, "error": {"code": …, "message": …}}`; the editor reads the `message` and passes the whole `error` object through. The editor's own error codes are `-32601` (method not supported), `-32602` (bad params), `-32001` (the operation failed). Errors made by the host itself (not running, stopped, took too long) carry only `message`.
- A body the editor cannot parse as JSON is dropped silently (`host.ray`, `heard`).
- `params` the editor sends are always an object (`{}` when there is nothing).

## Messages from the editor to the service

### `initialize` (request)

Sent once per process start, before anything else.

| Param | Type | Meaning |
|---|---|---|
| `protocol` | integer | The version of this protocol spoken with this service: the one its manifest asked for (`service.protocol`, 1 when absent). |
| `editor` | object | `{"name": "ray-sublime", "version": "0.1.25"}`: the editor's name and version. |
| `capabilities` | object | `{"requests": [...]}`: every method the service may send that the editor answers (`ray/readFile`, `ray/applyEdits`…). Any other is answered with `-32601` "not supported". |
| `folder` | string | The open folder; `""` when none. |
| `platform` | string | `"<platform>-<arch>"`, e.g. `"macos-aarch64"`. |
| `events` | [string] | The `events` of the manifest, as accepted. |
| `settings` | object | The extension's declared settings with the values in force (`{"svc.level": 2}`); `{}` when it declares none. |

```json
{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
    "protocol": 1, "editor": {"name": "ray-sublime", "version": "0.1.25"},
    "capabilities": {"requests": ["ray/readFile", "ray/applyEdits", "…"]}, "folder": "/Users/me/project",
    "platform": "macos-aarch64", "events": ["save", "settings"], "settings": {"svc.level": 2}}}
```

Reply with any result; the examples answer `{"capabilities": {}}`. The host only checks that an answer with that id arrived: what a service handles is already said by its manifest (its contributions and `events`), which is what decides what the editor sends it. Then it sends the `initialized` notification (`params: {}`) and everything that was queued, and the Extensions sheet shows `service running`.

### Versions and capabilities

Two things say what a service and the editor can count on from each other (`src/ext/host.ray`, `PROTOCOL`, `editor_methods`; `src/ext/contrib.ray`, `protocol_of`):

- **The protocol version**, a whole number. This page describes version 1. It goes up only when something a service relies on changes meaning or goes away; then the editor keeps speaking the older versions it still supports (from `OLDEST_PROTOCOL` to `PROTOCOL`, today 1 to 1). A service declares the version it was written for in its manifest, `"service": {"protocol": 1}`, and is told it again in `initialize`. One that asks for a version this editor does not speak is not started; its card says whether ray-sublime or the extension needs updating. Because it is in the manifest, this is known before the program is ever run.
- **The capabilities**, for what is *added* within a version. A new method the editor answers appears in `initialize`'s `capabilities.requests`; it does not raise the version. A service that wants to use a method newer than the ones on this page checks that it is listed first, and does without it, or says so, when it is not.

`engines` in the manifest is a different thing: the editor versions the extension as a whole was made for (its contribution points, the actions it names). It is checked when the extension loads and when an install is chosen from the index.

### `ray/activate` (notification)

| Param | Type | Meaning |
|---|---|---|
| `event` | string | The activation event, e.g. `"onStartup"`, `"onFolder:svc.toml"`, `"onLanguage:svc"`, `"onCommand:todos.find"`, `"onMention:@todos"`, `"onTool:list_todos"`. |

```json
{"jsonrpc": "2.0", "method": "ray/activate", "params": {"event": "onCommand:todos.find"}}
```

Sent on every activation, including when the service is already running (so a command run always arrives as `ray/activate` then `ray/runCommand`), and again after a restart for each event that woke it before.

### `ray/tableRows` (request, 5 s)

A page of rows for one of the extension's table sheets ([manifest.md](manifest.md#sheets)). Asked when the sheet opens, and again for another page, another sort or another choice; the editor draws what comes back.

| Param | Type | Meaning |
|---|---|---|
| `sheet` | string | The sheet's id (`"sqlite.database"`). |
| `path` | string | The file the sheet shows. |
| `choice` | string | What the reader picked in the sheet's selector; `""` the first time. |
| `offset` | int | The first row wanted, from 0. |
| `limit` | int | How many rows (the page asks 200; at most 1000). |
| `sort` | object | Optional. `{"column", "descending"}`: a column name, from the columns the service gave. Absent: in the service's own order. |
| `query` | string | For a query sheet: what the reader ran (the selection, or all the text). `""` for a table sheet. |
| `context` | string | For a query sheet: the `context` it was opened with (`ray/openSheet`), say the database it runs against. |

```json
{"jsonrpc": "2.0", "id": 21, "method": "ray/tableRows", "params": {"sheet": "sqlite.database", "path": "/Users/me/project/shop.sqlite", "choice": "customers", "offset": 0, "limit": 200, "sort": {"column": "name", "descending": true}}}
```

Result:

| Field | Type | Meaning |
|---|---|---|
| `columns` | [object or string] | Each `{"name", "type"?}` (a bare string is a name). The type is shown as the header's tooltip. |
| `rows` | [[string or null]] | The page's rows, a cell per column; `null` is drawn as NULL. |
| `total` | int | Optional. How many rows there are in all; the sheet shows "201–400 of 1234" and knows the last page. Without it, a page shorter than asked is the last. |
| `choices` | [string] | Optional. A selector over the table (the tables of a database); empty or absent, no selector. |
| `choice` | string | Optional. Which one this is, when the request's `choice` was empty or unknown. |

An error answer is shown in the sheet in place of the rows. A row double-clicked is shown whole in a detail (every column's name and value), by the editor alone. Sorting and paging are the service's to do, where the data is: the editor only asks. Do not put a `sort.column` into SQL without checking it is one of the columns you gave. `rayala.sqlite` is the example (`server/sqlite.ray`, `table_rows`).

### `ray/treeChildren` (request, 5 s)

The children of a node of one of the extension's tree panels ([manifest.md](manifest.md#panels)), or its top level. Asked when the panel is first drawn, when a node is opened for the first time, and again after `ray/refreshPanel`. What came back is kept: closing and opening a node, or a redraw of the window, does not ask again.

| Param | Type | Meaning |
|---|---|---|
| `panel` | string | The panel's id (`"sqlite.schema"`). |
| `node` | string or null | The node whose children are wanted, by the id the service gave it; `null` for the top level. |

Result: `{"nodes": [...]}`, each:

| Field | Type | Meaning |
|---|---|---|
| `id` | string | Required. The service's own name for the node; it comes back as `node`, and in a command's context. Make it say what the node is (`"table\u0001/p/shop.sqlite\u0001customers"`). |
| `label` | string | What is shown. Defaults to the id. |
| `detail` | string | Optional. Shown dimmer beside the label (`"table · 3 rows"`). |
| `expandable` | boolean | Whether it has children to ask for. Default `false`. |
| `command` | string | Optional. One of the extension's commands, run when the node is clicked, with `{"panel", "node"}` as its context (`ray/runCommand`). A node without one opens and closes on a click; one with both opens and runs it. |

An error answer is shown in the panel in place of the nodes.

### `ray/runCommand` (request, 5 s)

One of the extension's `"run": "service"` commands, run from the palette, a menu or a keymap.

| Param | Type | Meaning |
|---|---|---|
| `command` | string | The command id (`"todos.find"`). |
| `context` | object | Where it was run from. `path` (string): the file, when run from a tab, the side bar, or an editor with a file. `selection` (object, only from the editor or the palette with a focused editor): `{"start": {"line", "character"}, "end": {"line", "character"}, "text"}`, zero-based. `{}` when there is neither. |

```json
{"jsonrpc": "2.0", "id": 7, "method": "ray/runCommand", "params": {
    "command": "todos.find",
    "context": {"path": "/Users/me/project/notes.md",
                "selection": {"start": {"line": 3, "character": 0}, "end": {"line": 3, "character": 12}, "text": "TODO: ship it"}}}}
```

Reply: `{"result": null}` (any result is ignored). An error is shown in the Output panel as "`<command title>` failed: `<message>`". Nothing is shown on success.

The reply has 5 s, and a command that asks the reader something (`ray/quickPick`, `ray/input`) waits as long as they take, so it would be "took too long" before they chose. Reply first, then ask: the command is done as far as the editor is concerned, and the questions are requests of the service's own, which have no deadline. `rayala.sqlite` does this (`server/sqlite.ray`, `heard`). An error found after replying goes to the Output panel with `ray/showMessage`.

### `ray/didOpen`, `ray/didSave`, `ray/didClose`, `ray/didChange` (notifications)

Sent only to services whose `events` include `open`, `save`, `close` or `change` respectively, and only while they run. Not sent for `ray://` sheets.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file's absolute path. |
| `language` | string | The LSP table's language id for the file, `""` when it has none. |

```json
{"jsonrpc": "2.0", "method": "ray/didSave", "params": {"path": "/Users/me/project/notes.md", "language": ""}}
```

No text or version travels with them: read the file with `ray/readFile`. `ray/didChange` is held back by the host until the file has been still for 300 ms (`CHANGE_QUIET_MS`), one message per file, and any other file notification (a save, an open) flushes the held changes first, so a save is never told before the typing that came first.

### `ray/didChangeSelection` (notification)

Sent to a service whose `events` include `selection`, when the reader's main selection moves in a file, or an editor with a file takes the focus.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file's absolute path. |
| `language` | string | As in the file notifications above. |
| `selection` | object | `{"start": {"line", "character"}, "end": {"line", "character"}, "text"}`, zero-based, characters in UTF-16 units, the same shape as a command's `context.selection`. `text` is cut at 65 536 characters, and then `"truncated": true` is added. |

```json
{"jsonrpc": "2.0", "method": "ray/didChangeSelection", "params": {"path": "/Users/me/project/notes.md", "language": "", "selection": {"start": {"line": 3, "character": 0}, "end": {"line": 3, "character": 12}, "text": "TODO: ship it"}}}
```

The page owns the caret, so it is the page that sends it (`assets/js/extensions.js`, `extSelectionMoved`), and only while a running extension asked for `selection`: the core tells the page so whenever the list of services changes (`selection_wanted`, `rayExtSelectionWanted`). It is sent once the caret has rested for 300 ms, so a drag or a held arrow key is one message, and the same selection is never sent twice in a row. Only the main selection travels; extra carets are not told. Like the other file notifications, it releases the `ray/didChange` held back first, so a service never hears about a selection before the typing that made it.

### `ray/didChangeSettings` (notification)

Sent when one of the extension's declared settings changes, to a service whose `events` include `settings`.

| Param | Type | Meaning |
|---|---|---|
| `settings` | object | Every declared key with its value in force, as in `initialize`. |

```json
{"jsonrpc": "2.0", "method": "ray/didChangeSettings", "params": {"settings": {"svc.level": 7}}}
```

### `ray/callTool` (request, 60 s)

The agent called one of the extension's tools. The model sees it as `ext__<extension with dots as underscores>__<tool>` (`ext__rayala_todos__list_todos`) and the call goes through the same card and consent as an MCP tool. Every call is asked about until the reader answers *Always*, a `read_only` tool too: that is the extension's own word ([trust.md](trust.md#consent-for-programs-the-agent-calls)).

| Param | Type | Meaning |
|---|---|---|
| `tool` | string | The tool's name as in the manifest (`"list_todos"`). |
| `arguments` | object | The model's input, matching `input_schema`. |

```json
{"jsonrpc": "2.0", "id": 12, "method": "ray/callTool", "params": {"tool": "list_todos", "arguments": {"path": "notes.md"}}}
```

Reply shapes the editor understands (`session.ray`, `tool_answer`):

- MCP's: `{"content": [{"type": "text", "text": "…"}, …], "isError": false}` — the `text` parts are joined with newlines; `isError: true` marks the call failed.
- `{"text": "…"}`.
- A plain string, or any other JSON (stringified).
- An error answer: the model is told the message and the call is marked failed.

### `ray/formatDocument` (request, 5 s)

Sent when the reader formats a file that one of the extension's `formatters` with `"run": "service"` formats (*Format Document*, or a save with `lsp_format_on_save`). The service is woken with `onFormat` when it is not running (and told `ray/activate` then); a running one is not told again on every format.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file's absolute path. |
| `text` | string | Its text as the editor has it, saved or not. |
| `options` | object | `{"tab_size": 4, "insert_spaces": true}`: the sheet's indentation. |

Result: `{"text": "…"}`, the whole text formatted, or `null` when there is nothing to change. The editor turns the text into one edit where it differs. An error is shown to the reader as "`<id>` could not format it: `<message>`".

### `ray/completion` and `ray/hover` (requests, 5 s)

Sent as the reader types (`ray/completion`) or rests the pointer on a word (`ray/hover`) in a file the extension's `completions` or `hovers` name. The service is woken with `onCompletion` or `onHover` when it is not running; one that is is not told again. Answer quickly: the page waits 4 s, and a completion is asked on every key.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file's absolute path. |
| `line`, `character` | integer | The caret (completion) or the pointer (hover), zero-based, the character in UTF-16 units as in LSP. |
| `line_text` | string | The text of that line, as the editor has it. The rest of the file is `ray/readFile`'s. |

`ray/completion` result: `{"items": [{"label": "SELECT", "detail": "keyword", "kind": "keyword", "insert": "SELECT ", "documentation": "…"}]}`. `label` is required and is what the typed word is matched against; `insert` replaces the word being typed (the label when absent); `kind` is one of CodeMirror's row types (`keyword`, `function`, `variable`, `type`, `property`, `text`…). The rows join the server's in one list.

`ray/hover` result: `{"contents": "markdown"}`, shown as a part of the card under the server's answer, or alone where no server answers. `null`, an empty `contents` or an error adds nothing.

### `ray/resolveMention` (request, 5 s)

A question to the agent named one of the extension's `"dynamic": true` mentions. The question waits until every dynamic mention in it has answered (or failed, or timed out), then goes to the model with the answers.

| Param | Type | Meaning |
|---|---|---|
| `name` | string | The mention's name without `@` (`"todos"`). |
| `question` | string | The whole text the reader wrote. |
| `path` | string | The active file's path; `""` when none. |

```json
{"jsonrpc": "2.0", "id": 13, "method": "ray/resolveMention", "params": {"name": "todos", "question": "plan it: @todos", "path": "/Users/me/project/notes.md"}}
```

Reply: `{"text": "…"}`, or a plain string; any other result is stringified. An error becomes "(`<id>` could not say: `<message>`)" in the model's context; no answer at all becomes "(`<id>` did not answer)".

### `shutdown` (request) and `exit` (notification)

As in LSP. `shutdown` carries no params; the host does not wait for its answer. The process is killed 50 ms after `exit`.

### `$/cancelRequest` (notification)

`{"id": <request id>}` for a request past its deadline, or one whose progress the reader cancelled. The service may stop working on it; its answer, if any, is ignored.

### `ray/cancelProgress` (notification)

`{"token": <the token>}`: the reader pressed × on a `ray/progress` the service said was `cancellable`. The service stops that work. If the progress named a request, the editor has already given up on it (`$/cancelRequest` follows, and the request is answered "cancelled"); otherwise it is the service's to end, with or without a last `ray/progress` `done`.

## Messages from the service to the editor

A request gets an answer with the same id; a notification (no id) is acted on but never answered. Any `ray/` method not listed here is answered `{"error": {"code": -32601, "message": "not supported: <method>"}}`. Paths a service names may be absolute or relative to the open folder (`session.ray`, `ext_path`).

### `ray/readFile` (request)

The text as the reader sees it: the editor's buffer when the file is open, unsaved changes included; the disk otherwise.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file. |

Result:

| Field | Type | Meaning |
|---|---|---|
| `text` | string | The whole text. |
| `open` | bool | Whether the file is open in the window. |
| `modified` | bool | Whether the open file has unsaved changes (`false` when not open). |

```json
{"jsonrpc": "2.0", "id": 3, "method": "ray/readFile", "params": {"path": "notes.md"}}
{"jsonrpc": "2.0", "id": 3, "result": {"text": "hello\nTODO: write more\n", "open": true, "modified": true}}
```

Errors: `-32602` "which file?" for an empty path; `-32001` "cannot read `<path>`: `<why>`".

### `ray/applyEdits` (request)

Edits to one or more files, and file operations. A file that is open is changed in its editor, all its edits as one step that one undo takes back; one that is not open is changed on disk. Only files inside the open folder (a rename's `new_path` too); with no folder open every edit is refused. Changing the disk — an edit to a file that is not open, or any file operation — needs the `files` permission: without it the whole request is refused before anything is done ("`<id>` does not declare the "files" permission, so it can change only open files, not `<path>`").

| Param | Type | Meaning |
|---|---|---|
| `edits` | [object] | Each a text edit: `path` (string), `range` (`{"start": {"line", "character"}, "end": {"line", "character"}}`, zero-based), `text` (string, the replacement; `""` deletes) — or a file operation: `op` (`"create"`, `"rename"` or `"delete"`), `path`, and for a rename `new_path`; options as LSP's `WorkspaceEdit` has them, `overwrite` and `ignore_if_exists` for create and rename, `recursive` and `ignore_if_not_exists` for delete (all booleans, off by default). |

The list is taken in order: the text edits between two operations go in together, so a file can be created and then written to, or edited and then renamed. Ranges are positions in the text before any of the edits of that run: for a closed file they are applied last to first; for an open file they are applied as one transaction. Two overlapping edits to a closed file are refused ("two edits to `<path>` overlap"). A create or a rename onto a file that exists is refused ("`<path>` exists already") unless `overwrite` replaces it or `ignore_if_exists` skips it; a delete of what is not there is refused ("`<path>` is not there") unless `ignore_if_not_exists` skips it, and a folder with something in it needs `recursive`. An open tab follows a renamed file and closes with a deleted one. Every path is checked before anything is done, so a refused list leaves the files as they were — but an error in the middle of applying it (a file that could not be written) leaves what came before it done.

```json
{"jsonrpc": "2.0", "id": 4, "method": "ray/applyEdits", "params": {"edits": [
    {"path": "notes.md", "range": {"start": {"line": 0, "character": 0}, "end": {"line": 0, "character": 5}}, "text": "Hello"}]}}
{"jsonrpc": "2.0", "id": 4, "result": {"applied": true}}
```

Errors (`-32001`): "`<path>` is not in the open folder", "cannot read `<path>`: …", "an edit to `<path>` ends before it starts", "two edits to `<path>` overlap", "`<path>` exists already", "`<path>` is not there", "`<path>` is not empty", "cannot create/rename/remove `<path>`: …". Edits to an open file are handed to the page; the service gets `{"applied": true}` before the page applies them, and a failure there goes to the Output panel, not to the service.

### `ray/showDocument` (request)

Takes the reader to a file: it is opened (or brought forward) in the focused group and, with a `range`, the range is selected and brought on screen.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file, absolute or relative to the open folder. |
| `range` | object | Optional. `{"start": {"line", "character"}, "end": …}`, zero-based; `end` defaults to `start` (a caret). Past the end of a line is its end. |
| `preview` | boolean | Optional. Open it as a preview tab, which the next preview replaces. Default `false`. |
| `choice` | string | Optional. For a file that opens in one of the extension's table sheets: the choice to show (a table of the database), from its first page. |

```json
{"jsonrpc": "2.0", "id": 11, "method": "ray/showDocument", "params": {"path": "src/a.ray", "range": {"start": {"line": 41, "character": 4}}}}
```

Result: `{"shown": true}`. A file that cannot be opened is an error (`-32001`, with why). The core opens it and sets the selection; the page selects it in the editor and scrolls to it (`rayExtensionReveal`, the same work as Claude Code's `openFile`).

### `ray/openSheet` (request)

Opens one of the extension's query or web sheets. A web sheet is described under [Web sheets](#web-sheets); the rest of this section is about a query sheet, which is ([manifest.md](manifest.md#sheets), `"kind": "query"`): an untitled buffer the reader writes in, in the sheet's language, over the rows of running it. *Run* (or mod+Enter) runs the selection, or all the text; the rows are asked with `ray/tableRows`, `query` holding what was run and `context` what this call said, and are paged and sorted as a table sheet's.

| Param | Type | Meaning |
|---|---|---|
| `sheet` | string | The sheet's id (`"sqlite.query_sheet"`). Another extension's, or a table sheet, is refused (`-32602`). |
| `text` | string | Optional. What it starts with. |
| `title` | string | Optional. The tab's name; default the sheet's title. |
| `context` | string | Optional. Handed back with every run: what the query runs against (a database's path). |

Result: `{"opened": true}`. It is an ordinary buffer: it can be edited, undone and saved (Save As); typing in it marks it modified. A session put back after a quit has it as plain text.

### Web sheets

A web sheet (`"kind": "web"`, [manifest.md](manifest.md#sheets)) is the extension's own page, opened with `ray/openSheet {sheet, title, context}` (`text` is ignored: it holds none). The editor reads the page's file and runs it in an isolated frame; it talks to the service by messages, each way:

- **`ray/viewMessage`** (notification, editor → service): what the page sent with `ray.post(message)`. Params: `sheet` (the sheet's id), `instance` (this open sheet, a number: there can be two charts at once), `context` (what `ray/openSheet` said), `message` (any JSON). The service is woken with `onSheet:<id>` first. Not sent in a restricted folder.
- **`ray/postMessage`** (request or notification, service → editor): `{instance, message}` hands `message` to that sheet's page, where `ray.onMessage` handlers get it. Only to the extension's own web sheets (`-32602` otherwise). Held until the page has loaded.

The page says it is up by posting first (`{type: "ready"}` in the example) and the service answers with what it is to show; the editor adds nothing of its own to the messages. The frame lives in a layer over the sheet, so switching tabs or redrawing the window does not load it again; it goes when the sheet closes.

A **web panel** (`"kind": "web"` in `panels`, [manifest.md](manifest.md#panels)) is the same page in the same frame, over the panel's section of the explorer. Its messages name the panel instead of a sheet: `ray/viewMessage {panel, message}` (the service woken with `onPanel:<id>` when it is not running; a running one is not told `ray/activate` on every message), and `ray/postMessage {panel, message}` from the service — only to its own panels. It is there for as long as the extension is, so it is the place for something to keep in view (a board, a build's state); a web sheet is for something opened.

### `ray/showDetail` (request or notification)

Shows names and their values whole, in a popover over the window (the one a confirmation uses): what something is, in more lines than a status or a node's detail can hold. A value is shown as long as it is and can be selected; `null` is drawn as NULL; *Copy* puts it all on the clipboard as `name: value` lines; Escape, a click outside or *Close* puts it away. The heading's tooltip names the extension.

| Param | Type | Meaning |
|---|---|---|
| `title` | string | The heading (`"customers.name"`). |
| `fields` | [object] | Each `{"name", "value"}`. A value that is not a string or `null` is shown as its JSON (`3`, `true`). |

```json
{"jsonrpc": "2.0", "method": "ray/showDetail", "params": {"title": "customers.name", "fields": [{"name": "type", "value": "TEXT"}, {"name": "default", "value": null}]}}
```

Result: `null`. A row of a table sheet needs no service for this: double-clicking it shows the row in the same popover.

### `ray/refreshPanel` (request or notification)

Says that what one of the extension's own panels shows has changed: the page asks again (`ray/treeChildren`) for its top level and for every node the reader has open, and they stay open.

| Param | Type | Meaning |
|---|---|---|
| `panel` | string | The panel's id. Another extension's panel is refused (`-32602`). |

Result: `null`.

### `ray/openDocument` (request)

Opens a new untitled buffer holding text the service made: a report, rows as a table, a log. It goes in the focused group, after the current tab.

| Param | Type | Meaning |
|---|---|---|
| `text` | string | Its content. |
| `title` | string | Optional. The tab's name (`"customers.md"`); default `untitled`. Save As still asks where. |
| `language` | string | Optional. The syntax: a scope (`"text.html.markdown"`) or an extension one claims (`"md"`, `"csv"`, `".json"`). Unknown, or absent, is plain text. |

Result: `{"opened": true}`. The buffer is not marked modified, so closing it does not ask to save what the service wrote; typing in it does. It is the reader's from then on: the service cannot change it except with `ray/applyEdits`, which needs a path, and it has none.

### `ray/setStatus` (request or notification)

A text of the extension's in the status bar; one item per extension. An empty text takes it away. It goes away by itself when the service stops.

| Param | Type | Meaning |
|---|---|---|
| `text` | string | The text; `""` removes the item. |
| `tooltip` | string | Optional; shown on hover, followed by "From the extension `<id>`". |
| `command` | string | Optional; one of the extension's own commands, run when the item is clicked (with `"run": "service"`, `ray/runCommand`). Another's is refused (`-32602`) and nothing changes. |

```json
{"jsonrpc": "2.0", "method": "ray/setStatus", "params": {"text": "7 words", "tooltip": "In notes.md", "command": "wordcount.count"}}
```

Result: `null`.

### `ray/showMessage` (request or notification)

A line in the Output panel, as "`<id>`: `<message>`".

| Param | Type | Meaning |
|---|---|---|
| `message` | string | The text. An empty one shows nothing. |

Result: `null`. There is no level field: every message is a note (nothing is shown as an alert).

### `ray/publishDiagnostics` (request or notification)

Problems in a file, listed with the language servers' own in the Output panel and underlined in the editor, with the extension as their source. Each call replaces what that extension had said about that file; an empty list clears it. They stay when the file is closed and go when the service stops.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file. |
| `diagnostics` | [object] | Each: `range` (as in `ray/applyEdits`; `end` optional, defaults to `start`), `severity` (int: 1 error, 2 warning, 3 info, 4 hint; default 1), `message` (string), `source` (string, optional; defaults to the extension id). |

```json
{"jsonrpc": "2.0", "method": "ray/publishDiagnostics", "params": {"path": "notes.md", "diagnostics": [
    {"range": {"start": {"line": 1, "character": 0}, "end": {"line": 1, "character": 16}}, "severity": 3, "message": "TODO: write more"}]}}
```

Result: `null`.

### `ray/setDecorations` (request or notification)

Regions marked in a file. Each call replaces what that extension had marked in that file; an empty list clears it; they go when the service stops.

| Param | Type | Meaning |
|---|---|---|
| `path` | string | The file. |
| `decorations` | [object] | Each: `range` (`end` optional), `style` (`"underline"`, `"background"` or `"line"`, default `"underline"`), `color` (`"error"`, `"warning"`, `"info"` or `"accent"`, default `"accent"`), `message` (string, the tooltip). |

```json
{"jsonrpc": "2.0", "method": "ray/setDecorations", "params": {"path": "src/a.ray", "decorations": [
    {"range": {"start": {"line": 0, "character": 0}}, "style": "line", "color": "warning", "message": "changed upstream"}]}}
```

Result: `null`.

### `ray/executeCommand` (request or notification)

Runs one of the editor's own window actions, as the palette does. See [actions.md](actions.md) for the names.

| Param | Type | Meaning |
|---|---|---|
| `action` | string | The action (`"set_layout"`). |
| `arg` | string | Its argument (`"grid-4"`); `""` when it takes none. |

Result: `null`, before the action runs; the service is not told whether it did.

### `ray/quickPick` (request)

Asks the reader to choose, in the palette's modal. The answer comes when they do; there is no deadline. Sent as a notification it is ignored.

| Param | Type | Meaning |
|---|---|---|
| `title` | string | Optional; shown as "`<title>` — asked by `<id>`". |
| `placeholder` | string | Optional; the input's placeholder (default "Choose"). |
| `items` | [string or object] | The choices. An object needs `label` (string) and may have `detail` (string, shown beside it) and anything else the service wants back. |

Result: the chosen item exactly as it was given (the string, or the whole object), or `null` when dismissed.

```json
{"jsonrpc": "2.0", "id": 9, "method": "ray/quickPick", "params": {"title": "Issue", "items": [
    {"label": "RAY-1 Crash on save", "detail": "open", "id": 1}, {"label": "RAY-2 Slow start", "detail": "closed", "id": 2}]}}
{"jsonrpc": "2.0", "id": 9, "result": {"label": "RAY-2 Slow start", "detail": "closed", "id": 2}}
```

### `ray/input` (request)

Asks the reader to type a line, in the same modal.

| Param | Type | Meaning |
|---|---|---|
| `title` | string | Optional. |
| `prompt` | string | Optional; the placeholder. |
| `placeholder` | string | Optional; used instead of `prompt` when both are given. |
| `value` | string | Optional; the initial text. |
| `password` | boolean | Optional; `true` hides what is typed, for a token or a password. Keep what comes back with `ray/setSecret`, not in a setting. |

Result: the text (string, possibly empty) on Enter, or `null` when dismissed.

### `ray/getSettings` (request)

| Param | — | Takes none (`{}`). |
|---|---|---|

Result: an object with every setting the extension declared in `contributes.settings` and the value in force (`{"svc.level": 2}`). Settings it did not declare are not visible.

### `ray/getSecret` and `ray/setSecret` (requests)

A token for an API, a password for a server: what must not sit in a setting in plain text. The editor keeps it where it keeps the agent's API keys — the system keychain, or, on a machine without one, a `Secrets.json` in its config folder that only the user can read (`src/ext/secrets.ray`).

| Param | Type | Meaning |
|---|---|---|
| `name` | string | The secret's name: letters, digits, `.`, `_` and `-`, up to 64. Anything else is answered with `-32602`. |
| `value` | string | `ray/setSecret` only: what to keep. `""` or absent takes the secret away. |

Results: `ray/getSecret` gives the value, or `null` when none is kept; `ray/setSecret` gives `null`, or an error when nothing would take it.

Each secret is filed under the extension's id, which the editor puts in, not the service: two extensions that both keep a `token` each see only their own. The names an extension has kept are written down in `ExtensionSecrets.json` (names only, never a value), and uninstalling it takes every one of them away. Nothing is asked of the reader: a service that needs a token asks for it with `ray/input` and `"password": true`, keeps it, and asks again only when the one it has stops working.

```json
{"jsonrpc": "2.0", "id": 7, "method": "ray/getSecret", "params": {"name": "token"}}
{"jsonrpc": "2.0", "id": 8, "method": "ray/setSecret", "params": {"name": "token", "value": "…"}}
```

### `ray/progress` (notification)

Work under way, shown in the status bar — a turning ring and its words — until the service says it is done or stops.

| Param | Type | Meaning |
|---|---|---|
| `token` | string or integer | Which work: the same token for every word about it. Required; without one the message is refused (`-32602`) if it was sent as a request, and dropped otherwise. |
| `title` | string | What it is ("Querying"). Said once; later messages may leave it out and it stays. |
| `message` | string | Optional; where it has got to ("page 2"), shown after the title. |
| `percentage` | number | Optional; 0–100, shown rounded. |
| `cancellable` | boolean | Optional; `true` shows a × that sends `ray/cancelProgress`. |
| `request` | integer | Optional; the id of the editor's request this work answers. Each message gives that request its whole deadline again, and cancelling it cancels the request. |
| `done` | boolean | `true` ends it: its item goes from the status bar. |

```json
{"jsonrpc": "2.0", "method": "ray/progress", "params": {"token": "q-7", "request": 7, "title": "Querying", "message": "page 2", "percentage": 40, "cancellable": true}}
{"jsonrpc": "2.0", "method": "ray/progress", "params": {"token": "q-7", "done": true}}
```

A service that stops or restarts takes its work in progress off the status bar with it.

## What the editor shows and logs

- **stderr**: every non-empty line the service writes to stderr goes to the Output panel as "`<id>`: `<line>`". The last line is also kept as the service's "last error" and is the text of "stopped after crashing" messages. There is no log file: the Output panel is where an author reads it.
- **State**: the Extensions sheet (Settings > Extensions) shows "Loaded · service `<state>`" once the service has been woken, with `<state>` one of `starting`, `running`, `restarting`, `failed`, `stopped`.
- **Host messages** in the Output panel: "could not start `<command>`: `<why>`", "stopped after crashing 5 times in a row; it is not started again", and the failure of a command ("`<title>` failed: `<message>`"). A request that fails for a tool or a mention is reported in the agent's conversation instead.
- **Manifest problems** (no command for this platform, no activation, a tool or mention that needs a service) appear on the extension's row in the Extensions sheet and in Output when the extensions load.

## A minimal service in Node

Trimmed from `examples/extensions/rayala.todos/service.js`: the framing, the dispatch, one command, one event, one tool, and a read through the editor.

```js
#!/usr/bin/env node
"use strict";
let buffer = Buffer.alloc(0);
let nextId = 1;
const waiting = new Map();

function say(message) {
    const body = Buffer.from(JSON.stringify(message), "utf8");
    process.stdout.write("Content-Length: " + body.length + "\r\n\r\n");
    process.stdout.write(body);
}
function reply(id, result) { say({ jsonrpc: "2.0", id, result }); }
function fail(id, message) { say({ jsonrpc: "2.0", id, error: { code: 1, message } }); }
function tell(method, params) { say({ jsonrpc: "2.0", method, params }); }

// Asks the editor for a file's text; `then` gets (error, text).
function readFile(path, then) {
    const id = nextId++;
    waiting.set(id, then);
    say({ jsonrpc: "2.0", id, method: "ray/readFile", params: { path } });
}

function heard(msg) {
    const { id, method, params } = msg;
    if (!method) {                         // an answer to something we asked
        const then = waiting.get(id);
        if (!then) return;
        waiting.delete(id);
        if (msg.error) then(msg.error.message);
        else then(null, (msg.result && msg.result.text) || "");
        return;
    }
    if (method === "initialize") {
        reply(id, { capabilities: {} });
    } else if (method === "ray/runCommand") {
        const path = params && params.context && params.context.path;
        if (!path) return fail(id, "needs a file: run it from one");
        readFile(path, (err, text) => {
            if (err) return fail(id, err);
            tell("ray/setStatus", { text: text.split("\n").length + " lines" });
            reply(id, null);
        });
    } else if (method === "ray/didSave") {
        readFile(params.path, (err, text) => {
            if (!err) tell("ray/setStatus", { text: text.split("\n").length + " lines" });
        });
    } else if (method === "ray/callTool") {
        const path = params && params.arguments && params.arguments.path;
        readFile(path, (err, text) => {
            if (err) return reply(id, { content: [{ type: "text", text: err }], isError: true });
            reply(id, { content: [{ type: "text", text: text.split("\n").length + " lines in " + path }] });
        });
    } else if (method === "shutdown") {
        reply(id, null);
    } else if (method === "exit") {
        process.exit(0);
    } else if (id !== undefined) {
        say({ jsonrpc: "2.0", id, error: { code: -32601, message: "not supported: " + method } });
    }
}

process.stdin.on("data", (chunk) => {
    buffer = Buffer.concat([buffer, chunk]);
    for (;;) {
        const end = buffer.indexOf("\r\n\r\n");
        if (end < 0) return;
        const head = buffer.slice(0, end).toString("utf8");
        const m = /content-length:\s*(\d+)/i.exec(head);
        const length = m ? Number(m[1]) : -1;
        if (length < 0 || buffer.length < end + 4 + length) return;
        const body = buffer.slice(end + 4, end + 4 + length).toString("utf8");
        buffer = buffer.slice(end + 4 + length);
        try { heard(JSON.parse(body)); } catch (e) { process.stderr.write("bad message: " + e.message + "\n"); }
    }
});
process.stdin.on("end", () => process.exit(0));
```

With this manifest:

```json
{
    "id": "acme.lines",
    "name": "Lines",
    "version": "0.1.0",
    "engines": { "ray-sublime": "^0.1.0" },
    "activation": ["onCommand:lines.count"],
    "events": ["save"],
    "permissions": ["process"],
    "service": { "command": ["node", "service.js"] },
    "contributes": {
        "commands": [{ "id": "lines.count", "title": "Lines: Count", "run": "service" }],
        "menus": { "tab_context": ["lines.count"] },
        "tools": [{
            "name": "count_lines",
            "description": "How many lines a file of the project has, unsaved changes included.",
            "read_only": true,
            "input_schema": { "type": "object", "properties": { "path": { "type": "string" } }, "required": ["path"] }
        }]
    }
}
```

Note that `service.js` in `command` is rewritten to its absolute path, so `node` finds it although the process runs in the project folder; `node` itself comes from `PATH`.

## The same in raylang

`examples/extensions/rayala.wordcount/server/wordcount.ray` is the raylang equivalent, with nothing but `std/io` and `std/json`: it reads stdin in chunks (`io.read`), takes framed messages off a byte buffer (`take_message`, a copy of the editor's own), dispatches on `method`, keeps a `Map<int, Waiting>` of the `ray/readFile` requests it made and what each answer is for, and writes with `io.write` + `io.write_bytes` + `io.flush`. Its manifest names a built binary per platform under `service.command` and `"dev": ["ray", "run", "server/wordcount.ray"]` so that, loaded from its folder, it runs from source without a build (`make example-extension` builds the binary with `ray build --native`). The protocol is the same; the only raylang-specific points are that `id` is kept as a `json.Json` value and echoed back with `json.stringify`, and that stdout must be flushed after each message.

## Quick reference

| Direction | Method | Kind | Deadline |
|---|---|---|---|
| editor → service | `initialize` | request | none (everything waits) |
| | `initialized` | notification | |
| | `ray/activate` | notification | |
| | `ray/runCommand` | request | 5 s |
| | `ray/didOpen`, `ray/didSave`, `ray/didClose`, `ray/didChange` | notification | |
| | `ray/didChangeSettings` | notification | |
| | `ray/didChangeSelection` | notification | |
| | `ray/callTool` | request | 60 s |
| | `ray/resolveMention` | request | 5 s |
| | `ray/formatDocument` | request | 5 s |
| | `ray/completion`, `ray/hover` | request | 5 s |
| | `ray/tableRows` | request | 5 s |
| | `ray/treeChildren` | request | 5 s |
| | `ray/viewMessage` | notification | |
| | `$/cancelRequest` | notification | |
| | `ray/cancelProgress` | notification | |
| | `shutdown` | request | not awaited |
| | `exit` | notification | |
| service → editor | `ray/readFile` | request | |
| | `ray/applyEdits` | request | |
| | `ray/showDocument` | request | |
| | `ray/openDocument` | request | |
| | `ray/openSheet` | request | |
| | `ray/postMessage` | either | |
| | `ray/refreshPanel` | either | |
| | `ray/showDetail` | either | |
| | `ray/setStatus` | either | |
| | `ray/showMessage` | either | |
| | `ray/publishDiagnostics` | either | |
| | `ray/setDecorations` | either | |
| | `ray/executeCommand` | either | |
| | `ray/quickPick`, `ray/input` | request | waits for the reader |
| | `ray/getSettings` | request | |
| | `ray/getSecret`, `ray/setSecret` | request | |
| | `ray/progress` | notification | |
