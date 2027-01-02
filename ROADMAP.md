# RubykNotte Roadmap

Direction for RubykNotte: a fast, lightweight, **writer-focused** Markdown editor built entirely with **Ruby and Tk**.

## Philosophy (do not break these)

1. **Responsiveness first** — typing, scrolling, searching, and file load stay snappy.
2. **Useful for writers and planners** — features must earn their place at the keyboard.
3. **Plain local Markdown** — normal `.md` files, no proprietary format, no cloud requirement.
4. **No Electron, no bundled AI** — pure Ruby + system Tk; keep the dependency surface tiny.
5. **Improve, don’t rewrite** — prefer small, reversible changes over tearing out a working editor core.
6. **Modular and customizable over time** — build toward configurable components without prematurely turning RubykNotte into a framework.
7. **Calm on screen** — the window stays comfortable. Quiet colors, familiar controls, and enough room to read. Decoration that does not help writing does not stay.
8. **Reliable, and easy to move through** — an edit is not lost, a command does what its name says, and the way to a heading or a place in the file stays obvious. A feature earns its place only if it helps writing, planning, or finding something.
9. **The person writing comes first** — responsiveness, safety, a calm screen, and useful features all serve that. When they pull apart, keep the writing experience. A change that makes the editor harder to trust, harder to learn, or harder to navigate does not ship.

Features are added only when they help writing, planning, editing, safety, navigation, or organization **without** undermining responsiveness or making the screen noisier.

---

## Current release: v0.6

`v0.6` is the settings page. View → Settings opens one window, not a document tab. It edits the existing settings file: theme, font size, font family, line spacing, and padding. Noto Sans stays the default. A typed number outside the range is clamped. The change applies immediately and is saved. Increase and Decrease for spacing and padding are gone. Zoom stays.

`main` has the v0.5.0 UI pass: menu and toolbar are distinct, the current heading lives in the status bar, a neutral Light theme is available, custom dialogs follow the theme, and the fake single tab is gone. The window title is `filename — RubykNotte`.

`v0.5-split` is the rest of this release. The editor is split into modules, and the paths that could drop an edit, point Save As at the wrong file, or refuse to start are closed. No new writing subsystem yet.

`v0.5.1` is the editing reliability slice. Paste is one undo group. Undo and redo follow the text from the last New, Open, or Save, and undo back to that text clears that file's recovery. A moved selection stays on the moved lines. A failed Open or Save names the path and leaves the document unchanged. Delete Recovery Backup refuses while this window holds the lock.

`v0.5.2` is find and heading jump. Find and replace stay inside the selection when the dialog opens on one, and the dialog shows which match this is. Typing in the heading popup jumps to the first heading with that prefix.

`v0.5.3` keeps that jump for letters Tk names instead of printing (`eacute`, `abreve`, `ohorn`, `ecircumflexacute`, and the rest). The prefix uses the typed character. Return, Escape, and the arrow keys stay on their own bindings.

### Already in place

#### Core editor
- [x] Single-window Ruby/Tk editor with undo-capable Tk Text
- [x] Centralized theme module (Sepia, Dark, Light) + Clam ttk base styling
- [x] Line-based Markdown highlight: H1–H6, bold, italic, bold+italic, inline code, strikethrough, blockquotes, horizontal rules
- [x] Find / Replace (forward, backward, wrap, replace, replace all, regex, match case)
- [x] Header navigation popup (H1–H6), including close on a click outside the list
- [x] Status bar: words, characters, reading-time estimate, current heading, filename, Edit / Read-Only
- [x] Zoom, adjustable line spacing, and editor padding
- [x] Go to Line

