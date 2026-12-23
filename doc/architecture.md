# Architecture Overview

A single-window Markdown note editor written in Ruby/Tk. It provides live syntax highlighting, find/replace, header navigation, auto-pairing of `*`, `` ` ``, `[]`, and `()`, line moving/duplication, background crash recovery, three themes (sepia, dark, light), and local persistence of theme/zoom/spacing/padding.

## High-level component diagram

```
┌──────────────────────────────────────────────────────────────┐
│                        MarkdownEditor                        │
│                                                              │
│  ┌─────────┐  ┌──────────┐  ┌──────────────────────────────┐ │
│  │ Menubar │  │ Toolbar  │  │         Editor frame         │ │
│  └─────────┘  └──────────┘  │  ┌────────────────────────┐  │ │
│                              │  │       Tab Frame        │  │ │
│                              │  │  ┌──────────────────┐  │  │ │
│                              │  │  │    EditorPane    │  │  │ │
│                              │  │  │  ┌────────────┐  │  │  │ │
│                              │  │  │  │   TkText    │  │  │  │ │
│                              │  │  │  └─────┬──────┘  │  │  │ │
│                              │  │  │        │         │  │  │ │
│                              │  │  │ ┌──────┴──────┐  │  │  │ │
│                              │  │  │ │ Highlighter │  │  │  │ │
│                              │  │  │ └─────────────┘  │  │  │ │
│                              │  │  └──────────────────┘  │  │ │
│                              │  └────────────────────────┘  │ │
│                              │  ┌────────────────────────┐  │ │
│                              │  │       Status Bar       │  │ │
│                              │  └────────────────────────┘  │ │
│                              └──────────────────────────────┘ │
│                                                              │
│  Dialogs:  FindReplaceDialog · Go-to-Line · Header Popup     │
└──────────────────────────────────────────────────────────────┘
```

## Ownership tree

```
MarkdownEditor  (root TkRoot)
    ├── @menubar           (File / Edit / View / Theme + Headings button)
    ├── @toolbar           (Bold / Italic / H1–H6 / Undo / Redo / Read-Only)
    ├── @tab_frame         (editor frame; the fake notebook tab is gone)
    │       ├── @status_bar  (left / center / right labels)
    │       └── @editor      (EditorPane)
    │              ├── @text         (TkText)
    │              └── @highlighter  (MarkdownHighlighter)
    ├── @find_dialog       (FindReplaceDialog, lazy)
    ├── @settings_dialog   (SettingsDialog, lazy)
    ├── @goto_dialog       (TkToplevel, lazy)
    ├── @header_popup      (TkToplevel, lazy)
    └── @settings          (UserSettings)
