# Actions

An *action* is the name under which something the editor can do is reached from outside the code: from a `.sublime-keymap` binding, from a native menu item, from the command palette, or from a command an extension contributes in its [manifest](manifest.md). There are two kinds, and they live in two tables in the page:

- **Window actions** are the keys of `WINDOW_ACTIONS` in `assets/js/files-commands.js`. They are what a keymap binding, a menu item, a palette row and an extension command all end up calling, through `runWindowAction(action, arg)`. The core keeps the same list in `src/ext/actions.ray` (`known()`), which is what an extension's `commands` are checked against; `tests/actions_page_test.ray` keeps the two lists identical.
- **Editor text commands** are the keys of `cmActions()` in `assets/js/lsp.js`: the editing commands CodeMirror runs on the editor that has the caret (select next occurrence, toggle comment, fold…). They are reached through the window action `edit` with the command's name as its argument, through a `.sublime-keymap` binding that names the *Sublime* command they stand for, or directly by their default chord inside an editor. The core lists them in `session.edit_actions()` (`src/session.ray`).

Everything below is read from that code. Nothing is listed that the shipped build does not run.

## How actions are named and bound

### Keymap bindings

A `.sublime-keymap` file is a list of `{"keys": [...], "command": "...", "args": {...}, "context": [...]}` objects, read by `src/keymap/keymap.ray` (`load`, `read_binding`). The rules that matter for an author:

