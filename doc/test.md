# Testing Guide

Automated tests live in `test/regression_test.rb` and run in GitHub Actions:

```bash
ruby -c tknote.rb
ruby -Itest test/regression_test.rb
```

The suite loads application classes **without** starting Tk/Tile. It is not a substitute for the GUI checklist below.

## Automated coverage (through v0.5.1)

- H1–H6 header discovery
- Bold, italic, bold+italic, inline code, strikethrough, blockquote, and HR tags
- Backward Find wrap-around
- Italic insertion without a selection
- Empty-line duplication, including the trailing empty line as one blank line
- Open file loads contents and clears modified (after discard confirm)
- A failed Open or Save names the path and leaves the buffer and path unchanged
- Open/New abort when unsaved-change confirmation is cancelled
- New file clears the buffer
- HR Enter shortcut keeps `***` and drops the mirrored closers
- Save-and-quit does not destroy the window if save did not clear modified
- Settings defaults, JSON round-trip, unknown theme fallback, corrupt JSON, value clamping
- A blank font family stays Noto Sans
- Typed spacing, padding, and font size are clamped, and the note is not reloaded
- A size, spacing, or padding value that is not a whole number does not change the setting
- A failed settings save is reported once
- Non-finite settings numbers fall back instead of raising
- Spacing and padding stop at the same maximum that is saved
- `persist_settings` writes current editor values and is a no-op without `@settings`
- Replace current marks the buffer dirty; duplicate and move-line-up do too
- Paste arms one undo group, and a second arm from the same paste does not open another
- Find and replace stay inside the selection captured when the dialog opens, and the dialog reports "n of m"
- A heading prefix selects the first matching heading, ignoring the level indent
- A heading prefix uses the typed character. A named keysym such as `abreve` or `ecircumflexacute` still counts, and Return does not
- Undo and redo set the dirty star from the last New, Open, or Save. Undo back to that text clears the recovery that belongs to the open file
- A moved multi-line selection stays on the moved lines
- Recovery rotation, startup restore/decline, New leaving recovery in place, summaries, save clearing the current copy, sidecar path, and the recovery lock
- Delete Recovery Backup refuses while this window or another live process holds the lock, and removes both copies when it does not
- A failed background backup sets "Recovery not written" until the next successful write

## Manual test checklist

### File operations
- [ ] New file clears editor, tab says "Untitled.md", no `*`
- [ ] New with unsaved changes → Save / Don't Save / Cancel
- [ ] Open existing `.md` file → contents appear, tab shows filename
- [ ] Open with unsaved changes → Save / Don't Save / Cancel
- [ ] Open non-existent / unreadable file → error dialog names the path, editor unchanged
- [ ] Save new file → save dialog appears, file created on disk
- [ ] Save As (Ctrl+Shift+S) → prompts for new filename, checks overwrite
- [ ] Save when file is read-only on disk → error dialog names the path, file and editor unchanged
- [ ] Quit with unsaved changes → yes/no/cancel prompt
- [ ] Quit with no changes → exits immediately
- [ ] Tab shows `* ` prefix after first keystroke
- [ ] `* ` prefix removed after save

### Crash recovery & backups
- [ ] Type text, wait 5+ seconds → `recovery.md` and `recovery.json` update
- [ ] Kill app process (crash) → `emergency_save!` writes the latest text
- [ ] Restart → a dialog offers Restore or start blank. Start blank moves the file to `recovery.md.bak`
- [ ] Restore opens the source file from `recovery.json` when it has one, marked modified. Save writes it back and deletes `recovery.md`
- [ ] New and Open do not rotate `recovery.md`
- [ ] Open Recovery Backup → Latest and Previous show name, time, size, and the first line
- [ ] Open Recovery Backup does **not** delete the file that was just loaded
- [ ] A second window shows that it will not write recovery
- [ ] File → Delete Recovery Backup… does nothing while this window holds the lock
- [ ] After the writer has quit, a window that does not hold the lock can delete the current recovery and the `.bak` copy
- [ ] No recovery data exists → "No Recovery Data" info dialog
- [ ] Undo back to the last save clears the dirty star and that file's `recovery.md`
- [ ] A failed background backup shows "Recovery not written" in the status bar, not a dialog

### Markdown highlighting
- [ ] `# Header` → H1 styling, `#` is muted
- [ ] `##` … `######` → H2–H6
- [ ] `#NoSpace` → NOT highlighted (plain text)
- [ ] `**bold**` → bold content, `**` markers muted
- [ ] `*italic*` → italic content, `*` markers muted
- [ ] `***bold+italic***` → bold italic content, `***` muted
- [ ] `` `code` `` → code colors, backticks muted
- [ ] `~~strike~~` → strikethrough
- [ ] `> quote` → indented, muted quote
- [ ] `---` / `***` / `___` on their own line → separator bar after leaving the line
- [ ] Typing on an HR line shows the raw markers, not the bar
- [ ] Header on line 1, cursor on line 5 → "Headings" button shows header text
- [ ] Multiple headers → popup lists all, indented by level

