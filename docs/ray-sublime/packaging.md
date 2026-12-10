# Packaging, distribution and installation

An extension is a folder named after its id, with `extension.json` at its root and whatever it ships beside it. It reaches a reader in one of three ways: copied or installed into the editor's `Extensions/` folder, as a `.zip` installed from the Extensions sheet, or through the extension index that the *Browse* tab fetches. Programs it brings are shipped as one prebuilt binary per platform under `bin/<os>-<arch>/`; while it is being written it is loaded straight from its working folder and its service can run from its sources. This page describes each of those forms as the code reads them.

See also: [guide.md](guide.md) for how an extension is written, [manifest.md](manifest.md) for every field of `extension.json`, [services.md](services.md) for the service protocol, and [trust.md](trust.md) for what is checked and consented to along the way.

## The folder

### Layout

```
<id>/
  extension.json          the manifest (required for a declared extension)
  icon.png                optional; named by "icon" in the manifest
  README.md               optional; not read by the editor today
  bin/<os>-<arch>/…       one folder of binaries per platform
  server/*.ray            sources (dev mode runs them; not needed to install)
  *.sublime-syntax, *.sublime-keymap, *.sublime-color-scheme, *.sublime-snippet, …
  .install.json           written by the editor when it installs it; never ship one
```

Where it lives: `~/.config/ray-sublime/Extensions/<id>/` (`$RAY_SUBLIME_CONFIG/Extensions/` when that variable is set). *Open Extensions Folder* in the Extensions sheet opens it; copying a folder in by hand is a valid install (`src/ext/registry.ray`).

Everything the folder holds goes into the resource namespace as `Packages/<id>/…`, above the packages Sublime ships and below `Packages/User`, so a keymap, a syntax or a colour scheme inside it is found exactly where one from any other package is, and the reader can still override any of its files from `Packages/User`.

### The id is the folder's name

The manifest's `"id"` is `publisher.name`: lower-case letters, digits and dashes, at least two dot-separated parts, no part starting with a dash (`manifest.valid_id`). For an installed extension the folder **must** be named exactly that; otherwise the manifest is refused with "its id is *x* but its folder is *y*: they must be the same" and the extension loads nothing. A dev extension (below) is the one exception: its folder can be called anything, because the id is read from the manifest first.

### Folders and archives without a manifest

The `Extensions/` scan also accepts:

| Entry | Treated as |
|---|---|
| `<name>/` with no `extension.json` | A declarative extension with id `<name>`: it contributes what its files do (keymaps, syntaxes, colour schemes, settings) and nothing more. |
| `<name>.sublime-package` | The same, zipped, as Package Control installs it. It is read in place (`src/resources.ray`, `src/formats/zip.ray`), not unpacked. |

Neither can have a service, permissions or any `contributes` point. Neither can be installed through *Install from File…* (which requires an `extension.json`): they are copied in by hand. Entries whose name starts with `.` are skipped, which is how `.staging` stays invisible.

### The icon

`"icon"` names a PNG, JPEG or WebP **inside** the extension (`icon.png`). A path that is absolute, contains `..` or has another extension is dropped with a warning. The file is read by its first bytes — not its name — and must be at most 256 KB; SVG is never accepted. The sheet gets it as a `data:` URL (`src/ext/assets.ray`, `icon_of`).

## Binaries per platform

### The platform key

Every command an extension writes — `service.command`, an `lsp` entry's `command`, an `mcp` entry's `command` — is either one command for every platform or an object keyed by platform (`src/lsp/servers.ray` `command_for_here`):

```json
"service": {
  "command": {
    "macos-aarch64":  ["bin/macos-aarch64/wordcount"],
    "macos-x86_64":   ["bin/macos-x86_64/wordcount"],
    "linux-x86_64":   ["bin/linux-x86_64/wordcount"],
    "linux-aarch64":  ["bin/linux-aarch64/wordcount"],
    "windows-x86_64": ["bin/windows-x86_64/wordcount.exe"]
  }
}
```

