# Greeter — a ray-sublime extension to start from

One command, run by a service written in raylang: **Greeter: Say Hello** asks
for a name and greets it in the status bar, where a click asks again. Small
on purpose: it is the shape every extension with code has, and the place to
start yours.

| File | What it is |
|---|---|
| `extension.json` | The manifest: who it is, when its service starts, what it asks for, what it adds. |
| `server/greeter.ray` | The service: JSON-RPC over stdio with the editor. |
| `.github/workflows/build.yml` | Builds the service for the six platforms, zips the extension, and on a tag makes a release. |
| `tools/pack_extension.sh` | How the zips are made: one per platform, the sources left out. |
| `docs/ray-sublime/` | The editor's reference for extensions, copied here: [`guide.md`](docs/ray-sublime/guide.md) to start, [`manifest.md`](docs/ray-sublime/manifest.md), [`services.md`](docs/ray-sublime/services.md) (the protocol), [`packaging.md`](docs/ray-sublime/packaging.md), [`trust.md`](docs/ray-sublime/trust.md), [`actions.md`](docs/ray-sublime/actions.md), and the manifest's JSON Schema. Left out of the zips; delete it if you like. Where they name a file of the editor's sources (`src/…`, `tests/…`), it is the editor's, not this repository's. |

Licensed under MIT (`LICENSE`): make it yours, under any license.

## Make it yours

1. Pick an id, `<publisher>.<name>`, lowercase: `acme.jira`. Put it in
   `extension.json` (`id`, `publisher`, `name`), and rename the command
   (`greeter.hello`) and its prefix to the name: an extension's commands,
   settings and `@mentions` start with it.
2. Rename `server/greeter.ray` if you like, and the program in
   `service.command` and `service.dev` with it.
3. Change what the service does. Every message is in
   [`docs/ray-sublime/services.md`](docs/ray-sublime/services.md).

## Try it

Install raylang (`ray`), then in ray-sublime run *Extensions: Load from
Folder…* and choose this folder.

`ray-sublime --check-extension .` (the command ray-sublime > Install Command
Line Tool… puts on your PATH) says what the editor will say about it — every
error and warning, what it contributes, and which platforms its service is
built for — without opening a window. A folder loaded that way runs its service
from its sources (`service.dev`: `ray run server/greeter.ray`), and
*Extensions: Reload* picks up a change. The Output panel, under
"extensions", shows what the service writes to stderr.

## Publish it

1. Push this repository to GitHub. Every push builds it (Actions → build);
   the zips are the run's `extension` artifact, which *Install from File…*
   on the editor's Extensions sheet takes.
2. Set `version` in `extension.json`, then tag it the same: `git tag v0.1.0
   && git push --tags`. The build makes a release with one zip per platform,
   and prints each one's sha256 and size.
3. Add an entry for it to the index, a pull request to
   [ray-sublime-extensions](https://github.com/ray-language/ray-sublime-extensions):
   `extensions/<id>.json` with the release's URLs, sha256s and sizes. Its
   README says how; its check downloads every zip and refuses the entry
   unless each is what it says.
