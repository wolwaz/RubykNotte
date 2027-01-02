# Changelog

All notable versions of RubykNotte are documented here.

Format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [0.7.0] — unreleased — `v0.7`

Interface text is easier to read. The note's own font is unchanged.

### Added
- Interface size, separate from the document font and from zoom. Noto Sans stays the interface family. The default is 11 pt. The range is 9–14
- Settings has an Interface size field. A change applies immediately and is saved in the existing settings file
- A settings file from v0.6 has no interface size. It loads as 11

### Changed
- Menus, the toolbar, the status bar, Settings, Find and Replace, Go to Line, the heading list, and the recovery chooser use that size
- Toolbar and menu buttons have a little more padding. The groups are unchanged, and there are still no icons
- Dialog fields, radios, checks, and buttons are slightly easier to hit
- The editor's focus ring uses the theme accent. The resting border stays the quiet theme border. Keyboard focus on buttons uses that same accent. A disabled toolbar button is muted

---

## [0.6.0] — unreleased — `v0.6`

One settings page for how the page looks.

### Added
- View → Settings opens one window. It is not a document tab
- Theme, font size, and font family. Noto Sans stays the default. The family applies to the note without reloading it. Headings, bold, italic, and strike use that family. Inline code stays Courier
- Line spacing, horizontal padding, and vertical padding are typed numbers. A value outside the range is clamped: spacing 0–40, padding 2–100. A change applies immediately and is saved

### Changed
- View no longer has Increase or Decrease for line spacing or text padding. Zoom in, zoom out, and reset zoom stay
- Sepia, Dark, and Light use a sandy palette. Paper, ink, selection, and the focus ring stay warm. Light is no longer gray, and the selection is no longer blue. The names stay the same. Editing the colors from Settings is still later
- Buttons, menu items, checks, radios, fields, the font list, separators, and the scrollbar use that same sand. Clam's gray bevel and blue mark are not left on those controls
- The roadmap still has an editable color palette and another try at the GUI. Those stay later. The sandy colors above are the built-in themes only

### Fixed
- Settings entries, radios, and the font list use the ttk styles for the current theme. The window itself stays a Tk toplevel, because ttk has no toplevel
- A size, spacing, or padding value that is not a whole number is put back, and the editor says what range it wanted. A number outside that range is still clamped
- A settings file that cannot be written is reported once. The change stays on screen for this session
- Settings opens the whole page. Theme radios and the Close button do not take a widget font; ttk has no `-font` on those controls, and the font comes from the style. The font list is bound with a direct Tcl call, because Ruby/Tk's `bind` adds brackets and Tk then rejects the event

### Validation
- Headless coverage for the font family default, a blank family, and typed spacing and padding
- Settings opens on a real Tk window

---

## [0.5.3] — unreleased — `v0.5.3`

Heading type-ahead follows the character that was typed.

### Fixed
- Typing in the heading popup uses the printable character, not the Tk keysym name. A heading that starts with `ế`, `ă`, `ơ`, or another letter Tk calls `ecircumflexacute`, `abreve`, or `ohorn` can be reached by its prefix. A tone on the name still counts when the event has no character
- Return, Escape, and the arrow keys are not typed into the prefix. They keep their own jobs

### Changed
- The roadmap now says the screen stays calm, the editor stays reliable and easy to move through, and the person writing comes first

### Validation
- Regression coverage for a named keysym that also has a character, a compound name such as `ecircumflexacute` with no character, and a key that must not join the prefix
- A real Tk window is still needed to confirm a Vietnamese heading prefix

---

## [0.5.2] — unreleased — `v0.5.2`

Find and heading jump. No new writing surface.

### Added
- Find and replace stay inside the selection that was active when the dialog opened. With no selection, they still search the whole file
- The find dialog shows which match this is, as "n of m"
- Typing in the heading popup jumps to the first heading with that prefix. The indent is ignored. There is no second search field. A one-second pause starts a new prefix