#### Editing comfort
- [x] Bold / italic shortcuts and toolbar actions (B/I use bold/italic fonts, and size to the label)
- [x] H1–H6 toolbar insertion (grouped, and sized to the label)
- [x] List continuation (`-`, `*`, `+`, numbered)
- [x] Auto-pairing for `*`, `` ` ``, `[]`, `()` with mark tracking. `*` / `` ` `` scaffold, except a space typed between a line-start `*` pair, which drops that closer
- [x] Arrow-key skip over Markdown delimiters
- [x] Move line / block up–down; duplicate line. A move that starts on line 1 is refused, and the heading cache is rebuilt immediately
- [x] Manual `edit_separator` boundaries around major edits
- [x] Save As with overwrite confirmation. A failed write does not change the open path
- [x] Horizontal-rule Enter shortcut from a scaffolded `***` pair
- [x] Undo / Redo on the toolbar. Both follow the last New, Open, or Save instead of always turning the star on
- [x] Read-only disables the editing buttons and ignores edit commands until New, Open, or Restore

#### Safety (baseline)
- [x] Emergency crash recovery under `~/.markdown_editor_backups/`
- [x] Atomic backup write; primary + `.bak` rotation (including on startup)
- [x] Recovery text and sidecar are both written before either live file is replaced
- [x] Exclusive recovery lock, so a second window does not overwrite the first
- [x] A save deletes a recovery only when the sidecar shows that save owns it
- [x] Open Recovery Backup menu action (does not rotate away the chosen file)
- [x] Crash handler attempts emergency save before exit
- [x] Unsaved-changes prompt on Quit, New, Open, and Recovery
- [x] Undo and redo follow the last New, Open, or Save. Paste marks the document dirty and refreshes highlighting

#### Engineering
- [x] Modules: `tknote.rb` launches; `markdown_editor.rb`, `editor_pane.rb`, `markdown_highlighter.rb`, `find_replace_dialog.rb`, `theme.rb`, and `user_settings.rb` hold the app. Load from `lib/` or the script directory
- [x] Regression suite (Minitest) loadable without GUI
- [x] CI: syntax check of the launcher and every module, then the regression tests
- [x] Docs under `doc/` (architecture, event flow, parser, limitations, testing)

### Still rough (known gaps)

- [x] Find in a selection, and a visible match counter (`v0.5.2`). Zero-width replace and "replace only the real current match" are done
- [ ] Nested mixed emphasis inside other spans remains limited
- [x] Header popup type-ahead (`v0.5.2`). A named letter still extends the prefix (`v0.5.3`). Outside-click close is done
- [ ] CI never opens a real Tk window, and it still pins Ruby 4.0.5
- [ ] Multi-tab. Needed later for companion files, together with split screen and a file tree. Not part of this release

---

## Near term — stabilize before expanding

Goal: make the current surface trustworthy. No big new subsystems until these feel solid.

### Reliability and safety

- [x] Unsaved-change confirmation for New and Open
- [x] Dirty state after undo, redo, and paste
- [x] Atomic document save. Save As keeps the previous path when the write fails
- [x] Recovery lock, atomic text-plus-sidecar write, and an ownership check before delete
- [x] Clearer file read/write errors (`v0.5.1`)
  - [x] Name the path that failed, and say whether the open document was left unchanged
  - [x] A failed Open or Save returns to the editor instead of stopping it
- [x] Undo and redo for the remaining edit kinds (`v0.5.1`)
  - [x] Format, replace, paste, and line move each sit between one pair of undo separators. Paste ignores a second arm from the same Ctrl+V
  - [x] Undo and redo set the dirty star from the last New, Open, or Save. Recovery stays dirty until it is saved
- [ ] Shortcuts on Linux, macOS, and Windows, where Tk is available
  - [ ] Record the key sequences Tk actually delivers for Ctrl+Shift+D, Ctrl+Plus, and the arrows
  - [ ] Stop any of those sequences that still hit a Text-class binding
- [ ] Recovery folder cleanup
  - [x] A manual delete that refuses to run while this window holds the lock (`v0.5.1`)
  - [ ] An optional age limit, off by default

Autosave is not part of this pass. Crash recovery already covers a crash. The extra autosave belongs with snapshots and diff, and it waits until that work starts.

### Editor polish

