# frozen_string_literal: true

class FindReplaceDialog
  def initialize(root, editor)
    @editor = editor
    @text = editor.text
    @root = root
    @callback_refs = []

    @dialog = TkToplevel.new(@root) { title "Find & Replace" }
    @dialog.transient(@root)
    # Let content size the window; no fixed 450x200

    @match_case = TkVariable.new(0)
    @use_regex = TkVariable.new(0)

    build_ui
    apply_theme_to_dialog

    dialog_close_proc = proc { @dialog.destroy }
    @callback_refs << dialog_close_proc
    @dialog.protocol('WM_DELETE_WINDOW', dialog_close_proc)
    @dialog.grab_set
    @dialog.focus
    @find_entry.focus
  end

  def exist?
    @dialog && @dialog.exist?
  end

  def focus
    @dialog.focus
  end

  def build_ui
    me = self

    @find_label = Tk::Tile::Label.new(@dialog) { text "Find:" }
    @find_label.grid(row: 0, column: 0, padx: 10, pady: 10, sticky: 'w')
    @find_entry = Tk::Tile::Entry.new(@dialog) { width 35 }
    @find_entry.grid(row: 0, column: 1, padx: 10, pady: 10, sticky: 'ew')

    # Tk force_encoding's the text. A frozen "" from this file raises and
    # leaves the dialog half-built, so the buttons and Return never appear.
    @match_count_label = Tk::Tile::Label.new(@dialog)
    @match_count_label.text = +''
    @match_count_label.grid(row: 0, column: 2, padx: 8, pady: 10, sticky: 'w')

    @replace_label = Tk::Tile::Label.new(@dialog) { text "Replace:" }
    @replace_label.grid(row: 1, column: 0, padx: 10, pady: 5, sticky: 'w')
    @replace_entry = Tk::Tile::Entry.new(@dialog) { width 35 }
    @replace_entry.grid(row: 1, column: 1, padx: 10, pady: 5, columnspan: 2, sticky: 'ew')

    # The block is instance_eval'd on the checkbox, so @match_case in there
    # would be the checkbox's variable, not this dialog's. A local is required.
    match_case = @match_case
    use_regex = @use_regex
    @match_case_cb = Tk::Tile::CheckButton.new(@dialog) {
      text "Match Case"
      variable match_case
    }
    @match_case_cb.grid(row: 2, column: 1, padx: 5, pady: 5, sticky: 'w')
    @use_regex_cb = Tk::Tile::CheckButton.new(@dialog) {
      text "Regex"
      variable use_regex
    }
    @use_regex_cb.grid(row: 2, column: 2, padx: 5, pady: 5, sticky: 'w')

    @btn_frame = Tk::Tile::Frame.new(@dialog)
    @btn_frame.grid(row: 3, column: 0, columnspan: 3, pady: 15)

    find_backward_proc = proc { me.find(:backward) }
    @callback_refs << find_backward_proc
    @find_prev_btn = Tk::Tile::Button.new(@btn_frame) { text "Find Prev"; command find_backward_proc }
    @find_prev_btn.pack(side: 'left', padx: 5)

    find_forward_proc = proc { me.find(:forward) }
    @callback_refs << find_forward_proc
    @find_next_btn = Tk::Tile::Button.new(@btn_frame) { text "Find Next"; command find_forward_proc }
    @find_next_btn.pack(side: 'left', padx: 5)

    replace_current_proc = proc { me.replace_current }
    @callback_refs << replace_current_proc
    @replace_btn = Tk::Tile::Button.new(@btn_frame) { text "Replace"; command replace_current_proc }
    @replace_btn.pack(side: 'left', padx: 5)

    replace_all_proc = proc { me.replace_all }
    @callback_refs << replace_all_proc
    @replace_all_btn = Tk::Tile::Button.new(@btn_frame) { text "Replace All"; command replace_all_proc }
    @replace_all_btn.pack(side: 'left', padx: 5)

    @dialog.grid_columnconfigure(1, weight: 1)

    find_entry_return_proc = proc { me.find(:forward) }
    @callback_refs << find_entry_return_proc
    @find_entry.bind('Return', find_entry_return_proc)

    dialog_escape_proc = proc { @dialog.destroy }
    @callback_refs << dialog_escape_proc
    @dialog.bind('Escape', dialog_escape_proc)

    # The dialog is modal, so the selection cannot change underneath a search.
    # Remember it once. Later matches must not shrink the range.
    capture_search_scope
  end

  def apply_theme_to_dialog
    return unless @editor && @editor.app
    c = Theme::THEMES[@editor.app.current_theme] || Theme::THEMES[:sepia]
    @dialog.background(c[:window_bg])
    # ttk widgets pick up styles from the app's apply_theme; just set toplevel bg
  end

  def document_text
    @text.get('1.0', 'end - 1 char')
  end

  # A selection at open limits every find and replace. No selection means
  # the whole file. Offsets are character offsets into document_text.
  def capture_search_scope
    @scope_start = nil
    @scope_end = nil
    return unless @text.tag_ranges('sel').any?

    start_off = index_char_offset('sel.first')
    end_off = index_char_offset('sel.last')
    return if end_off <= start_off

    @scope_start = start_off
    @scope_end = end_off
  end

  def scoped?
    @scope_start && @scope_end && @scope_end > @scope_start
  end

  def selection_covers_scope?
    return false unless scoped? && @text.tag_ranges('sel').any?

    index_char_offset('sel.first') <= @scope_start && index_char_offset('sel.last') >= @scope_end
  end

  def search_region
    text = document_text
    return [text, 0] unless scoped?

    start = [[@scope_start, 0].max, text.length].min
    finish = [[@scope_end, start].max, text.length].min
    [text[start...finish].to_s, start]
  end

  def show_match_count(current, total)
    @match_count_text = "#{current} of #{total}"
    @match_count_label.text = +@match_count_text if @match_count_label
  end

  def match_spans(regex, region)
    spans = []
    pos = 0
    while pos <= region.length && (match = regex.match(region, pos))
      spans << [match.begin(0), match.end(0)]
      nxt = match.end(0)
      nxt += 1 if nxt <= match.begin(0)
      break if nxt <= pos

      pos = nxt
    end
    spans
  end

  def cursor_char_offset
    index_char_offset('insert')
  end

  def index_char_offset(index)
    n = @text.count('1.0', index, 'chars')
    n = n.first if n.is_a?(Array)
    (n || 0).to_i
  end

  def forward_start_offset
    if selection_covers_scope?
      @scope_start
    elsif @text.tag_ranges('sel').any?
      index_char_offset('sel.last')
    else
      cursor_char_offset
    end
  end

  def backward_limit_offset
    if selection_covers_scope?
      @scope_end
    elsif @text.tag_ranges('sel').any?
      index_char_offset('sel.first')
    else
      cursor_char_offset
    end
  end

  def char_offset_to_index(char_offset)
    @text.index("1.0 + #{char_offset} chars")
  end

  def editing_allowed?
    return true unless @editor.respond_to?(:text_editable?)

    @editor.text_editable?
  end

  def option_on?(variable)
    %w[1 true].include?(variable.value.to_s)
  end

  def build_pattern(pattern_text)
    flags = option_on?(@match_case) ? 0 : Regexp::IGNORECASE
    if option_on?(@use_regex)
      Regexp.new(pattern_text, flags)
    else
      Regexp.new(Regexp.escape(pattern_text), flags)
    end
  end

  def find(direction)
    pattern_text = @find_entry.value
    return if pattern_text.empty?

    begin
      regex = build_pattern(pattern_text)
    rescue RegexpError => e
      Tk.messageBox(type: 'ok', icon: 'error', title: "Invalid Pattern", message: e.message)
      return
    end

    region, base = search_region
    match = nil

    if direction == :forward
      start = forward_start_offset - base
      start = 0 if start.negative?
      start = region.length if start > region.length
      match = regex.match(region, start)
      match ||= regex.match(region, 0) if start.positive?
    else
      limit = backward_limit_offset - base
      last_before = nil
      last_overall = nil
      match_spans(regex, region).each do |begin_at, _end_at|
        found = regex.match(region, begin_at)
        next unless found

        last_overall = found
        last_before = found if found.begin(0) < limit
      end
      match = last_before || last_overall
    end

    if match
      abs_begin = base + match.begin(0)
      abs_end = base + match.end(0)
      match_start = char_offset_to_index(abs_begin)
      match_end = char_offset_to_index(abs_end)
      @text.tag_remove('sel', '1.0', 'end')
      @text.tag_add('sel', match_start, match_end)
      @text.mark_set('insert', match_start)
      @text.see(match_start)
      spans = match_spans(regex, region)
      number = spans.index { |begin_at, _end_at| begin_at == match.begin(0) }
      show_match_count((number || 0) + 1, spans.length)
    else
      show_match_count(0, 0)
      Tk.messageBox(type: 'ok', icon: 'info', title: "Not Found", message: "Cannot find: \"#{pattern_text}\"")
    end
  end

  def replace_current
    return unless editing_allowed?
    pattern_text = @find_entry.value.to_s
    if pattern_text.empty?
      find(:forward)
      return
    end

    begin
      regex = build_pattern(pattern_text)
    rescue RegexpError => e
      Tk.messageBox(type: 'ok', icon: 'error', title: 'Invalid Pattern', message: e.message)
      return
    end

    if (span = matching_selection(regex))
      apply_replace(span[0], span[1], span[2])
      return
    end

    # A non-matching selection is left alone. Replace should not rewrite it.
    if @text.tag_ranges('sel').any?
      find(:forward)
      return
    end

    offset = cursor_char_offset
    match = regex.match(document_text, offset)
    if match && match.begin(0) == offset && match.end(0) == offset
      apply_replace(char_offset_to_index(offset), char_offset_to_index(offset), match)
      return
    end

    find(:forward)
  end

  def matching_selection(regex)
    return nil unless @text.tag_ranges('sel').any?

    start_offset = index_char_offset('sel.first')
    end_offset = index_char_offset('sel.last')
    match = regex.match(document_text, start_offset)
    return nil unless match && match.begin(0) == start_offset && match.end(0) == end_offset

    [@text.index('sel.first'), @text.index('sel.last'), match]
  end

  # Regex mode uses Ruby's gsub replacement rules (\1, \k<name>, and so on).
  # Literal mode inserts the replacement text unchanged. Same split as replace_all.
  def replacement_for(match)
    raw = @replace_entry.value.to_s
    return raw unless option_on?(@use_regex)

    tail = match.string.byteslice(match.begin(0)..-1)
    updated = tail.sub(match.regexp, raw)
    consumed = match.end(0) - match.begin(0)
    updated.byteslice(0, updated.bytesize - (tail.bytesize - consumed))
  end

  def apply_replace(start_index, end_index, match)
    replacement = replacement_for(match)
    if scoped?
      delta = replacement.length - (match.end(0) - match.begin(0))
      @scope_end += delta
      @scope_end = @scope_start if @scope_end < @scope_start
    end
    zero_width = match.begin(0) == match.end(0)
    @text.edit_separator
    if zero_width
      @text.insert(start_index, replacement)
      if replacement.empty?
        nxt = cursor_char_offset + 1
        if nxt > document_text.length
          @text.edit_separator
          return
        end
        @text.mark_set('insert', char_offset_to_index(nxt))
      else
        @text.mark_set('insert', "#{start_index} + #{replacement.length} chars")
      end
    else
      @text.replace(start_index, end_index, replacement)
      @text.mark_set('insert', start_index)
    end
    @text.edit_separator
    @editor.app.mark_modified if replacement != match[0]
    @editor.highlighter.parse_entire_document
    @editor.app.update_header_list
    find(:forward)
  end

  def replace_all
    return unless editing_allowed?
    pattern_text = @find_entry.value
    replace_text = @replace_entry.value
    return if pattern_text.empty?

    begin
      regex = build_pattern(pattern_text)
    rescue RegexpError => e
      Tk.messageBox(type: 'ok', icon: 'error', title: "Invalid Pattern", message: e.message)
      return
    end

    region, base = search_region
    full = document_text
    replace_count = match_spans(regex, region).length

    cursor_line = @text.index('insert').split('.')[0].to_i
    first, _last = @text.yview

    new_region = if option_on?(@use_regex)
                   region.gsub(regex, replace_text)
                 else
                   region.gsub(regex) { replace_text }
                 end
    new_text = full[0...base] + new_region + full[(base + region.length)..]

    @text.edit_separator
    @text.replace('1.0', 'end - 1 char', new_text)
    @text.edit_separator
    @editor.app.mark_modified if new_text != full

    if scoped?
      @scope_start = base
      @scope_end = base + new_region.length
    end

    total_lines = @text.index('end').split('.')[0].to_i - 1
    cursor_line = [cursor_line, total_lines].min
    @text.mark_set('insert', "#{cursor_line}.0")

    @text.yview_moveto(first)

    @editor.highlighter.parse_entire_document
    @editor.app.update_header_list

    left = match_spans(regex, new_region).length
    show_match_count(0, left)
    Tk.messageBox(type: 'ok', icon: 'info', title: "Replace All", message: "Replaced #{replace_count} occurrences.")
  end
end