### Fixed
- Opening Find no longer crashes on a frozen empty match-count string. The dialog finishes building, so its buttons and Enter work
- Match Case and Regex now change the search. The checkboxes were storing their value on the widget, not on the dialog
- The status bar shows the filename on startup. It was being set on the label instead of the editor
- Replace and Replace All do nothing while the note is read-only. Find still works

### Validation
- Regression coverage for an in-selection find and replace, the match count, and the heading prefix
- A real Tk window is still needed to confirm the count label and the keypress jump

---

## [0.5.1] — unreleased — `v0.5.1`

Editing reliability. No new writing features.

### Fixed
- Paste is one undo step. Control-v and the paste virtual event share one group, so the second event does not open another
- Undo and redo set the dirty star from the text last written by New, Open, or Save. Undo back to that text clears the star and that file's recovery, so the next launch does not offer text that was already undone. A recovery for another file is left alone. Redo of an unsaved edit turns the star back on. A restored recovery stays dirty until it is saved
- Moving lines keeps the selection on the moved lines. Move down follows that selection when the cursor is on the last line
- Duplicating the empty line at the end of a file adds one blank line, not two
- A failed Open, Save, or recovery read names the path and says the open document was left unchanged. The editor stays open
- File → Delete Recovery Backup… removes the current recovery and the previous copy. It refuses while this window, or another live window, holds the recovery lock
- A failed crash-recovery write shows "Recovery not written" in the status bar instead of a dialog. The note clears after the next successful write or save

### Changed
- Docs describe the v0.5.1 undo, recovery, and file-error behavior. The settings page, font family, numeric spacing, and per-format styles stay on the roadmap and are not in this release

### Validation
- Regression coverage for the paste undo pair, the saved-text dirty flag, multi-line move selection, and the trailing empty-line duplicate
- Regression coverage for failed open and save, recovery delete, and the backup warning
- A real Tk window is still needed to confirm one Ctrl+Z removes a whole paste

---

## [0.5.0] — unreleased — `v0.5.0`

UI consistency pass. No new editor features. The text widget stays; the chrome around it is what changed.

### Changed
- Menu bar buttons are flat at rest (hover/pressed only). Toolbar buttons keep a solid border. A thin separator sits between the two bars.
- Toolbar is grouped: Bold/Italic (with actual bold/italic fonts), then H1–H3, then H4–H6, then Undo/Redo. Read-Only shows a pressed state when active.
- Current heading moved off the Headings button into the status bar. Status order: words / chars / time, current heading, filename, Edit or Read-Only.
- Fake single notebook tab dropped. Filename lives in the window title (`name — RubykNotte`, with `*` when dirty) and the status bar.
- Find & Replace, Go to Line, recovery chooser, and headings popup use the active theme colors. Fixed dialog sizes removed so content can size itself.
- Neutral Light theme added (plain light, not warm). Sepia and Dark stay. Persisted the same way as the others.
- Extra 15px pad around the text frame removed so only the user text-padding setting controls the margin.

### Validation
- Manual GUI check recommended for menu/toolbar feel, theme switching, dialog theming, and status/title updates.

---

## [0.4.3] — unreleased — `v0.4.3`

Crash recovery is easier to get back, and harder to overwrite by accident.

### Changed
- Startup asks before touching a non-empty `recovery.md`: Restore, or start blank
- Starting blank rotates that file to `recovery.md.bak` once. New and Open no longer rotate it
- `recovery.json` remembers the source path and filename. Restore opens that file, still marked unsaved, so Save writes it back
- A successful Save or Save As deletes the current recovery. The previous `.bak` copy stays
- Open Recovery shows Latest and Previous with the source name, time, size, and first text line
- Only the first RubykNotte window writes recovery. A second window is told it will not

### Validation
- Regression coverage for rotation, startup restore/decline, New leaving recovery in place, summaries, save clearing the current copy, the sidecar, and the recovery lock

---

## [0.4.2] — unreleased — `v0.4.2`

Fix slice on top of **v0.4.1**. No new editor features. Crash recovery is unchanged (left for 0.4.3).