- [x] Zero-width regex replace inserts at the cursor
- [x] Replace Current changes a selection only when it is the current match, and expands regex captures
- [x] Find Next starts at the cursor, or just after the current selection
- [x] Bold and italic leave the cursor after the closing marks
- [x] Triple-asterisk bold+italic highlighting (nested mixed spans still limited)
- [x] Header popup closes on an outside click
- [x] Formatting buttons shrink to their labels
- [x] Find / Replace, the rest of it (`v0.5.2`)
  - [x] Limit find and replace to the current selection
  - [x] Show which match this is, as "n of m"
- [x] Header popup type-ahead (`v0.5.2`)
  - [x] Typing jumps to the first heading with that prefix
  - [x] Do not add a second search field unless the prefix jump is not enough
  - [x] A letter Tk names (`eacute`, `abreve`, `ohorn`, `ecircumflexacute`) still extends the prefix (`v0.5.3`)
- [x] Line and block move (`v0.5.1`)
  - [x] Refuse a move that would leave the document
  - [x] Rebuild the heading cache immediately
  - [x] Keep a multi-line selection on the moved lines (`v0.5.1`)
- [x] Empty-line duplicate stays a single blank line, including at the end of the file (`v0.5.1`)

### UI consistency

- [x] Centralize colors, fonts, spacing (Theme module)
- [x] Keep Clam + explicit ttk style overrides
- [x] Keep Tk Text as the editing surface
- [x] Tighten toolbar grouping and spacing (`v0.5.0`)
- [x] Restyle dialogs / status for theme consistency (`v0.5.0`)
- [x] Neutral **Light** theme (`v0.5.0`)
- [x] Persist last theme, font size, spacing, and padding locally (`v0.4.1`)
- [x] Menu buttons flat at rest; toolbar buttons keep border; separator between bars (`v0.5.0`)
- [x] Current heading in status bar; filename in title and status (`v0.5.0`)
- [x] Read-only locks editing buttons and commands (`v0.5-split`)
- [x] B, I, and H1–H6 use natural width instead of the clam 11-character minimum (`v0.5-split`)
- [x] Interface size, separate from the document (`v0.7`)
  - [x] Noto Sans, default 11 pt, range 9–14. Zoom still changes only the note
  - [x] An older settings file without the key loads 11
  - [x] Menus, toolbar, status bar, settings, find, go to line, headings, and recovery use it
- [x] Controls are a little easier to hit, without a new layout (`v0.7`)
  - [x] Toolbar groups stay: emphasis, H1–H3, H4–H6, undo/redo, Read-Only on the right. No icons
  - [x] Menu buttons stay flat at rest and line up with the toolbar
  - [x] The editor focus ring uses the theme accent. The unfocused border stays quiet

### Configuration foundation

- [x] Introduce a small local settings layer for persistent user preferences (`v0.4.1`)
- [x] Persist theme, font size, line spacing, and editor padding across restarts (`v0.4.1`)
- [x] Keep settings storage simple, local, and easy to extend later
- [x] Avoid coupling settings persistence to any future plugin/modular system

### Engineering

- [x] Split the editor out of the single launcher file (`v0.5-split`)
- [ ] CI
  - [ ] Move the Ruby pin from 4.0.5 to 4.0.8, or a newer 4.0 patch that still runs the suite
  - [ ] Keep the suite headless
  - [ ] Add a short manual checklist for real Tk: startup, paste, undo dirty state, headings popup, read-only

---

## Next — writing comfort

`v0.6` adds the settings page. Preferences from this list are edited there. They do not each get their own dialog. The items still open below wait for a later release.

- [x] Runtime font size (zoom) and line spacing
- [x] Editor font family (required) (`v0.6`)
  - [x] Required customization, not an optional extra. Noto Sans stays the default
  - [x] Chosen on the settings page and saved in the existing settings file
  - [x] Apply it to the text widget without reloading the document
  - [x] Body text uses this family. A format style may override one format later