```

## Class: Theme

Module of design tokens. `SPACING`, `FONTS`, and `THEMES[:sepia|:dark|:light]`. v0.3.0 adds `code_bg`, `code_fg`, `blockquote_fg`, `hr_color`, `strike_fg`.

## Class: UserSettings

Local JSON preferences at `~/.markdown_editor_backups/settings.json`.

| Method | Description |
|---|---|
| `UserSettings.new(path = default)` | Load file or start from defaults |
| `[](key)` | Read a normalized preference |
| `replace(attrs)` | Merge known keys; clamp / validate |
| `save` | Atomic write; returns `false` on I/O error |

Known keys: `theme`, `font_family`, `font_size`, `line_spacing`, `text_padding_x`, `text_padding_y`. Invalid JSON, an unknown theme, or a blank font family never raises at startup. Noto Sans is the default family.

## Class: MarkdownHighlighter

Line-local tagger. See [markdown_parser.md](markdown_parser.md).

Public methods: `setup_tags`, `apply_theme`, `apply_font_settings`, `parse_line(line_num, force_render = false)`, `parse_current_line`, `parse_entire_document`, `rebuild_headers_cache`, `get_headers`, `get_current_header_line`, `get_current_header_text`.

## Class: FindReplaceDialog

Modal find/replace. Operates on character offsets (`count … chars`) rather than byte offsets. Supports match-case and Ruby regex.

## Class: SettingsDialog

One appearance window, opened from View → Settings. Not a document tab. Theme, font family, font size, line spacing, and padding apply immediately and are written to the existing settings file.

## Class: EditorPane

Owns the TkText, scrollbar, highlighter, shortcuts, auto-close marks, and line helpers.

| Method | Description |
|---|---|
| `reset_auto_close_tracking` | Unsets all tracked `[` / `(` marks |
| `insert_bold` / `insert_italic` | Wrap or insert `**` / `*` |
| `handle_return` | HR shortcut, then list continuation |
| `parse_after_paste` | Full re-parse after Ctrl+V |
| `parse_and_update` | Debounced: current line + headers + status |
| `move_line_up` / `move_line_down` | Swap block with neighbor; keep the selection on the moved lines |
| `duplicate_line` | Duplicate current line below, including a trailing empty line as one blank line |
| `arm_paste_undo` / `note_paste` | One undo group for a paste. Control-v and `<<Paste>>` share that group |
| `cancel_timers` | Cancel parse debounce on quit |

Readers: `:text`, `:highlighter`, `:app`, `:debounce_timer`.

`*` and `` ` `` always insert a closer (scaffold). `[` and `(` insert a closer and register a left-gravity mark so a later closer can skip.

## Class: MarkdownEditor

Top-level application: window, menus, toolbar, notebook, status, EditorPane, file I/O, theming, zoom/padding, backups, dialogs.

Notable methods added or changed in v0.3.0:

| Method | Description |
|---|---|
| `confirm_discard_changes(label)` | Yes/No/Cancel if modified; Yes runs `save_file` |
| `change_text_padding(amount)` | Adjust `@text_padding_x/y` (min 2) then `apply_font_settings` |
| `new_file` / `open_file` | Confirm discard first |
| `open_recovery_file` | Confirm discard; load without rotating |
| `rotate_backups` | Only when startup restore is declined |
| `load_recovery_file` | Load text and source path from `recovery.json` |
| `clear_current_recovery` | Delete current recovery after a successful save |

Notable methods added or changed in v0.4.1:

| Method | Description |
|---|---|
| `select_theme(name)` | Switch theme and persist |
| `persist_settings` | Write current theme/zoom/spacing/padding |
| `zoom_in` / `zoom_out` / `reset_zoom` | Change font size, then persist |
| `change_spacing` / `change_text_padding` | Change layout within the saved range (spacing 0–40, padding 2–100), then persist |
| `disable_tk_emacs_bindings` | Also stops Ctrl-D and Ctrl-Up/Down on the Text class |

Notable methods added or changed in v0.5.1:

| Method | Description |
|---|---|
| `sync_modified_from_saved_text` | Set the dirty star by comparing the buffer with the last New, Open, or Save. A restored recovery has no saved text, so it stays dirty |
| `report_file_error` | Name the path that failed, and say the open document was left unchanged |
| `delete_recovery_backups` | Delete the current recovery and the previous copy. Refuse while this window, or another live window, holds the lock |
| `note_backup_warning` | Show "Recovery not written" in the status bar after a failed background backup. Clear it after the next successful write or save |

Accessors: `:is_modified`, `:tab_frame`, `:status_left`, `:root`, `:current_theme`, `:last_keypress_time`.

Instance state includes `@settings`, `@saved_text`, `@text_padding_x`, `@text_padding_y`, `@backup_dir`, `@backup_file`, `@recovery_meta`, `@backup_warning`, `@backup_check_timer`, `@backup_due_time`.

## Invariants

### After `open_file`

- Buffer equals file contents
- `@is_modified == false`
- `@saved_text` is the text the widget is holding, not a second copy of the raw file bytes
- Window title and status show the basename, with no dirty star
- Auto-close marks reset
- Undo stack reset
- Highlighter has parsed the whole document

### After `save_file` (success)

- `@is_modified == false`
- `@saved_text` equals the bytes just written
- Window title has no dirty star
- The "Recovery not written" status note is cleared

### After `new_file`

- Empty buffer, `Untitled.md`, no path
- `@is_modified == false`
- `@saved_text` is empty
- Recovery files are left where they are

### After `open_recovery_file`

- Buffer equals chosen backup
- Source path from `recovery.json` is restored when present; otherwise Untitled
- Document is marked modified
- `@saved_text` is nil, so undo cannot clear the star
- Chosen backup file is left in place (not rotated)

### After undo or redo

- The dirty star matches whether the buffer equals `@saved_text`
- If it matches, and the recovery sidecar belongs to the open file, the current recovery is deleted. Another file's recovery is left alone. The `.bak` copy is left alone

### After a failed Open, Save, or recovery read

- The path and the buffer are unchanged
- The dialog names the path and says the open document was left unchanged

### After `save_file` (success), recovery

- Current `recovery.md` and `recovery.json` are deleted when this window owns the lock
- `recovery.md.bak` is left in place