### Fixed
- A settings file with a non-finite number such as `1e999` falls back to defaults instead of stopping startup
- Line spacing cannot go above 40, and text padding cannot go above 100, so the value on screen is the value that is saved
- Replace and Replace All mark the document dirty
- Move line up/down and duplicate line mark the document dirty
- Ctrl+Shift+D duplicates the line. Tk's Ctrl+D "delete character" binding no longer steals that shortcut
- Ctrl+Up / Ctrl+Down are bound for both `Control-Up` and `Control-Key-Up`, and the Text class no longer keeps those keys

### Validation
- Regression coverage for non-finite settings, spacing/padding caps, replace dirty state, duplicate, and move-line-up

---

## [0.4.1] — 2026-10-11 — `v0.4.1`

Incremental slice on top of **v0.3.0**. Persistent local settings only. No new editor subsystems.

### Added
- `UserSettings` reads and writes `~/.markdown_editor_backups/settings.json`
- Theme, zoom (font size), line spacing, and text padding survive restarts
- Settings are saved on theme/zoom/spacing/padding changes and on a clean quit
- Corrupt or unknown settings fall back to defaults so the editor still starts

### Validation
- Regression coverage for defaults, round-trip, unknown theme, corrupt JSON, clamping, and `persist_settings`

---

## [0.3.0] — 2026-08-23 — `v0.3.0`

Builds on **v0.2.0** with richer Markdown highlighting, safer file workflows, and writing-comfort controls.

### Added

#### Markdown highlighting
- **Bold+italic** (`***text***`) via a dedicated `bold_italic` tag
- **Inline code** (`` `code` ``) with theme-aware background and Courier
- **Strikethrough** (`~~text~~`)
- **Blockquotes** (`>`), indented and muted
- **Horizontal rules** (`---`, `***`, `___`): rendered as a centered separator when the cursor is not on that line (or on a full-document parse); while typing on the line, markers stay editable
- Theme tokens for `code_bg` / `code_fg`, `blockquote_fg`, `hr_color`, and `strike_fg`

#### Editing
- Horizontal-rule shortcut: a scaffolded `***|***` pair plus Enter keeps `***` and inserts a newline, then force-renders the rule
- Symmetric `*` / `` ` `` pairing always scaffolds so `**`, `***`, and ``` can be typed through auto-close
- Adjustable editor **text padding** (View → Increase / Decrease Text Padding)
- Go to Line dialog closes with Escape (and the window close button)