- [x] Line spacing and padding as numbers (`v0.6`)
  - [x] The values already persist. View no longer changes them with Increase and Decrease
  - [x] On the settings page, separate numbers for line spacing, horizontal padding, and vertical padding
  - [x] A typed value outside the current range is clamped: spacing 0–40, padding 2–100
  - [x] View → Increase Line Spacing, Decrease Line Spacing, Increase Text Padding, and Decrease Text Padding are gone
  - [x] Zoom in, zoom out, and reset zoom stay. Those change font size, not spacing
- [x] Adjustable editor padding
- [ ] Per-format Markdown styles
  - [ ] The highlight styles are fixed today: one size and color per heading, plus bold, italic, code, quote, strike, and the horizontal rule
  - [ ] The user can restyle each of those formats. Properties are only what a text tag can apply: color, background, font, size, alignment, and spacing
  - [ ] Skip a property the widget cannot apply. Do not invent a layout the text widget does not have
  - [ ] Display only. The file stays plain Markdown, and detection of a span does not change
  - [ ] A property the user has not set keeps the theme. Reset returns that format to the theme
  - [ ] Stored in the existing settings file and edited on the settings page
  - [ ] Nested mixed emphasis stays limited. A custom style does not fix that
- [ ] Reading-width presets: Narrow / Comfortable / Wide / Full
  - [ ] Change the measure on screen only. Do not rewrite the file
  - [ ] Remember the last preset
- [ ] Focus mode (hide nonessential chrome)
  - [ ] Hide the menu, toolbar, and status bar
  - [ ] One keystroke leaves it, and the same keystroke enters it
- [ ] Fullscreen writing mode
  - [ ] Use the window manager's fullscreen
  - [ ] Leave it independent of focus mode, so fullscreen can keep the toolbar
- [ ] Typewriter scrolling (active line near center)
  - [ ] After an edit, scroll so the caret stays near the vertical center
  - [ ] A View menu item turns it off
- [ ] Configurable word wrap
  - [ ] Word, character, or off
  - [ ] Persist the choice
- [ ] Stronger current-line / selection visibility
  - [ ] A quiet current-line background that still works in all three themes
  - [ ] Do not restyle the selection away from the theme's selection color

---

## Later — color palette and another try at the GUI

Not part of `v0.6`. The settings page is the place these will be edited. Neither one adds a panel, a tab, or a second editor.

- [ ] Color palette
  - [ ] Sepia, Dark, and Light stay. A palette is the colors inside the window, not a fourth theme name and not a per-format style
  - Built-in Sepia, Dark, and Light are already sandy. Choosing different colors on the settings page is still this item
  - [ ] Edited on the settings page, under Appearance
  - [ ] Text stays easy to read. A color that is only decoration does not stay
  - [ ] The file stays plain Markdown
- [ ] Another try at the GUI
  - [ ] Look again at the menu bar, toolbar, and status bar as one window
  - [ ] Keep familiar controls. Do not add decoration that does not help writing
  - [ ] Start only after the settings page has been used

---

## Next — large-document navigation

Supports the “large Markdown” goal without leaving plain files.

- [x] Basic go-to-heading popup
- [x] Go to line
- [ ] **Sidebar workspace** — collapsible auxiliary panel for navigation and writing tools
  - [ ] Header navigation / heading outline
  - [ ] Search / Replace
  - [ ] TODO list
  - [ ] Design the sidebar so additional panels can be added later without making it permanently cluttered
  - [ ] Allow the sidebar to collapse to maximize editor space
  - [ ] First version reuses the heading cache and the existing find dialog. No new document model
- [ ] Searchable quick-jump-to-heading
  - [ ] Filter the existing heading cache as the user types
  - [ ] Enter jumps and closes. Escape closes without moving
- [ ] Heading fold / unfold (and fold-to-level)
  - [ ] Fold the body under one heading
  - [ ] Fold everything below a chosen level
  - [ ] Unfolding changes the view only, never the file
- [ ] Back / forward navigation history
  - [ ] Record heading jumps and go-to-line
  - [ ] Two shortcuts, and a cap so the list cannot grow without limit
