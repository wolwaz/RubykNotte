# Event Flow

This document traces what happens for every user action.

## File operations

### Ctrl+O → `open_file`

```
Ctrl+O
  ↓
confirm_discard_changes('opening another file')
  ├── cancel / failed save → abort
  └── ok
        ↓
Tk.getOpenFile
  ↓
File.read(filename)
  ↓
text.delete + text.value = content
reset_auto_close_tracking
edit_reset
  ↓
@current_filepath / @current_filename
@is_modified = false
  ↓
highlighter.parse_entire_document
update_current_header
```

### Ctrl+S → `save_file`

```
Ctrl+S
  ↓
@current_filepath.nil?
  ├── yes → save_as_file (Tk.getSaveFile + overwrite confirm)
  └── no  → File.write
        ↓
@is_modified = false
tab name loses "* " prefix
current recovery.md and recovery.json deleted (previous .bak kept)
```

### Ctrl+Shift+S → `save_as_file`

Prompts for a path, confirms overwrite if the file exists, then `save_file`.

### Ctrl+N → `new_file`

```
Ctrl+N
  ↓
confirm_discard_changes('creating a new document')
  ↓
text.delete('1.0', 'end')
reset_auto_close_tracking
edit_reset
remove tags
  ↓
Untitled.md, no path, @is_modified = false
```

### Ctrl+Q → `quit_app`

If modified: Yes → `save_file` (abort quit if still modified), No → destroy, Cancel → abort. Then cancel backup and debounce timers.

### Open Recovery Backup

```
File → Open Recovery Backup…
  ↓
none → "No Recovery Data"
one → that file
both → a window labeled Latest and Previous (name, time, size, first line)
  ↓
confirm_discard_changes('opening recovery backup')
  ↓
read chosen file and recovery.json
  ↓
clear buffer without rotating
  ↓
source path if known, otherwise Untitled.md
@is_modified = true, full parse
```

## Editing commands

### Ctrl+B / Ctrl+I

Wrap selection in `**` / `*`, or insert `****` / `**` with the cursor in the middle.

### Return → `handle_return`

```
Return
  ↓
before/after cursor are only asterisks (***|*** or similar)?
  ├── yes → delete mirrored closers, mark modified,
  │         after(0) parse_line(line, true)  → HR bar
  │         return nil so Tk still inserts the newline
  ↓
bullet list line?
  ├── empty bullet → delete line (exit list)
  └── else after(0) insert same bullet on the new line
  ↓
numbered list line?
  ├── empty "N." → delete line
  └── else after(0) insert N+1
  ↓
else default Return
```

### Ctrl+Shift+D / Ctrl+Up / Ctrl+Down

Duplicate current line, including a trailing empty line as one blank line. Move the current line or selected block up or down. The selection is cleared and put back on the moved lines. A move that would leave the document is refused. These mark the document dirty.

Ctrl+Shift+D is bound for both `D` and `d`, because Tk often delivers the lowercase keysym. The Text class Ctrl+D delete binding is disabled so it cannot delete a character instead. Ctrl+Up and Ctrl+Down are bound as both `Control-Up` and `Control-Key-Up`.

## Auto-close pair flow

### Typing `*` or `` ` `` (no selection)

Tk inserts the character, then `after(0)` inserts a matching closer and moves the cursor back. Always scaffolds (no skip-on-closer). Right/Left arrow still skip `*` / `**` / `` ` `` / `` `` ``.

### Typing `[` or `(`

If the next character is the tracked closer, skip it. Otherwise `after(0)` inserts the closer, places the cursor between, and `register_auto_close_mark`.

### Typing `]` or `)`

If next character matches and a mark sits at the cursor, skip and consume the mark. Otherwise insert literally.

## Debounced parse

Any KeyRelease cancels the previous 300ms timer and starts a new one → `parse_and_update` (current + previous line, header cache, status).

Ctrl+V and the paste virtual event both call `arm_paste_undo`. The second call in the same paste does not open another group. The opening `edit_separator` runs before Tk inserts the clipboard. `Tk.after(0)` then closes the group, marks the document dirty, and runs `parse_after_paste` (full document).

The first non-navigation keystroke after a clean save calls `mark_modified`. Undo and redo do not. They call `sync_modified_from_saved_text`, which compares the buffer with the last New, Open, or Save.

## Find & Replace

Ctrl+F focuses an existing dialog or creates one. If text is selected when the dialog opens, Find Next, Find Prev, Replace, and Replace All stay inside that selection. With no selection, they use the whole file. The dialog shows the current match as "n of m". Find Next starts at the beginning of that selection, then just after the current match. Find Next and Find Prev wrap inside the same range. Replace All changes only that range, restores the cursor line and yview, then full-parses.

## Header navigation

Headings button builds a borderless listbox of cached headers, highlights the current section, clamps to the screen, jumps on Return/double-click, closes on Escape or outside click. Typing selects the first heading whose text starts with that prefix. The character is the one that was typed, so a letter Tk names (`eacute`, `abreve`, `ecircumflexacute`) still counts. The level indent is ignored. There is no second search field.

## Zoom / spacing / padding

- Ctrl++ / Ctrl+= → font size up (max 24)
- Ctrl+- → font size down (min 8)
- Ctrl+0 → 12
- View → Settings → typed line spacing (0–40), horizontal padding, and vertical padding (2–100)
- The same window sets the font family. Noto Sans is the default. The note is not reloaded

Each path calls `apply_font_settings` (widget font, spacing1/2/3, padx/pady, highlighter fonts). A value outside the range is clamped, then saved. Text that is not a whole number is put back and reported. If the settings file cannot be written, that is reported once; the change stays on screen until quit.

## Theme switch

Sets `@current_theme` and `apply_theme`: root, text colors, ttk styles (including entries, radios, and the font list), menus, highlighter tag colors. Existing tags pick up new colors without a full re-parse. The settings window is a Tk toplevel painted to the same background, because ttk has no toplevel.

## Background backup & crash recovery

```
App start
  ↓
claim recovery.pid
  ├── another live window → do not write recovery
  └── this window is the writer
        ↓
recovery.md has text?
  ├── Yes → ask to restore
  │     ├── Restore → load it, keep the file until a successful save
  │     └── Start blank → rotate recovery.md and recovery.json to .bak
  └── No → leave .bak alone
        ↓
schedule_next_backup_check(10000)
  ↓
if this window is the writer, and the document is modified,
and idle > 2s (or due ≥ 5s while still typing)
  → atomic write to recovery.md and recovery.json
  → a failed write sets the status note "Recovery not written"
     (no dialog). The next successful write or save clears it
```

Undo back to the saved text deletes the current recovery when the sidecar belongs to the open file. It does not delete another file's recovery, and it does not delete the `.bak` copy.

File → Delete Recovery Backup… deletes the current pair and the `.bak` pair. It refuses, and deletes nothing, while this window is the writer or another live process holds `recovery.pid`. The lock is held across the delete when this window is not the writer.

A failed Open, Save, or recovery read names the path and says the open document was left unchanged. The path and the buffer stay as they were.

On uncaught exception: `emergency_save!` (only if this window holds the lock) then `Tk.exit`. Quit releases `recovery.pid`.