The key the editor looks up is `platform()-arch()` from raylang's standard library, the same key `std/update` uses for release artifacts. The examples use the five keys above. With no entry for the running machine the command is empty, the extension loads with the warning "its *service* has no *command* for *platform-arch*", and everything declarative still works.

A command can also be a single string or list (`["node", "service.js"]`) for a program found on `PATH`. The first word is the program: with a `/` in it and not absolute, it is resolved inside the extension's folder; otherwise it is looked up on `PATH` — the reader's shell's too, when the editor was opened from Finder or the Dock (see [services.md](services.md)). Each later argument that names a file of the extension is turned into that file's full path, because the program runs in the open folder, not in the extension's (`servers.own_file`). The service is told its platform at `initialize` (`"platform": "macos-aarch64"`).

### Executable bits

A zip entry whose Unix mode has any execute bit is written as `0755`; one without it is not executable. Zip your binaries from a Unix machine (or with a tool that keeps the mode), or they will not start (`src/ext/install.ray` `unpack`, `tests/ext_install_test.ray`).

### Building the examples

`make example-extension` builds every `server/*.ray` under `examples/extensions/` and `extensions/` for the machine it runs on and nothing else:

```sh
key="$(uname -s | tr A-Z a-z | sed 's/darwin/macos/')-$(uname -m | sed 's/arm64/aarch64/')"
# for each server/<name>.ray:
(cd "$ext/server" && ray build --native "$name.ray")
mv "$ext/server/$name" "$ext/bin/$key/$(echo $name | tr _ -)"
```

So `server/hello_ls.ray` becomes `bin/macos-aarch64/hello-ls` (underscores to dashes) on an Apple-silicon Mac. `bin/` is git-ignored in both; a binary for another platform is built on that platform. There is no cross-compilation target in the Makefile.

### An extension in a repository of its own