- [ ] Simple bookmarks
  - [ ] Store file path plus line in the local settings, or a sidecar next to the file
  - [ ] A bookmark is invalid, not fatal, when the line no longer exists
- [ ] Search match counters and clearer result navigation
  - [ ] Same "n of m" as the near-term find work
  - [ ] Next and previous wrap, and say when they wrap

The sidebar is intentionally a **future subsystem**, not a near-term release requirement. Its initial purpose is to bring existing navigation and editing tools into one collapsible workspace, while leaving room for additional panels later.

---

## Later — deeper Markdown (still plain text)

Stay line-friendly and performance-aware; avoid a full CommonMark rewrite unless needed.

- [x] H1–H6, bold, italic, bold+italic
- [x] Basic list continuation and auto-pairing
- [x] Inline code, blockquotes, horizontal rules
- [ ] Highlight more syntax, in this order, still line-local
  - [ ] Lists and task lists
  - [ ] Links
  - [ ] Fenced code, which is the first one allowed to look at a start line and an end line
  - [ ] Tables and images after those three are solid
- [ ] Styled Raw mode (editable Markdown with quieter syntax)
- [ ] Nested list continuation
  - [ ] Enter keeps the indent and the marker
  - [ ] Enter on an empty item removes that item instead of making another blank one
- [ ] Better paired-symbol deletion
  - [ ] Backspace between an auto-inserted pair removes both sides
  - [ ] Do not delete a pair the user typed by hand unless the closer is still the tracked one
- [ ] Small helpers: link insert, image insert, simple table scaffold
- [ ] Task-list toggle
  - [ ] One shortcut flips `- [ ]` and `- [x]` on the current line
  - [ ] It does nothing on a line that is not a task
- [ ] TOC generation into the document
- [ ] Optional footnotes if they stay lightweight

---

## Later — preview and layout

Preview must stay **debounced** and independent of the typing path.

- [ ] Rendered Markdown preview
- [ ] Raw / Styled Raw / Rendered modes
- [ ] Simple split (horizontal or vertical). Also a prerequisite for companion files, not only for preview
- [ ] Optional multiple views of one file (only if memory stays sane)
- [ ] Save/restore simple layout state locally

---

## Later — writer workflow (local only)

Aligned with planners/writers; still no cloud and no proprietary store.

### Companion files

Wanted, but advanced. Not until more than one file can be open and visible.

- [ ] Tabs, so more than one Markdown file stays open
- [ ] Split screen, so two of those files can be on screen together
- [ ] A file tree for the folder
  - [ ] Show the files
  - [ ] Sort them
  - [ ] Open a file from the tree into a tab
- [ ] Companion grouping on top of that tree
  - [ ] Companions stay ordinary Markdown. No special file format
  - [ ] A main file can sit beside related notes (characters, timeline, research, and so on)
  - [ ] The tree shows that group without hiding the rest of the folder

### Optional metadata

- [ ] Optional YAML front matter
- [ ] Titles / tags only if they never break plain-Markdown usability
- [ ] Simple related-note links / backlinks **if** they stay file-based and fast

### Stats and revision

- [x] Whole-document word / char / reading-time stats
- [ ] Selection and session word counts
- [ ] Optional daily writing goal
- [ ] Lightweight TODO / annotation markers in Markdown itself

History (autosave, snapshots, and diff) is specified in the next section. It is one feature, and it is not part of the stats work.

### Settings

The settings file already exists. What is missing is one place to edit it. Later preferences are added to that page, not to a new dialog each time.

- [x] Local settings file for theme, font size, line spacing, and padding (`v0.4.1`)
- [ ] Settings page
  - [x] One window, opened from the menu. Not a document tab, and not a plugin panel (`v0.6`)
  - [x] It reads and writes the existing settings file. No second store (`v0.6`)
  - [x] First contents are the settings that already persist: theme, font size, line spacing, and padding. Spacing and padding are typed numbers, not Increase or Decrease. A change applies immediately and is saved (`v0.6`)
  - [ ] Later controls are grouped in sections (Appearance, Editor, Safety) instead of a new window per setting. Appearance is the only section so far (`v0.6`)
  - [x] A missing or corrupt settings file still starts the editor on defaults. The page is not required for startup
  - [x] File-specific state stays off this page. Bookmarks and a per-note position stay with the file or a sidecar