### Auto-close pairs
- [ ] Type `*` with no selection → `**` inserted, cursor between
- [ ] Type `*` again → scaffolds toward `****` / `***|***` (always scaffold)
- [ ] Type `(` → `()` inserted, cursor between
- [ ] Type `)` on tracked closer → skips over
- [ ] Type `[` → `[]` inserted
- [ ] Type `]` on tracked closer → skips over
- [ ] Arrow Right over `**` → skips 2 chars
- [ ] Arrow Left over `**` → skips 2 chars
- [ ] Open file → auto-close marks reset
- [ ] Max 10 tracked `[`/`(` marks → typing 11+ pairs unsets older marks

### Editing commands
- [ ] Ctrl+B with selection → wraps in `**`
- [ ] Ctrl+B without selection → inserts `****`, cursor in middle
- [ ] Ctrl+I with selection → wraps in `*`
- [ ] Ctrl+I without selection → inserts `**`, cursor in middle
- [ ] Ctrl+Z → undo
- [ ] Paste, then one Ctrl+Z → the whole paste is gone
- [ ] Ctrl+Y → redo, and the dirty star matches the last saved text
- [ ] Ctrl+Shift+D on the last empty line → one new blank line, not two
- [ ] Ctrl+Shift+D → duplicates current line, cursor on new line
- [ ] Ctrl+Up / Ctrl+Down → moves line (cursor column preserved)
- [ ] Ctrl+Up on line 1 / Ctrl+Down on last line → no-op
- [ ] Move line with multi-line selection → block moves, selection preserved
- [ ] Type `***` (scaffolded `***|***`) + Enter → line becomes `***` HR, newline below

### List continuation
- [ ] Type `- item` + Enter → next line starts with `- `
- [ ] Type `* item` + Enter → next line starts with `* `
- [ ] Type `+ item` + Enter → next line starts with `+ `
- [ ] Type `1. item` + Enter → next line starts with `2. `
- [ ] Type `- ` + Enter (empty item) → bullet removed, exits list
- [ ] Indented `- item` + Enter → next line preserves indent

### Find & Replace
- [ ] Ctrl+F → dialog opens
- [ ] Ctrl+F again → focuses existing dialog
- [ ] Find Next / Prev wrap around
- [ ] With a selection, Find and Replace All stay inside it and leave the rest of the file alone
- [ ] The dialog shows "n of m" for the current match
- [ ] Match Case / Regex
- [ ] Invalid regex → error dialog
- [ ] Replace → replaces current selection, finds next
- [ ] Replace All → replaces all, shows count, keeps scroll
- [ ] Escape → closes dialog

### Navigation
- [ ] "Headings" button → popup appears below button
- [ ] Popup stays on screen if it would overflow
- [ ] Double-click / Return → jump
- [ ] Typing selects the first heading with that prefix. There is no search box
- [ ] Typing ế or ă selects the heading that starts with that letter
- [ ] Escape / click outside → close
- [ ] No headers → "No Headers Found"
- [ ] Ctrl+G → Go to Line; valid jump; 0 / too large / non-numeric error
- [ ] Escape closes Go to Line

### View
- [ ] Ctrl+Plus / Minus / 0 → zoom 8–24, reset 12
- [ ] View → Settings opens one window
- [ ] Theme, font family, size, line spacing, and padding apply without closing the window
- [ ] A spacing or padding number outside the range is clamped
- [ ] A value that is not a whole number is put back, with a message
- [ ] Close Settings, quit, reopen → values restored
- [ ] Read-Only Toggle → uneditable, status "Read-Only Mode"
- [ ] Open file while in read-only → switches back to normal
- [ ] Change zoom / spacing / padding, quit, reopen → values restored

### Themes
- [ ] Theme → Sepia / Dark / Light
- [ ] Code, quote, HR, and strike colors follow the theme
- [ ] All UI elements update: menubar, toolbar, text, scrollbar, menus, status
- [ ] Switch theme, quit, reopen → last theme restored
- [ ] Delete or corrupt `~/.markdown_editor_backups/settings.json` → editor still starts with Sepia defaults

### Status bar
- [ ] Word / char / reading time update after typing pauses
- [ ] Status center shows filename
- [ ] Status right shows "Edit Mode" / "Read-Only Mode"

## Regression test triggers

When changing X, re-test Y:

| Change | Re-test |
|---|---|
| `parse_line` regex | Headers, bold, italic, `***`, code, strike, quote, HR |
| Auto-close logic | Scaffold `*` / `` ` ``, skip `[` / `(`, reset on open |
| `handle_return` | Lists + HR shortcut |
| `move_line_up/down` | Selection stays on the moved lines, first/last line |
| `save_file` / `save_as_file` / `confirm_discard_changes` | New, Open, Recovery, Quit; a failed write names the path |
| `apply_theme` | Sepia, Dark, and Light; code/quote/HR/strike tags |
| `persist_settings` / `UserSettings` | Restart restores theme/zoom/spacing/padding; corrupt JSON still starts |
| `replace_all` | Cursor, scroll, backrefs |
| Backup logic | Idle trigger, startup rotate, recovery without clobber, undo clearing an owned recovery, delete while the lock is held |