`templates/extension/` is the starting point for one, published as the public template repository [ray-language/ray-sublime-extension-template](https://github.com/ray-language/ray-sublime-extension-template) (*Use this template* on GitHub). This folder is its source: a change goes here first and is copied there. It holds a manifest, a service in raylang (`server/greeter.ray`: a command that asks a name and greets it in the status bar), and `.github/workflows/build.yml`, which builds the service on the six platforms, zips the extension, and on a tag `v<version>` makes a GitHub release with the zips — what an index entry points at. It carries its own copy of `tools/pack_extension.sh`, the extension docs in `docs/ray-sublime/` (their links to the editor's other docs, which are not public, made plain text), and an MIT `LICENSE`, so it needs nothing from this repository: `sh tools/sync_template.sh` brings the copies up to date, and `tests/extension_template_test.ray` fails until they are. The script leaves out what is the repository's and not the extension's: names starting with a dot (`.git`, `.github`, `.gitignore`), the script itself, `docs/ray-sublime/`, and the out dir when it is inside the folder. Its README walks through making it yours, trying it with *Load from Folder…*, and publishing it.

## The zip form

*Install from File…* takes a `.zip`. `src/ext/install.ray` expects:

| Rule | Detail |
|---|---|
| One `extension.json` | Either at the top of the archive or inside exactly one top-level folder (`<anything>/extension.json`), which is what zipping the folder itself produces. Two of them, or none, is refused. |
| Entries stay inside | After the prefix is stripped, an entry that is empty, starts with `/` or `\`, contains `..` or contains `:` aborts the whole install and nothing is written. |
| What is shown is what is installed | The manifest read from the zip before installing must say the same `id` and `version` as the one unpacked, or the staging folder is thrown away. |
| Modes are kept | Executable entries come out `0755`. |

The install itself: unpack into `Extensions/.staging/<id>`, write `.install.json`, move the one being replaced to `.staging/<id>.old`, rename the staging folder to `Extensions/<id>`, delete the old one only once the rename worked. `.install.json` records:

```json
{"origin": "file:/path/to/it.zip", "version": "1.2.0", "sha256": "<hex>", "installed_at": 1760000000}
```

`origin` is `file:<path>`, `folder:<path>` or `index:<id>@<version>`; `sha256` is empty for a folder install. Only an extension whose origin starts with `index:` is offered updates from the index.

The same zip is what the index points at, so one archive serves both paths.

## The extension index

### Where it is fetched from

The `extensions_index` setting; empty means the published one:

```
https://raw.githubusercontent.com/ray-language/ray-sublime-extensions/main/index.json
```

A path or a `file://` URL works too and is how a local index is used before anything is published. When the index URL is `https://`, every artifact and asset URL in it must be `https://` as well, redirects included; an https index that names a local file for a zip is not believed.

The copy is kept at `<config>/extension-index.json` with a `.meta` beside it (`url`, `etag`, `fetched_at`, `error`). It is fetched again when it is older than 24 hours, when the URL changed, when it is missing, or when *Refresh* asks, with `If-None-Match` so an unchanged index costs a `304`. Without network the kept copy is shown and the tab says what went wrong. `stats.json` next to it (same folder, best effort, kept at `<config>/extension-stats.json`) carries downloads, stars and votes.

### The format

`index.json` is one object with an `extensions` list. Field by field, as `src/ext/index.ray` reads it; an entry that cannot be used is skipped and the rest is offered.

Top level of each entry:

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | string | yes | Must be a valid `publisher.name`; the entry is skipped otherwise. |
| `name` | string | no | Defaults to the id. |
| `description` | string | no | |
| `publisher` | string | no | Shown after the id. |
| `homepage` | string | no | Also where the stats job counts stars. |
| `categories` | list of strings | no | The editor accepts any string and has display names for `languages`, `linters`, `formatters`, `agent`, `git`, `themes`, `snippets`, `tools`; PLAN.md says the index repository validates against that closed list. |
| `versions` | list of version objects | yes | Below. |
| `icon` | asset | no | Up to 256 KB. |
| `screenshots` | list of assets | no | Up to five are used, 1 MB each; each may carry a `caption`. |
| `readme` | asset | no | Markdown text, up to 256 KB; its images are shown as text. |

A version object:

| Field | Type | Required | Notes |
|---|---|---|---|
| `version` | string | yes | `major.minor.patch`; otherwise the version is skipped. |
| `engines` | string | no | A range as the manifest writes it (`^0.1.0`, `>=0.2.0`, `~0.2.1`, `0.2.1`, `*`); an unreadable range makes the version ineligible. |
| `date` | string | no | ISO date; the newest one is the entry's date. |
| `permissions` | list of strings | no | What the zip's manifest declares. The downloaded zip may not ask for more than this. |
| `artifacts` | object | yes | Platform key (`macos-aarch64`, …) or `any`, each `{"url", "sha256", "size"}`. |

An artifact or asset:

| Field | Type | Notes |
|---|---|---|
| `url` | string | `https://` for a published index. |
| `sha256` | string | 64 hex characters, lower-cased on read. |
| `size` | int | Bytes, greater than 0; the download must be exactly this long. |
| `caption` | string | Assets only. |

Choosing a version (`index.best`): among the versions whose `engines` accept this editor, the newest that has an artifact for `platform()-arch()` or, failing that, `any`. `any` is for extensions with no binaries (declarative ones, or a service in Node or Python). With no eligible version the row says *Not for this editor*.

Example, as the tests write it:

```json
{"extensions": [{
  "id": "acme.lint", "name": "Lint", "description": "…", "publisher": "acme",
  "homepage": "https://github.com/acme/lint", "categories": ["linters"],
  "versions": [{
    "version": "2.0.0", "engines": "^0.1.0", "date": "2026-09-20",
    "permissions": ["process"],
    "artifacts": {
      "macos-aarch64": {"url": "https://…/lint-2.0.0-macos-aarch64.zip", "sha256": "…", "size": 812345},
      "any":           {"url": "https://…/lint-2.0.0.zip", "sha256": "…", "size": 4321}
    }
  }]
}]}
```

### How updates are detected

Each time the catalogue is built (on the daily look at startup and whenever the Browse tab asks), every index entry is compared with what is installed: an *Update to X* is offered only when the installed copy came from the index (`.install.json` origin `index:`) and the best eligible version is newer than the installed `version`. One installed by hand or loaded for development is the reader's own and is never replaced from the index. The status bar counts the updates and leads to *Browse*; nothing updates by itself. If the new version's `permissions` include any the installed manifest lacks, the confirmation says so first (see [trust.md](trust.md)).

### Installing from the index

*Install* (or *Update*) confirms with what the index declares, then: the zip is downloaded to `Extensions/.staging/downloads/<id>-<version>.zip` (written as `.part` first), its size and sha256 must equal the index's, its manifest must say that id and version and not ask for permissions the index did not show, and only then it goes through the same unpack as a local zip with origin `index:<id>@<version>`. Any failure removes the download and says why in a note.

### Publishing to the index

The editor only reads `index.json`; nothing in this repository writes it. From PLAN.md and the index repository's own tooling as PLAN describes it: the index lives in `ray-language/ray-sublime-extensions`, with one `extensions/<id>.json` per extension added or changed by pull request, a CI check that validates the entry and downloads each zip to confirm its size, sha256, id, version and permissions, and a generated `index.json` that the PR must keep up to date. The zips themselves are hosted elsewhere (release assets of the extension's own repository, for example) and only need to be reachable over https. Check that repository's README for the current procedure; this page documents only what the editor expects of the result.