- `keys` is a list of chords; a list with two entries is a sequence (`["super+k", "super+b"]`). Each chord is normalised by `keymap.normalize`: modifiers are lower-cased and sorted into the order `ctrl`, `alt`, `shift`, `super`; `cmd`, `command` and `super` are the same modifier, as are `option` and `alt`, `control` and `ctrl`. A binding with no `keys`, or no `command`, is skipped.
- `command` is a **Sublime command name**, not one of this editor's action names. The core translates it: `window_action` in `src/session.ray` maps the Sublime window commands onto the window actions (table below), and `edit_binding` maps each editor text command onto the Sublime command and argument it stands for. A binding whose command is not in either mapping does nothing (see [Unknown actions](#unknown-actions)).
- `args` is read as JSON. The mappings look at specific keys: `index` for `select_by_index`, `group` for `focus_group`, `panel` for `show_panel`, `overlay` and `text` for `show_overlay`, `cols`/`rows` for `set_layout`, `name` for `insert_snippet`, `forward` for `select_lines`, `to` for `expand_selection`, `block` for `toggle_comment`, `case_sensitive` for `sort_lines`, `operation` for `permute_lines`, `file` for `run_macro_file`, `extend` for `next_view`/`prev_view`, `level` for `fold_by_level`.
- `context` is parsed (`read_context`) and can be evaluated (`context_holds`), but the bindings the page runs are only those **without** a context: `window_bindings` skips any binding whose context is non-empty, and `chord_for` (used by `edit_binding`) does the same. A conditional binding is therefore never a chord for a window action or an editor command. The context engine (`resolve`, `is_prefix`) is reachable only through the core's `key` request, which the shipped page does not send.
- Only the macOS files are loaded. `load_keymaps` (`src/session.ray`) stacks, in order: `Packages/Default/Default (OSX).sublime-keymap`, then every other package's `Default (OSX).sublime-keymap` (an installed extension's folder is a package named after its id, so a keymap it ships is found there), then the chosen preset, then `Packages/User/Default (OSX).sublime-keymap`. Later bindings win. `Default (Linux)` and `Default (Windows)` files are not read.
- Presets: `keymap_presets()` offers `sublime`, `vscode` and `vim`. `sublime` adds no file (the Sublime behaviour is the editor's own defaults); `vscode` loads the embedded `assets/packages/VS Code/Default (OSX).sublime-keymap`; `vim` adds no keymap file (it is modal editing inside the editor). The preset is the `keymap` setting.
- The manifest accepts a `keymaps` contribution point (`known_contributions()` in `src/ext/manifest.ray`), but no code reads its value. A keymap an extension ships works by being a file named `Default (OSX).sublime-keymap` at the extension's root, found through the package namespace as described above.

When the page starts (and whenever the preset changes) it asks the core for `keybindings` (`do_keybindings`). The reply has two parts: `bindings`, a map from editor command name to the single chord the keymap binds for it (`""` when none), and `window`, a list of `{keys, action, arg}` entries for the window actions. The page then (`applyKeybindings`, `buildWindowKeymap` in `assets/js/keymap.js`) merges `window` with its own `WINDOW_DEFAULTS` — a keymap binding wins for its action (per argument), a default fills in only what the keymap left unbound — and rebinds every editor with `bindings` over the `def` chords in `cmActions()`. The window layer runs ahead of the editor's: a chord bound to a window action never reaches CodeMirror. Inside a terminal only the `super` chords and `toggle_panel` are the window's.

The "Default keys" columns below are those built-in defaults, i.e. what runs under the `sublime` preset on a machine with no Sublime keymap installed: `WINDOW_DEFAULTS` for window actions, `def` in `cmActions()` for editor commands. A real Sublime install, a user keymap or an extension keymap can rebind any of them. See ../sublime/keymaps.md for the file side of this.

### Menus

The native menus are built in `src/main.ray`. Each item's tag is either a window action name (`save`, `toggle_sidebar`, `goto_file`…) or `edit:` followed by an editor command (`edit:duplicate_line`). The runtime sends the tag to `window.rayMenuAction` (`assets/js/files-commands.js`), which runs `runWindowAction(tag, "")` for a plain name and `runEditorCommand(name)` for an `edit:` tag. A menu item never carries an argument. The chord shown beside a menu item is read from the keymap in force (`menu_chord`, `menu_sequence`, `edit_chord` in `src/session.ray`); a sequence such as ⌘K ⌘B cannot be a native shortcut, so it is spelled in the title instead.

Extensions add menu items with the `menus` contribution: `{"menus": {"file_context": ["acme.jira.board"], ...}}`, where each entry is the id of one of the extension's own `commands`. The places are `tab_context`, `file_context` and `editor_context` (`menu_places()` in `src/ext/contrib.ray`); any other place, or an id that is not one of the extension's commands, is a warning and is dropped. Picking the item runs the command with the file (and, from the editor, the selection) as its context (`extensionMenuItems` in `assets/js/extensions.js`).

### The command palette

`PALETTE_COMMANDS` in `assets/js/palette.js` is a list of `{title, action, arg}` rows: every title is a window action, some with an argument (`edit` with a command name, `set_layout` with a preset). `paletteCommands()` lists a row only when `WINDOW_ACTIONS[action]` exists, then appends the extension commands under their own titles. The palette opens on `command_palette`; its rows are the "Palette title" column of the tables below. Rows the palette has and the menus do not (and vice versa) are noted in the "Where" column.

### Extension commands

An extension declares commands in its manifest (`command_of` in `src/ext/contrib.ray`):

```json
{"commands": [
  {"id": "jira.board", "title": "Jira: Open Board", "action": "set_layout", "arg": "grid-4"},
  {"id": "jira.sync",  "title": "Jira: Sync",       "run": "service"}
]}
```

- `id` must start with the last segment of the extension id plus a dot (`jira.` for `acme.jira`) and have something after it. `title` is what the palette and the menus show.
- A command with an `action` runs that **window action** with `arg` as its argument (`arg` may be any JSON; a non-string is stringified). The action must be one of the names in `src/ext/actions.ray`; otherwise the command is left out with a warning on the extension: `the command "…" names the action "…", which this version does not know; it is left out` (`src/ext/contrib.ray`, `gather`). Editor text commands are reached as `"action": "edit", "arg": "sort_lines"`.
- A command with `"run": "service"` has no action: picking it sends `ray/runCommand` to the extension's service with `{"command": id, "context": {path, selection}}` (`do_run_extension_command`, `src/session.ray`), after an `onCommand:<id>` activation. It needs the extension to declare a `service`, and the folder to be trusted. In the page such a command is run through the window action `ext_command` with the command id as its argument.

A keymap cannot invoke an extension command: `window_action` maps only Sublime command names, and `ext_command` is not one of them, so `{"command": "ext_command"}` in a keymap is dropped. Extension commands are reached from the palette and from the menus they are contributed to.

### Arguments

A window action takes at most one argument, a string (`arg`). From a keymap it is what the core's `window_action` extracted from the Sublime binding's `args` (an index, a layout preset, a snippet name); from the palette or an extension command it is the row's `arg`; from a menu it is always `""`. Actions that take none ignore it.

## Window actions

In every table: "Where" says how the action is reachable — **key** (bindable from a keymap through the Sublime command named in the "Keymap command" column), **menu** (a native menu item), **palette** (a `PALETTE_COMMANDS` row), **ext** (always: any window action can be an extension command's `action`). "Default keys" are macOS chords from `WINDOW_DEFAULTS`; a Windows/Linux spelling is given only when the code binds one (entries marked `offMac` are not bound on macOS).

### File

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `new_file` | An untitled buffer, named on its first save. | — | `new_file` | key, menu, palette (File: New File) | ⌘N |
| `new_folder` | Starts naming a new folder at the workspace root in the side bar. | — | — | menu, palette (File: New Folder) | ⇧⌘N |
| `new_window` | Opens another editor window. | — | — | menu, palette (File: New Window) | ⌥⌘N |
| `open_file` | The system Open File dialog. | — | `prompt_open`, `prompt_open_file` | key, menu, palette (File: Open File…) | ⌘O |
| `open_folder` | The system Open Folder dialog. | — | `prompt_open_folder` | key, menu, palette (File: Open Folder…) | ⇧⌘O |
| `add_folder` | Adds a folder to the project (the system folder dialog): one more root row in the side bar, searched and listed with the first. | — | `prompt_add_folder` | menu (File: Add Folder to Project…), palette (Project: Add Folder to Project…) | — |
| `save_project_as` | Writes the project's folders to a `.sublime-project` (the system save dialog), each path relative to the file where the two share a root. | — | `save_project_and_workspace_as` | menu (File: Save Project As…), palette (Project: Save Project As…) | — |
| `open_recent` | The recent-folders picker. | — | — | menu, palette (File: Open Recent…) | — |
| `reopen_closed` | Reopens the last closed tab. | — | `reopen_last_file` | key, menu, palette (File: Reopen Closed File) | ⇧⌘T |
| `save` | Saves the focused sheet (nothing for an image, PDF or binary sheet). | — | `save` | key, menu, palette (File: Save) | ⌘S |
| `save_as` | Save As… for the focused sheet. | — | `prompt_save_as` | key, menu, palette (File: Save As…) | ⇧⌘S |
| `reopen_with_encoding` | Reopens the focused file as a chosen encoding (UTF-8, UTF-8 with BOM, UTF-16 LE/BE, Latin-1); asks first when it has unsaved edits. | — | — | menu (File: Reopen with Encoding…), palette, status bar | — |
| `save_with_encoding` | Writes the focused file as a chosen encoding from now on, and saves it. | — | — | menu (File: Save with Encoding…), palette, status bar | — |
| `line_endings` | Sets the focused file's line terminator (LF, CRLF, CR); the sheet reads as modified until saved. | — | — | menu (View: Line Endings…), palette, status bar | — |
| `toggle_spell_check` | Spell check on or off (the `spell_check` setting): the misspelled words of comments, strings and prose underlined, with suggestions, Add to Dictionary and Ignore in the editor's menu. | — | `toggle_setting` with `"setting": "spell_check"` | key, menu (View: Spell Check), palette | F6 |
| `toggle_zen` | Distraction Free Mode on or off: the window full screen, the docks, tabs, status bar and gutters hidden, the text centred and wrapped. | — | `toggle_distraction_free` | key, menu (View: Distraction Free Mode), palette | ⌃⇧⌘F |
| `pin_tab` | Pins the focused tab (to the front of its group, kept through Close Others / to the Right / All and the close chord) or unpins it. | — | — | palette (File: Pin or Unpin Tab), tab menu | — |
| `save_all` | Saves every modified sheet. | — | `save_all` | key, menu, palette (File: Save All) | ⌥⌘S |
| `close_file` | Closes the focused tab, asking about unsaved changes. | — | `close` | key, menu, palette (File: Close File) | ⌘W |
| `close_all` | Closes every tab, with one unsaved-changes prompt for all. | — | `close_all` | key, menu, palette (File: Close All Files) | — |
| `install_cli` | Writes the `ray-sublime` command-line tool; the core answers in a native dialog. | — | — | menu, palette (ray-sublime: Install Command Line Tool…) | — |
| `check_updates` | Checks for an app update; the core answers in a native dialog. | — | — | menu, palette (ray-sublime: Check for Updates…) | — |

### Edit

Most of Edit is editor text commands (next section), reached as `edit` with the command name. The window actions here are the two sequences and the generic dispatcher.

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `edit` | Runs an editor text command by name on the editor with the caret (`runEditorCommand`). The argument is the command name from the table in [Editor text commands](#editor-text-commands-sublime-names). Nothing happens with no editor or an unknown name. | `arg`: command name, e.g. `sort_lines` | — (a keymap names the Sublime command instead) | palette (the Edit:/Selection:/Find:/Goto: rows), ext | — |
| `upper_case` | Upper-cases the selection (or the word at the caret). | — | `upper_case` | key, menu (Edit), palette (Edit: Upper Case) | ⌘K ⌘U |
| `lower_case` | Lower-cases the selection. | — | `lower_case` | key, menu (Edit), palette (Edit: Lower Case) | ⌘K ⌘L |

### Selection

Every Selection item is an editor text command (`edit` + name) — see [Editor text commands](#editor-text-commands-sublime-names). There are no Selection-specific window actions.

### Find

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `find_in_project` | Opens the Search activity in the side bar with the caret in its field. | — | — | menu, palette (Find: Find in Project) | ⇧⌘F |

The Find bar's own commands (`show_find`, `find_next`, `find_prev`, `find_all`, `find_under`, `show_replace`, `replace_next`, `replace_all`) are editor text commands.

### View

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `toggle_sidebar` | Shows or hides the left dock (side bar). | — | `toggle_side_bar` | key, menu, palette (View: Toggle Side Bar) | ⌘K ⌘B; ⌘B under the `vscode` preset |
| `toggle_sidebar_position` | Flips the `ui_sidebar_right` setting (side bar on the right). | — | — | menu, palette (View: Toggle Side Bar Position) | — |
| `toggle_panel` | Shows or hides the bottom dock (panel / console). Works from inside the terminal too. | — | `show_panel` with `{"panel": "console"}` | key, menu, palette (View: Toggle Panel) | ⌃\`; also ⌘J under the `vscode` preset |
| `toggle_agents` | Shows or hides the right dock (agents). | — | — | menu, palette (View: Toggle Agents) | ⌃⌘I; Ctrl+Alt+I (both bound everywhere) |
| `toggle_minimap` | The minimap on or off. | — | — | menu, palette (View: Toggle Minimap) | — |
| `toggle_blame` | Flips the `show_blame` setting (git blame margin). | — | — | menu, palette (View: Toggle Blame) | — |
| `toggle_breadcrumbs` | Flips the `show_breadcrumbs` setting (the path and symbols row under the tabs). | — | — | menu, palette (View: Toggle Breadcrumbs) | — |
| `toggle_sticky_scroll` | Flips the `show_sticky_scroll` setting (the symbol headers pinned over the text as it scrolls). | — | — | menu, palette (View: Toggle Sticky Scroll) | — |
| `toggle_word_wrap` | Word wrap for the focused sheet only (not a setting; dies with the tab). | — | — | menu, palette (View: Toggle Word Wrap) | — |
| `toggle_borders` | Flips the `ui_borders` setting. | — | — | menu, palette (View: Toggle Borders) | — |
| `next_view` | The next tab in the focused group. | — | `next_view` (without `"extend": true`) | key, palette (View: Next Tab) | ⌥⌘→, ⇧⌘], Ctrl+PageDown; ⌃Tab under `vscode` |
| `prev_view` | The previous tab. | — | `prev_view` (without `"extend": true`) | key, palette (View: Previous Tab) | ⌥⌘←, ⇧⌘[, Ctrl+PageUp; ⌃⇧Tab under `vscode` |
| `select_tab` | Makes tab *n* (0-based) of the focused group active. | `arg`: index as a string, `"0"`…; from a keymap, `select_by_index`'s `index` | `select_by_index` with `{"index": n}` | key, ext | ⌘1…⌘8 (`"0"`…`"7"`) |
| `select_bookmark` | Selects bookmark *n* (0-based, in document order) of the editor that has the caret; an index past the last mark does nothing. | `arg`: index as a string; from a keymap, `select_bookmark`'s `index` | `select_bookmark` with `{"index": n}` | key, ext | — (unbound in Sublime's stock keymap) |
| `focus_group` | Focuses split group *n* (0-based). | `arg`: index as a string; from a keymap, `focus_group`'s `group` | `focus_group` with `{"group": n}` | key, ext | ⌃1…⌃8; ⌘1…⌘4 under `vscode` |
| `set_layout` | Rearranges the panes into a preset, keeping every sheet. | `arg`: `single`, `columns-2`, `columns-3`, `rows-2`, `rows-3`, `grid-4` (a keymap's `set_layout` `cols`/`rows` arrays are translated by `preset_of`: 2×2 → `single`, 3 cols → `columns-2`, 4 cols → `columns-3`, 3 rows → `rows-2`, 3×3 → `grid-4`; four columns and `rows-3` have no keymap form) | `set_layout` | key, palette (Layout: Single / Two Columns / Three Columns / Two Rows / Three Rows / Grid), ext | ⌥⌘1 single, ⌥⌘2 columns-2, ⌥⌘3 columns-3, ⌥⇧⌘2 rows-2, ⌥⌘5 grid-4; ⌘\ → columns-2 under `vscode` |
| `increase_font_size` | Zooms the editor font (the `font_size` setting is not written). | — | `increase_font_size` | key, menu, palette (View: Zoom In) | ⌘=, ⇧⌘=, ⌘+, Ctrl+=, Ctrl+Shift+=, Ctrl++ |
| `decrease_font_size` | Zooms out. | — | `decrease_font_size` | key, menu, palette (View: Zoom Out) | ⌘-, Ctrl+- |
| `reset_font_size` | Back to the saved font size. | — | `reset_font_size` | key, menu, palette (View: Reset Zoom) | ⌘0, Ctrl+0 |
| `fold_all` | Folds every foldable range in the focused editor. | — | `fold_by_level` with `{"level": 1}` | key, menu (Edit), palette (View: Fold All) | ⌘K ⌘1 |
| `unfold_all` | Unfolds everything. | — | `unfold_all` | key, menu (Edit), palette (View: Unfold All) | ⌘K ⌘J, ⌘K ⌘0 |

### Goto

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `goto_file` | Goto Anything on the project's files. | — | `show_overlay` with `{"overlay": "goto"}` and no `text` | key, menu, palette (Goto: Go to File…) | ⌘P, ⌘T; Ctrl+P off macOS |
| `goto_symbol` | The same panel on the symbols of the file. | — | `show_overlay` with `{"overlay": "goto", "text": "@"}` | key, menu, palette (Goto: Go to Symbol…) | ⌘R; Ctrl+R off macOS |
| `goto_line` | The same panel on a line number. | — | `show_overlay` with `{"overlay": "goto", "text": ":"}` | key, menu, palette (Goto: Go to Line…) | ⌃G |
| `command_palette` | Opens the command palette. | — | `show_overlay` with `{"overlay": "command_palette"}` | key | ⇧⌘P, Ctrl+Shift+P |

`goto_definition` and `goto_reference` are editor text commands.

### Tools

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `insert_snippet` | With no argument, the Snippets panel; with one, inserts the snippet of that name at the caret of the focused editor (from the snippets that apply to the sheet). | `arg`: snippet name; from a keymap, `insert_snippet`'s `name`. A binding that carries `contents` is dropped. | `insert_snippet` (without `contents`) | key, menu, palette (Tools: Snippets…), ext | — |
| `choose_theme` | The colour scheme and theme picker. | — | — | palette (Preferences: Color Scheme and Theme…) | — |
| `choose_dictionary` | The spelling dictionary picker (writes the `dictionary` setting). | — | — | menu, palette (View: Dictionary…) | — |
| `choose_syntax` | The syntax picker for the focused sheet. | — | — | palette (Preferences: Syntax…) | — |
| `open_settings` | The Settings sheet. | — | — | menu, palette (Preferences: Settings) | ⌘, |
| `trust_folder` | Marks the open folder trusted. | — | — | palette (Preferences: Trust This Folder) | — |
| `restrict_folder` | Marks it restricted again. | — | — | palette (Preferences: Restrict This Folder) | — |
| `claude_code_panel` | Brings the CLAUDE CODE tab of the right dock forward, starting `claude` in it. | — | — | menu (Tools: Claude Code), palette (Claude Code: Open Panel), status bar | — |
| `claude_code_launch` | Runs `claude` in a new terminal of the bottom dock. | — | — | menu (Tools: Launch Claude Code in Terminal), palette | — |
| `claude_code_mention` | @-mentions the focused file and its selected lines to Claude Code (waits for a CLI when none is connected). | — | — | menu (Tools: Send Selection to Claude Code), palette | — |
| `claude_code_add_file` | @-mentions the focused file, whole. | — | — | palette (Claude Code: Add File); *Add to Claude Code* on the tab and sidebar menus | — |

### Window

The window-level actions are listed under View above (`toggle_sidebar`, `toggle_panel`, `toggle_agents`, `next_view`, `prev_view`, `select_tab`, `focus_group`, `set_layout`) and File (`new_window`). There is no separate group in the code.

### Extensions and agent

| Action | What it does | Args | Keymap command | Where | Default keys |
|---|---|---|---|---|---|
| `open_extensions` | The Extensions sheet. | — | — | menu, palette (Preferences: Extensions) | — |
| `load_dev_extension` | Picks a folder to load as a development extension. | — | — | palette (Extensions: Load from Folder…) | — |
| `reload_extensions` | Reloads every extension. | — | — | palette (Extensions: Reload) | — |
| `ext_command` | Runs an extension command by id: a command with an `action` runs that action; a `"run": "service"` command is sent to its service. | `arg`: the command id, e.g. `jira.sync` | — | palette (every extension command), menus (`tab_context`, `file_context`, `editor_context`), ext | — |
| `toggle_agents` | See View. | — | — | | ⌃⌘I, Ctrl+Alt+I |
| `ask_agent` | Opens the agents dock on the conversation with the caret in the composer; the selection travels with the question. | — | — | menu, palette (Agent: Ask the Agent) | — |
| `edit_with_agent` | An inline instruction field over the selected lines; the answer is a proposed edit, nothing is applied by asking. | — | — | menu, palette (Agent: Edit Here with the Agent) | ⌃⌥K |

## Editor text commands (Sublime names)

These run inside the editor that has the caret. Each has a page name (the key of `cmActions()`, and the `arg` of the `edit` window action) and a **Sublime command** it stands for, which is what a `.sublime-keymap` binding must name for the core to report its chord (`edit_binding`, `src/session.ray`). The core reports only single-chord, context-free bindings; the page then binds that chord in CodeMirror, or the `def` default when the keymap has none.

Defaults are CodeMirror key names: `Mod` is ⌘ on macOS and Ctrl on Windows and Linux, so a row's chord is written once in macOS form; replace ⌘ with Ctrl off macOS. `Ctrl` in a `def` is ⌃ on every platform.

| Page name (`edit` arg) | What it does | Sublime command and args | Where | Default keys |
|---|---|---|---|---|
| `select_next` | Adds the next occurrence of the selection as another selection. | `find_under_expand` | palette (Selection: Quick Add Next, Selection: Expand Selection to Word), menu | ⌘D |
| `select_all_occurrences` | Selects every occurrence. | `find_all_under` | palette (Selection: Quick Find All), menu | ⌃⌘G; ⇧⌘L under `vscode` |
| `add_cursor_above` | A caret on the line above. | `select_lines` `{"forward": false}` | palette (Selection: Add Previous Line), menu | ⌥⌘↑; ⌃⇧↑ under `vscode` |
| `add_cursor_below` | A caret on the line below. | `select_lines` `{"forward": true}` | palette (Selection: Add Next Line), menu | ⌥⌘↓; ⌃⇧↓ under `vscode` |
| `single_selection` | Back to one caret. | — (not rebindable from a keymap) | palette (Selection: Single Selection), menu | Escape |
| `select_line` | Expands to whole lines. | `expand_selection` `{"to": "line"}` | palette (Selection: Expand Selection to Line), menu | ⌘L |
| `expand_to_brackets` | Expands to the enclosing brackets. | `expand_selection` `{"to": "brackets"}` | palette, menu | ⌃⇧M |
| `expand_to_indentation` | Expands to the indentation block. | `expand_selection` `{"to": "indentation"}` | palette, menu | ⇧⌘J |
| `expand_to_paragraph` | Expands to the paragraph. | `expand_selection_to_paragraph` (without `markup_aware`) | palette, menu | — |
| `toggle_bookmark` | Marks or unmarks the line of every caret; the mark shows in the gutter and rides the session. | `toggle_bookmark` `{"toggle_line": true}` | palette (Goto: Toggle Bookmark), View menu | ⌘F2 |
| `next_bookmark` | Selects the next marked line, round the end. | `next_bookmark` (its first binding) | palette (Goto: Next Bookmark), View menu | F2; also ⌃R |
| `prev_bookmark` | Selects the previous marked line, round the start. | `prev_bookmark` | palette (Goto: Previous Bookmark), View menu | ⇧F2 |
| `next_misspelling` | Selects the next misspelled word after the selection, round the end of the file. | `next_misspelling` | palette (Spell Check: Next Misspelling), View menu | ⌃F6 |
| `prev_misspelling` | Selects the misspelled word before the selection, round the start. | `prev_misspelling` | palette (Spell Check: Previous Misspelling), View menu | ⌃⇧F6 |
| `clear_bookmarks` | Removes every mark of the sheet. | `clear_bookmarks` without `name` (`{"name": "mark"}` is Sublime's mark, which this editor does not have) | palette (Goto: Clear Bookmarks), View menu | ⇧⌘F2 |
| `select_all_bookmarks` | One selection per marked line; the nth alone is the window action `select_bookmark`. | `select_all_bookmarks` | palette (Goto: Select All Bookmarks), View menu | ⌥F2 |
| `split_into_lines` | One caret per selected line. | `split_selection_into_lines` | palette (Selection: Split into Lines), menu | ⇧⌘L |
| `duplicate_line` | Duplicates the line (or selection) below. | `duplicate_line` | palette, menu | ⇧⌘D; ⇧⌥↓ under `vscode` |
| `move_line_up` | Swaps the line up. | `swap_line_up` | palette (Edit: Swap Line Up), menu | ⌃⌘↑; ⌥↑ under `vscode` |
| `move_line_down` | Swaps the line down. | `swap_line_down` | palette (Edit: Swap Line Down), menu | ⌃⌘↓; ⌥↓ under `vscode` |
| `delete_line` | Deletes the line. | `run_macro_file` `{"file": "res://Packages/Default/Delete Line.sublime-macro"}` | palette, menu | ⌃⇧K |
| `join_lines` | Joins the selected lines. | `join_lines` | palette, menu | ⌘J |
| `indent` | Indents the selected lines. | `indent` | palette, menu | ⌘] |
| `unindent` | Unindents. | `unindent` | palette, menu | ⌘[ |
| `transpose` | Transposes the characters around the caret. | `transpose` | palette, menu | ⌃T |
| `toggle_comment` | Line comment on or off (token by file extension). | `toggle_comment` without `"block": true` | palette, menu | ⌘/ |
| `toggle_block_comment` | Block comment on or off; nothing for a language without one. | `toggle_comment` `{"block": true}` | palette, menu | ⌥⌘/ |
| `upper_case` | Upper case. Also a window action (sequence). | `upper_case` | palette, menu | ⌘K ⌘U (window layer) |
| `lower_case` | Lower case. Also a window action (sequence). | `lower_case` | palette, menu | ⌘K ⌘L (window layer) |
| `title_case` | Title Case. | `title_case` | palette, menu | — |
| `swap_case` | Swaps the case. | `swap_case` | palette, menu | — |
| `sort_lines` | Sorts the selected lines, case-insensitively. | `sort_lines` `{"case_sensitive": false}` | palette, menu | F5 |
| `sort_lines_case` | Sorts case-sensitively. | `sort_lines` `{"case_sensitive": true}` | palette, menu | ⌃F5 |
| `reverse_lines` | Reverses the lines. | `permute_lines` `{"operation": "reverse"}` | palette, menu | — |
| `unique_lines` | Drops duplicate lines. | `permute_lines` `{"operation": "unique"}` | palette, menu | — |
| `shuffle_lines` | Shuffles the lines. | `permute_lines` `{"operation": "shuffle"}` | palette, menu | — |
| `fold` | Folds the range at the caret. | `fold` | palette (Edit: Fold), menu | ⌥⌘[ |
| `unfold` | Unfolds it. | `unfold` | palette (Edit: Unfold), menu | ⌥⌘] |
| `fold_all` | Folds everything. Also a window action (sequence). | `fold_by_level` `{"level": 1}` | palette, menu | ⌘K ⌘1 (window layer) |
| `unfold_all` | Unfolds everything. Also a window action (sequence). | `unfold_all` | palette, menu | ⌘K ⌘J (window layer) |
| `show_find` | The Find bar, with the selection as the query. | `show_panel` `{"panel": "find"}` | palette (Find: Find…), menu | ⌘F |
| `find_next` | The next match. | `find_next` | palette (Find: Find Next), menu | ⌘G |
| `find_prev` | The previous match. | `find_prev` | palette (Find: Find Previous), menu | ⇧⌘G |
| `find_all` | Every match becomes a selection and the bar closes. | `find_all` | menu | — (⌥⏎ inside the bar) |
| `find_under` | The selection becomes the query without opening the bar. | `slurp_find_string` | palette (Find: Use Selection for Find), menu | ⌘E |
| `show_replace` | The Find bar with its replace row. | `show_panel` `{"panel": "replace"}` | palette (Find: Replace…), menu | ⌥⌘F |
| `replace_next` | Replaces the match under the caret and selects the next. | `replace_next` | menu | ⌥⌘E |
| `replace_all` | Replaces every match in one change. | `replace_all` (Sublime binds it only inside its panel, a context this editor does not evaluate, so no chord is reported) | menu | — (⌃⌥⏎ inside the bar) |
| `goto_definition` | Go to Definition through the language server. | `goto_definition` | palette (Goto: Go to Definition), menu | F12, ⌥⌘↓ |
| `goto_reference` | Find References. | `goto_reference` | palette (Goto: Find References), menu | ⇧F12, ⌥⇧⌘↓ |
| `rename_symbol` | Renames the symbol under the caret everywhere the language server knows it; a prompt asks the new name. | `lsp_symbol_rename` (the LSP package's name; the `vscode` preset binds it) | palette (LSP: Rename Symbol…), Edit menu | F2 under `vscode`; none under `sublime`, where F2 is Next Bookmark |
| `format_document` | Formats the whole document with the language server, as one undo step. | — | palette (LSP: Format Document), Edit menu | ⌥⇧F |
| `format_selection` | Formats the selected lines (whole lines; the caret's line with nothing selected) with the language server's `textDocument/rangeFormatting`, as one undo step. | `lsp_format_document_range` (the LSP package's name) | palette (LSP: Format Selection), Edit menu | — |
| `code_actions` | Lists the server's code actions for the selection (quick fixes, refactorings, source actions) in a panel; the chosen one is applied. | — | palette (LSP: Code Actions…), Edit menu | ⌘. |

"menu" here means the native Edit/Selection/Find/Goto items built from `session.edit_actions()` in `src/main.ray` (tag `edit:<name>`); `single_selection` is in the menu but has no native shortcut, so that Escape is never swallowed window-wide.

### Sublime commands that are recognised

For reference, the complete set of Sublime command names a `.sublime-keymap` binding may use and be honoured:

- Window (`window_action`): `save`, `prompt_save_as`, `save_all`, `close`, `close_all`, `reopen_last_file`, `new_file`, `prompt_open`, `prompt_open_file`, `prompt_open_folder`, `next_view`, `prev_view`, `select_by_index`, `select_bookmark`, `focus_group`, `increase_font_size`, `decrease_font_size`, `reset_font_size`, `toggle_side_bar`, `fold_by_level` (level 1 only), `unfold_all`, `upper_case`, `lower_case`, `show_panel` (panel `console` only), `show_overlay` (overlay `command_palette`, or `goto` with no text, `@` or `:`), `set_layout` (the five shapes above), `insert_snippet` (without `contents`).
- Editor (`edit_binding`): `find_under_expand`, `find_all_under`, `select_lines`, `expand_selection` (`to` = `line`, `brackets`, `indentation`), `expand_selection_to_paragraph`, `split_selection_into_lines`, `duplicate_line`, `swap_line_up`, `swap_line_down`, `run_macro_file` (the Delete Line macro only), `join_lines`, `indent`, `unindent`, `transpose`, `toggle_comment`, `title_case`, `swap_case`, `sort_lines`, `permute_lines` (`reverse`, `unique`, `shuffle`), `fold`, `unfold`, `goto_definition`, `goto_reference`, `show_panel` (`find`, `replace`), `find_next`, `find_prev`, `find_all`, `slurp_find_string`, `replace_next`, `replace_all`.

Every other Sublime command — `move`, `insert`, `left_delete`, `right_delete`, `copy`, `paste`, `undo`, `select_all`, `insert_snippet` with `contents`, `show_overlay` with another overlay or text, `show_panel` with another panel, `set_layout` with four columns, `fold_by_level` with another level, `next_view`/`prev_view` with `"extend": true`, `expand_selection_to_paragraph` with `markup_aware`, and so on — is **not** mapped. Bindings for them are read into the keymap (they count in `keymap.load`) but produce nothing the page runs: the basic editing keys (arrows, backspace, copy/paste, undo) are CodeMirror's own defaults and cannot be rebound from a keymap today.

## Unknown actions

What happens today when something names an action nobody implements, by path:

- **A `.sublime-keymap` binding whose `command` has no mapping.** `window_action` in `src/session.ray` answers an empty name and `window_bindings` skips the binding, so it never reaches the page; an editor binding with a command `edit_binding` does not know is skipped the same way. Nothing is logged: the chord is left to the editor's defaults, or does nothing.
- **A window action the page lacks.** `buildWindowKeymap` in `assets/js/keymap.js` drops an entry whose action is not in `WINDOW_ACTIONS`, and `runWindowAction` in `assets/js/files-commands.js` does nothing for a name it does not have. A menu tag goes through the same function, so a menu item with an unknown tag is silent too.
- **`edit` (or an `edit:` menu tag) with a name that is not an editor text command.** `runEditorCommand` answers `false`, which nothing reports.
- **A palette row naming an unknown action.** `paletteCommands` in `assets/js/palette.js` leaves the row out, so it is not shown at all.
- **An extension command naming an unknown action.** This path warns: `gather` in `src/ext/contrib.ray` checks the action against `src/ext/actions.ray` (the list this page is drawn from, kept equal to `WINDOW_ACTIONS` by `tests/actions_page_test.ray`) and puts `the command "<id>" names the action "<action>", which this version does not know; it is left out` on the extension's card in the Extensions sheet. A `menus` entry naming a command that was left out gets `the menu "<place>" names "<id>", which is not one of its commands`.

In short: a keymap binding for an unknown or unsupported command is dropped silently, as is a window action the page lacks; only an extension's manifest gets a message.

See also [manifest.md](manifest.md) for the `commands` and `menus` contribution points and [guide.md](guide.md) for the walkthrough.