#### Safety
- Unsaved-changes confirmation on **New**, **Open**, and **Open Recovery Backup** (Save / Don't Save / Cancel)
- Backup rotation on startup so the previous session's recovery file is kept as `recovery.md.bak`
- Recovery restore no longer calls `new_file` (that path rotated backups and could destroy the file just chosen)

### Changed
- Window title is `RubykNotte v0.3.0`
- View menu labels: "Increase/Decrease Line Spacing"
- Recovery picker shows primary and secondary timestamps when both backups exist
- New / Open clear the buffer with `delete` before loading, then reset undo and auto-close marks

### Fixed
- New and Open could discard unsaved work with no prompt
- Opening a recovery backup could rotate/overwrite the backup that was about to be loaded
- KeyPress auto-pairing block indentation (behavior preserved: always-scaffold for `*` / `` ` ``)

### Still limited / not done
- Multi-tab support still not implemented (single Notebook tab)
- Fenced code blocks, links, images, tables, and task lists are still out of scope
- Nested mixed emphasis inside other spans remains line-parser limited
- Theme, zoom, and padding are not persisted across restarts
- Periodic named autosave and long-term version history remain future work

### Validation
- CI: `ruby -c tknote.rb` and `ruby -Itest test/regression_test.rb`
- Regression coverage added for the new highlighter tags, unsaved-change confirmation, recovery-safe new-file clearing, and the HR Enter shortcut
- Manual GUI testing is still required for pairing, themes, and popups

---

## [0.2.0] — 2026-08 — `main`

Promoted from the `test` integration branch. Builds on **v0.1.0** with reliability, editing, testing, and documentation improvements.

### Added

#### Application and editing
- Expanded application architecture and centralized theme/design configuration
- Markdown highlighting extended through **H1–H6** (not only H1/H2)
- Find/Replace retained and hardened (forward/backward, wrap, replace current, Replace All, regex, match case)
- Header navigation popup with full H1–H6 discovery
- Editing helpers: bold/italic insertion, header insertion (H1–H6), list continuation, line movement, line duplication, Markdown auto-pairing with mark tracking
- Smarter cursor movement around Markdown delimiter pairs
- Adjustable font zoom and line spacing
- Read-only mode and live status (words, characters, reading time, filename, editor mode)
- Sepia and Dark themes with broader widget styling
- Paste-triggered re-parse and debounced parse / current-header updates
- File workflows: New, Open, Save, **Save As**, Quit
- Explicit `edit_separator` usage and cleaner undo boundaries around formatting actions

#### Reliability and safety
- Persistent emergency backup/recovery under `~/.markdown_editor_backups/`
- Atomic backup writes
- Application-level crash handler that attempts an emergency save before exit
- Recovery menu entry to open primary or secondary backup
- Timer cleanup on quit; safer shutdown path when save does not clear modified state

#### Automated testing and CI
- GitHub Actions CI (Ruby 4.0.5)
- Syntax check: `ruby -c tknote.rb`
- Minitest regression suite loadable without starting the GUI or requiring Tile on the runner
- Coverage for header detection, backward Find wrap, italic insertion, empty-line duplication, open-file clean state, and save-and-quit behavior
- Test doubles updated for `reset_auto_close_tracking` and `mark_modified`

#### Documentation
- Architecture, event-flow, Markdown parser, TkText, testing guide, and limitations docs under `doc/`

### Fixed
- Regression test failures caused by FakeEditor missing `reset_auto_close_tracking` and EditorPane italic path calling `mark_modified` on nil `@app`
- Several undo/edit-separator and modified-flag edge cases relative to the v0.1.0 baseline

### Still limited / not done
- Multi-tab support still not implemented (single Notebook tab)
- Full Markdown (code blocks, links, blockquotes, tables, task lists) still out of scope
- Some GUI behaviors remain platform-dependent (popups, ttk styling)
- Automatic periodic autosave and long-term version history are future work; current safety is crash/emergency recovery

### Validation
- CI validates syntax and runs the regression suite
- Manual GUI testing is still required for full platform coverage

---

## [0.1.0] — 2026-08

Initial public baseline of the Ruby/Tk Markdown note editor.

### Added

- Single-window Markdown editor built with Ruby and Tk/ttk
- Centralized theme module (Sepia and Dark) with shared spacing and fonts
- Line-based Markdown highlighter for **H1**, **H2**, **bold**, and **italic**
- Find & Replace dialog (forward/backward, wrap, replace current, replace all, regex, match case)
- Header navigation popup for H1/H2 headings
- Status bar: words, characters, reading-time estimate, filename, Edit / Read-Only mode
- Editing helpers: bold/italic shortcuts and toolbar buttons, H1/H2 insert, list continuation, auto-pairing, delimiter-aware arrow movement, line move, line duplicate
- Zoom and line-spacing controls
- Read-only toggle
- Go to Line dialog
- New / Open / Save / Quit with unsaved-changes prompt on quit
- Basic regression test harness under `test/` and CI workflow

### Known limitations

- Only one document tab is supported (Notebook UI is present but single-tab)
- Headers H3–H6 are not highlighted or listed in navigation
- No crash-recovery backups or autosave
- No Save As command
- No overwrite confirmation when choosing an existing path in the Save dialog
- Undo could clear the entire buffer after Open or heavy editing (see issue #19)
- No support for code blocks, links, blockquotes, tables, or task lists
- Header popup and some selection behaviors remain rough on certain platforms