## The development loop

### Load from a folder

*Extensions: Load from Folder…* (palette or Extensions sheet) adds the folder to the `dev_extensions` setting in the editor's own `Preferences.sublime-settings`:

```json
"dev_extensions": ["/Users/me/src/acme.lint"]
```

The folder is read from where it is, nothing is copied, and it takes the place of an installed extension with the same id (the installed one is hidden while the dev one is loaded). Its folder can have any name: the id comes from its `extension.json`. The sheet marks it **dev**, lists its path, and offers *Unload* instead of *Uninstall* — a working folder is never deleted. The folder must hold an `extension.json` to be loaded; one that later disappears or breaks stays listed with the error so it can be unloaded (`src/ext/registry.ray` `with_dev`, `tests/ext_dev_test.ray`).

### Running the service from its sources

In a dev extension only, `service.dev` replaces `service.command`:

```json
"service": {
  "command": {"macos-aarch64": ["bin/macos-aarch64/wordcount"], "…": "…"},
  "dev": ["ray", "run", "server/wordcount.ray"]
}
```

`ray run` compiles on start, so the first activation takes a while. Installed, the same manifest runs its binary; `dev` is ignored anywhere but a folder loaded this way.

### Reload

The folder is **not** watched; nothing reloads on its own. *Extensions: Reload* (palette, or the sheet's *Reload* button, command `extensions_reload`) reads every manifest and package again and tells the host an empty service list and then the new one, so every service is stopped and started afresh — the one being developed with its newest sources or binary.

### Seeing load errors

- **The Extensions sheet** is where manifest problems are shown: each extension's `errors` (red, and the status *Not loaded*) and `warnings` (an unknown permission, a contribution point this version does not read, a command with no entry for this platform…). A woken service adds `· service running | starting | restarting | failed | stopped` to its status line. They also go to the Output panel as `extension <id>: <problem>`: all of them when a window's page loads, and the new ones after a rescan.
- **Notes in the window**: everything a service writes to stderr, and what the host says about it (a crash, a restart, giving up after five crashes in a row), arrives as a note prefixed with the extension's id (`ext_heard` in `src/session.ray`, `addNote` in the page).
- **Manifest rules that stop an extension loading**: no id, an id that is not `publisher.name`, an id that differs from the folder name (installed extensions only), an `engines` range this editor does not satisfy, or JSON that does not parse. Everything else is a warning and the rest of the manifest is used (`src/ext/manifest.ray`).

Running the editor with `RAY_SUBLIME_CONFIG` pointing at a scratch directory gives a clean `Extensions/`, `trust.json` and settings to test an install against without touching your own.