- [ ] Extend that same file, and edit the new values from the settings page
  - [ ] Recovery on/off and confirmation toggles, under Safety
  - [x] Font family, under Appearance. Required. Noto Sans stays the default (`v0.6`)
  - [ ] Per-format style overrides, under Appearance, when that editor exists. No override means the theme style
  - [ ] Wrap and reading-width preset when those exist, under Editor
  - [ ] The snapshot change threshold, but only when history is built. Do not add the control ahead of snapshots
- [ ] Shortcut viewer on that same page; customizable bindings only if complexity stays low
  - [ ] A read-only list of the current bindings first
  - [ ] Custom bindings only after that list is correct on each platform

---

## Later — history (autosave, snapshots, diff)

Not this release. These three ship together. Crash recovery stays the crash net and is not replaced by this.

The extra autosave exists to produce snapshots. Diff is how those snapshots are read. There is no diff view until a snapshot exists, and there is no snapshot setting until this work starts.

- [ ] Change threshold
  - [ ] The user chooses how much text must change before a new snapshot is kept
  - [ ] Store it in the existing settings file
  - [ ] Do not add the setting on its own, ahead of snapshots
- [ ] Snapshots of the open file
  - [ ] Local copies only. Not a version-control system
  - [ ] The autosave creates one after the threshold is crossed
  - [ ] One manual command can keep a snapshot too, if it stays a single command
  - [ ] Restore puts that text back and leaves the document unsaved
- [ ] Autosave
  - [ ] On/off
  - [ ] Writes a snapshot. It does not overwrite the user's file, and it does not write `recovery.md`
  - [ ] Skips a read-only buffer, and skips an untitled buffer until it has a path
- [ ] Diff
  - [ ] Compare the current buffer with a snapshot
  - [ ] Compare two snapshots
  - [ ] Built after the snapshot list exists

---

## Safety roadmap (beyond crash recovery)

Crash recovery is the floor. The history feature above is the next safety work, and it is not started yet.

- [x] Emergency / idle backup to recovery files
- [x] Crash-time emergency save attempt
- [x] Unsaved-change confirmation on New / Open / Recovery / Quit
- [x] Exclusive lock, atomic sidecar, and delete-only-if-owned (`v0.5-split`)
- [ ] History: threshold, autosave, snapshots, and diff. Specified above. Not now
- [ ] Recovery cleanup tools. Steps are under near-term reliability

---

## Experimental (explicitly low priority)

Architecture stress tests — not commitments.

- [ ] Command palette
- [ ] Multi-cursor / column selection
- [ ] Minimap
- [ ] Customizable toolbar
- [ ] Built-in performance diagnostics
- [ ] Multi-document workspace manager
- [ ] Extensible sidebar panels / plugin-like components

**Not planned:** Electron, cloud sync as a core feature, or built-in AI assistants.

---

## Performance targets

Re-check after each major subsystem.

| Target | Goal |
|--------|------|
| Startup (HDD) | under 10 s |
| Open ~45k-word document | under 4 s |
| Typing in that document | no noticeable lag |
| Search in that document | under 1 s |
| Memory | prefer under ~200 MB; investigate above that |
| Save large document | feels immediate |
| Menus, resize, heading UI | stay responsive |

---

## Long-term identity

RubykNotte should remain a **local Markdown workspace for writers and planners**:

- Fast enough for large plain Markdown files
- Tolerant of mistakes (undo, recovery, confirmations)
- Strong heading navigation (and later folding)
- Comfortable typography and a calm UI
- Optional preview and simple splits without becoming an IDE
- Companion notes as normal files beside the main document
- A modular, configurable UI that can grow without overwhelming the editor
- No Electron, no required cloud, no proprietary lock-in
