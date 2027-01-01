# frozen_string_literal: true

require 'minitest/autorun'
require 'tempfile'
require 'tmpdir'
require 'rbconfig'

# Stub Tk before loading the application modules so the classes can be
# defined without a real GUI.
module Tk
  def self.messageBox(**_kwargs)
    'ok'
  end

  def self.after(_ms, *_args, **_kwargs)
    nil
  end

  def self.after_cancel(_id)
    nil
  end
end

# Locate the modules. Prefer lib/ next to the project root, otherwise the root.
test_dir = File.expand_path(__dir__)
root_dir = File.expand_path('..', test_dir)
lib_dir = File.join(root_dir, 'lib')
load_dir = Dir.exist?(lib_dir) ? lib_dir : root_dir

$LOAD_PATH.unshift(load_dir) unless $LOAD_PATH.include?(load_dir)

require 'theme'
require 'user_settings'
require 'markdown_highlighter'
require 'find_replace_dialog'
require 'settings_dialog'
require 'editor_pane'
require 'markdown_editor'

class FakeText
  attr_accessor :state
  attr_reader :value, :cursor, :applied_tags, :edit_separators

  def initialize(value = '')
    @value = value
    @cursor = 0
    @selection = nil
    @state = 'normal'
    @applied_tags = []
    @marks = {}
    @edit_separators = 0
  end

  def value=(new_value)
    @value = new_value.to_s
    @cursor = 0
    @selection = nil
    @applied_tags = []
    @marks = {}
  end

  def get(start_index, end_index)
    @value[content_offset(start_index)...content_offset(end_index)] || ''
  end

  def index(index)
    offset = offset_for(index)
    return "#{line_count + 1}.0" if offset > @value.length

    before = @value[0...offset]
    line = before.count("\n") + 1
    column = offset - (before.rindex("\n") || -1) - 1
    "#{line}.#{column}"
  end

  def count(_start_index, end_index, _unit)
    [offset_for(end_index)]
  end

  def insert(index, string)
    offset = content_offset(index)
    text = string.to_s
    @value = @value[0...offset] + text + @value[offset..]
    shift = text.length
    @marks.each_key { |name| @marks[name] += shift if @marks[name] >= offset }
    @cursor = offset + shift
  end

  def replace(start_index, end_index, string)
    start_offset = content_offset(start_index)
    end_offset = content_offset(end_index)
    @value = @value[0...start_offset] + string.to_s + @value[end_offset..]
    @cursor = start_offset + string.to_s.length
  end

  def delete(start_index, end_index)
    replace(start_index, end_index, '')
  end

  def mark_set(mark, index)
    offset = offset_for(index)
    if mark == 'insert'
      @cursor = offset
    else
      @marks[mark] = offset
    end
  end

  def mark_unset(mark)
    @marks.delete(mark)
  end

  def mark_gravity(_mark, _direction = nil); end

  def mark_names
    @marks.keys
  end

  def see(_index); end

  def edit_separator
    @edit_separators += 1
  end

  def tag_add(tag, start_index, end_index)
    @applied_tags << [tag, start_index.to_s, end_index.to_s]
    return unless tag == 'sel'

    @selection = [offset_for(start_index), offset_for(end_index)]
  end

  def tag_remove(tag, start_index, end_index)
    @selection = nil if tag == 'sel'
    line = start_index.to_s.split('.').first
    @applied_tags.reject! { |name, start, _finish| name == tag && start.split('.').first == line }
  end

  def tag_ranges(tag)
    return [] unless tag == 'sel' && @selection

    [index(@selection[0]), index(@selection[1])]
  end

  def tag_names
    @applied_tags.map(&:first).uniq
  end

  def edit_reset; end

  def tag_configure(*_args, **_kwargs); end

  def tag_raise(*_args); end

  def configure(*_args, **_kwargs); end

  def background(*_args); end

  def foreground(*_args); end

  def yview
    [0.0, 1.0]
  end

  def yview_moveto(_position); end

  def tagged?(name)
    @applied_tags.any? { |tag, _start, _finish| tag == name }
  end

  private

  # Tk 'end' is one past the last character (virtual trailing newline).
  # Slice/insert/delete must clamp to the real string so delete('1.0', 'end')
  # matches the widget instead of concatenating a nil tail.
  def content_offset(index)
    offset_for(index).clamp(0, @value.length)
  end

  def line_count
    @value.count("\n") + 1
  end

  def offset_for(index)
    case index
    when Integer
      index
    when '1.0'
      0
    when 'end'
      @value.length + 1
    when 'end - 1 char'
      @value.length
    when 'insert'
      @cursor
    when 'sel.first'
      raise ArgumentError, 'No selection' unless @selection

      @selection[0]
    when 'sel.last'
      raise ArgumentError, 'No selection' unless @selection

      @selection[1]
    else
      return @marks[index] if @marks.key?(index)

      if (match = /\A(\d+)\.(\d+)\z/.match(index))
        line = match[1].to_i
        column = match[2].to_i
        lines = @value.split("\n", -1)
        lines.first(line - 1).sum { |text| text.length + 1 } + column
      elsif (match = /\A(\d+)\.end\z/.match(index))
        line = match[1].to_i
        lines = @value.split("\n", -1)
        lines.first(line).sum { |text| text.length + 1 } - 1
      elsif (match = /\A1\.0 \+ (\d+) chars\z/.match(index))
        match[1].to_i
      elsif (match = /\A(.+) \+ (\d+) chars\z/.match(index))
        offset_for(match[1]) + match[2].to_i
      elsif (match = /\A(.+) \+ (\d+) char\z/.match(index))
        offset_for(match[1]) + match[2].to_i
      elsif (match = /\A(.+) - (\d+) chars\z/.match(index))
        offset_for(match[1]) - match[2].to_i
      elsif (match = /\A(.+) - (\d+) char\z/.match(index))
        offset_for(match[1]) - match[2].to_i
      else
        raise ArgumentError, "Unsupported text index #{index.inspect}"
      end
    end
  end
end

class FakeEditor
  attr_reader :text, :highlighter, :app

  def initialize(text = '')
    @text = FakeText.new(text)
    @highlighter = MarkdownHighlighter.new(@text)
    @app = Object.new
    @app.define_singleton_method(:update_header_list) {}
  end

  def reset_auto_close_tracking
  end
end

class FakeNotebook
  attr_reader :configured_text

  def itemconfigure(_tab_frame, text:)
    @configured_text = text
  end
end

class FakeLabel
  attr_accessor :text
end

class MarkdownHighlighterRegressionTest < Minitest::Test
  def setup
    @text = FakeText.new
    @highlighter = MarkdownHighlighter.new(@text)
  end

  def test_headers_support_levels_one_through_six
    @text.value = "# One\n## Two\n### Three\n#### Four\n##### Five\n###### Six"

    @highlighter.parse_entire_document

    assert_equal [1, 2, 3, 4, 5, 6], @highlighter.get_headers.map { |header| header[:line] }
  end

  def test_inline_and_block_markdown_tags
    @text.value = "**bold** *italic* ***both*** `code` ~~strike~~\n> quote\n---"
    @text.mark_set('insert', '1.0')

    @highlighter.parse_entire_document

    assert @text.tagged?('bold')
    assert @text.tagged?('italic')
    assert @text.tagged?('bold_italic')
    assert @text.tagged?('code')
    assert @text.tagged?('strikethrough')
    assert @text.tagged?('blockquote')
    assert @text.tagged?('hr')
  end

  def test_hr_stays_editable_while_cursor_is_on_the_line
    @text.value = '---'
    @text.mark_set('insert', '1.0')

    @highlighter.parse_line(1, false)

    refute @text.tagged?('hr')
    assert @text.tagged?('md_symbol')
  end
end

class FindReplaceRegressionTest < Minitest::Test
  def test_backward_find_wraps_to_last_match
    editor = FakeEditor.new('alpha beta alpha')
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('alpha'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))

    editor.text.mark_set('insert', '1.0')
    dialog.find(:backward)

    assert_equal '1.11', editor.text.index('sel.first')
    assert_equal '1.16', editor.text.index('sel.last')
  end

  def test_forward_find_keeps_a_match_that_starts_at_the_cursor
    editor = FakeEditor.new('apple apple')
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('apple'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))

    editor.text.mark_set('insert', '1.0')
    dialog.find(:forward)

    assert_equal '1.0', editor.text.index('sel.first')
    assert_equal '1.5', editor.text.index('sel.last')

    dialog.find(:forward)

    assert_equal '1.6', editor.text.index('sel.first')
    assert_equal '1.11', editor.text.index('sel.last')
  end

  def test_replace_current_marks_the_document_dirty
    editor = FakeEditor.new('alpha')
    editor.text.tag_add('sel', '1.0', '1.5')
    marked = false
    editor.app.define_singleton_method(:mark_modified) { marked = true }
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('alpha'))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new('beta'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))
    dialog.define_singleton_method(:find) { |_direction| }

    dialog.replace_current

    assert marked
    assert_equal 'beta', editor.text.value
  end

  def test_replace_current_does_not_replace_a_different_selection
    editor = FakeEditor.new('banana')
    editor.text.tag_add('sel', '1.0', '1.6')
    marked = false
    searched = false
    editor.app.define_singleton_method(:mark_modified) { marked = true }
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('apple'))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new('pear'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))
    dialog.define_singleton_method(:find) { |_direction| searched = true }

    dialog.replace_current

    refute marked
    assert searched
    assert_equal 'banana', editor.text.value
  end

  def test_regex_replace_current_expands_a_capture
    editor = FakeEditor.new('ab')
    editor.text.tag_add('sel', '1.0', '1.2')
    editor.app.define_singleton_method(:mark_modified) {}
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('a(b)'))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new('\1'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('1'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('1'))
    dialog.define_singleton_method(:find) { |_direction| }

    dialog.replace_current

    assert_equal 'b', editor.text.value
  end

  def test_zero_width_replace_inserts_at_the_cursor
    editor = FakeEditor.new('a')
    editor.text.mark_set('insert', '1.0')
    editor.app.define_singleton_method(:mark_modified) {}
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('(?=a)'))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new('X'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('1'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('1'))
    dialog.define_singleton_method(:find) { |_direction| }

    dialog.replace_current

    assert_equal 'Xa', editor.text.value
  end

  def test_replace_all_marks_dirty_only_when_text_changes
    editor = FakeEditor.new('alpha alpha')
    marked = false
    editor.app.define_singleton_method(:mark_modified) { marked = true }
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new('alpha'))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new('beta'))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))

    dialog.replace_all

    assert marked
    assert_equal 'beta beta', editor.text.value
  end

  def test_find_reports_which_match_this_is
    editor = FakeEditor.new('alpha beta alpha')
    dialog = find_dialog(editor, 'alpha')
    editor.text.mark_set('insert', '1.0')

    dialog.find(:forward)
    assert_equal '1 of 2', dialog.instance_variable_get(:@match_count_text)
    assert_equal '1.0', editor.text.index('sel.first')

    dialog.find(:forward)
    assert_equal '2 of 2', dialog.instance_variable_get(:@match_count_text)
    assert_equal '1.11', editor.text.index('sel.first')

    dialog.find(:forward)
    assert_equal '1 of 2', dialog.instance_variable_get(:@match_count_text)
    assert_equal '1.0', editor.text.index('sel.first')
  end

  def test_find_stays_inside_the_selection_captured_when_the_dialog_opens
    editor = FakeEditor.new('alpha beta alpha')
    editor.text.tag_add('sel', '1.6', '1.16')
    dialog = find_dialog(editor, 'alpha')
    dialog.capture_search_scope

    dialog.find(:forward)

    assert_equal '1.11', editor.text.index('sel.first')
    assert_equal '1.16', editor.text.index('sel.last')
    assert_equal '1 of 1', dialog.instance_variable_get(:@match_count_text)

    dialog.find(:forward)

    assert_equal '1.11', editor.text.index('sel.first')
    assert_equal 'alpha beta alpha', editor.text.value
  end

  def test_replace_all_leaves_text_outside_the_selection
    editor = FakeEditor.new('alpha beta alpha')
    editor.app.define_singleton_method(:mark_modified) {}
    editor.text.tag_add('sel', '1.6', '1.16')
    dialog = find_dialog(editor, 'alpha', 'BETA')
    dialog.capture_search_scope

    dialog.replace_all

    assert_equal 'alpha beta BETA', editor.text.value
    assert_equal '0 of 0', dialog.instance_variable_get(:@match_count_text)
  end

  def test_replace_current_uses_a_match_inside_the_selection
    editor = FakeEditor.new('alpha KEEP alpha')
    editor.app.define_singleton_method(:mark_modified) {}
    editor.text.tag_add('sel', '1.6', '1.16')
    dialog = find_dialog(editor, 'alpha', 'Z')
    dialog.capture_search_scope

    dialog.replace_current
    assert_equal 'alpha KEEP alpha', editor.text.value
    assert_equal '1.11', editor.text.index('sel.first')

    dialog.replace_current
    assert_equal 'alpha KEEP Z', editor.text.value
  end

  def test_match_case_skips_a_different_case
    editor = FakeEditor.new('Alpha alpha')
    dialog = find_dialog(editor, 'alpha')
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('1'))
    editor.text.mark_set('insert', '1.0')

    dialog.find(:forward)

    assert_equal '1.6', editor.text.index('sel.first')
    assert_equal '1.11', editor.text.index('sel.last')
    assert_equal '1 of 1', dialog.instance_variable_get(:@match_count_text)
  end

  def test_match_case_off_finds_either_case
    editor = FakeEditor.new('Alpha alpha')
    dialog = find_dialog(editor, 'alpha')
    editor.text.mark_set('insert', '1.0')

    dialog.find(:forward)

    assert_equal '1.0', editor.text.index('sel.first')
    assert_equal '1 of 2', dialog.instance_variable_get(:@match_count_text)
  end

  def test_replace_does_nothing_while_read_only
    editor = FakeEditor.new('alpha alpha')
    editor.define_singleton_method(:text_editable?) { false }
    dialog = find_dialog(editor, 'alpha', 'beta')

    dialog.replace_current
    dialog.replace_all

    assert_equal 'alpha alpha', editor.text.value
  end

  def find_dialog(editor, pattern, replacement = '')
    dialog = FindReplaceDialog.allocate
    dialog.instance_variable_set(:@editor, editor)
    dialog.instance_variable_set(:@text, editor.text)
    dialog.instance_variable_set(:@find_entry, Struct.new(:value).new(pattern))
    dialog.instance_variable_set(:@replace_entry, Struct.new(:value).new(replacement))
    dialog.instance_variable_set(:@match_case, Struct.new(:value).new('0'))
    dialog.instance_variable_set(:@use_regex, Struct.new(:value).new('0'))
    dialog
  end
end

class HeaderPrefixRegressionTest < Minitest::Test
  def headers
    [
      { line: 1, text: 'Notes' },
      { line: 4, text: '    Other' },
      { line: 9, text: 'Apple' }
    ]
  end

  def editor_with_list
    editor = MarkdownEditor.allocate
    selected = nil
    list = Object.new
    list.define_singleton_method(:selection_clear) { |*| }
    list.define_singleton_method(:selection_set) { |idx| selected = idx }
    list.define_singleton_method(:see) { |*| }
    list.define_singleton_method(:selected) { selected }
    editor.instance_variable_set(:@popup_list, list)
    [editor, list]
  end

  def test_prefix_matches_the_first_heading_and_ignores_the_indent
    editor = MarkdownEditor.allocate

    assert_equal 0, editor.header_match_index(headers, 'n')
    assert_equal 2, editor.header_match_index(headers, 'ap')
    assert_equal 1, editor.header_match_index(headers, 'ot')
    assert_nil editor.header_match_index(headers, 'zzz')
    assert_nil editor.header_match_index(headers, '')
  end

  def test_typing_builds_a_prefix_and_a_pause_starts_a_new_one
    editor, list = editor_with_list

    assert_equal 2, editor.note_header_prefix(headers, 'a')
    assert_equal 2, editor.note_header_prefix(headers, 'p')
    assert_equal 2, list.selected

    assert_equal 2, editor.note_header_prefix(headers, :backspace)
    assert_equal 2, list.selected

    editor.instance_variable_set(:@header_prefix_at, Time.now - 2)
    assert_equal 1, editor.note_header_prefix(headers, 'o')
    assert_equal 1, list.selected
  end

  def key_event(keysym, char = nil)
    event = Object.new
    event.define_singleton_method(:keysym) { keysym }
    event.define_singleton_method(:char) { char }
    event
  end

  def accented_headers
    [
      { line: 1, text: 'Été' },
      { line: 4, text: '    Ăn' },
      { line: 9, text: 'Ơi' },
      { line: 12, text: 'Việt' }
    ]
  end

  def test_named_keysym_uses_the_typed_character
    editor, list = editor_with_list

    assert_equal 'break', editor.note_header_key(accented_headers, key_event('eacute', 'é'))
    assert_equal 0, list.selected
    assert_equal 'é', editor.instance_variable_get(:@header_prefix)
  end

  def test_named_keysym_without_a_character_still_extends_the_prefix
    editor, list = editor_with_list

    assert_equal 'break', editor.note_header_key(accented_headers, key_event('abreve', ''))
    assert_equal 1, list.selected

    editor.instance_variable_set(:@header_prefix_at, Time.now - 2)
    assert_equal 'break', editor.note_header_key(accented_headers, key_event('Ohorn', nil))
    assert_equal 2, list.selected
    assert_equal 'ơ', editor.instance_variable_get(:@header_prefix)
  end

  def test_a_typed_word_can_select_a_heading
    editor, list = editor_with_list

    assert_equal 'break', editor.note_header_key(accented_headers, key_event('multi_key', 'việt'))
    assert_equal 3, list.selected
  end

  def test_navigation_keys_do_not_join_the_prefix
    editor, list = editor_with_list
    editor.note_header_key(accented_headers, key_event('eacute', 'é'))

    assert_nil editor.note_header_key(accented_headers, key_event('Return', "\r"))
    assert_nil editor.note_header_key(accented_headers, key_event('Escape', "\u001b"))
    assert_nil editor.note_header_key(accented_headers, key_event('Up', ''))
    assert_equal 'é', editor.instance_variable_get(:@header_prefix)
    assert_equal 0, list.selected

    assert_equal 'break', editor.note_header_key(accented_headers, key_event('BackSpace', ''))
    assert_equal '', editor.instance_variable_get(:@header_prefix)
  end

  def test_compound_vietnamese_keysym_with_no_character
    headers = [
      { line: 1, text: 'Ếch' },
      { line: 4, text: '    Ắt' },
      { line: 8, text: 'Ợ' }
    ]
    editor, list = editor_with_list

    assert_equal 'break', editor.note_header_key(headers, key_event('ecircumflexacute', ''))
    assert_equal 0, list.selected
    assert_equal 'ế', editor.instance_variable_get(:@header_prefix)

    editor.instance_variable_set(:@header_prefix_at, Time.now - 2)
    assert_equal 'break', editor.note_header_key(headers, key_event('Abreveacute', nil))
    assert_equal 1, list.selected
    assert_equal 'ắ', editor.instance_variable_get(:@header_prefix)

    editor.instance_variable_set(:@header_prefix_at, Time.now - 2)
    assert_equal 'break', editor.note_header_key(headers, key_event('ohornbelowdot', ''))
    assert_equal 2, list.selected
    assert_equal 'ợ', editor.instance_variable_get(:@header_prefix)
  end

  def test_keysym_names_cover_vietnamese_letters
    editor = MarkdownEditor.allocate
    expected = {
      'abreve' => 'ă', 'acircumflex' => 'â', 'ecircumflex' => 'ê',
      'ocircumflex' => 'ô', 'ohorn' => 'ơ', 'uhorn' => 'ư', 'dstroke' => 'đ',
      'agrave' => 'à', 'aacute' => 'á', 'atilde' => 'ã', 'adiaeresis' => 'ä',
      'aring' => 'å', 'ae' => 'æ', 'ccedilla' => 'ç',
      'egrave' => 'è', 'eacute' => 'é', 'ediaeresis' => 'ë',
      'igrave' => 'ì', 'iacute' => 'í', 'icircumflex' => 'î', 'idiaeresis' => 'ï',
      'ntilde' => 'ñ', 'oslash' => 'ø', 'eth' => 'ð', 'thorn' => 'þ',
      'ograve' => 'ò', 'oacute' => 'ó', 'otilde' => 'õ', 'odiaeresis' => 'ö',
      'ugrave' => 'ù', 'uacute' => 'ú', 'ucircumflex' => 'û', 'udiaeresis' => 'ü',
      'yacute' => 'ý', 'ssharp' => 'ß', 'ydiaeresis' => 'ÿ',
      'abelowdot' => 'ạ', 'ahook' => 'ả',
      'acircumflexacute' => 'ấ', 'acircumflexgrave' => 'ầ',
      'acircumflexhook' => 'ẩ', 'acircumflextilde' => 'ẫ',
      'acircumflexbelowdot' => 'ậ',
      'abreveacute' => 'ắ', 'abrevegrave' => 'ằ', 'abrevehook' => 'ẳ',
      'abrevetilde' => 'ẵ', 'abrevebelowdot' => 'ặ',
      'ebelowdot' => 'ẹ', 'ehook' => 'ẻ', 'etilde' => 'ẽ',
      'ecircumflexacute' => 'ế', 'ecircumflexgrave' => 'ề',
      'ecircumflexhook' => 'ể', 'ecircumflextilde' => 'ễ',
      'ecircumflexbelowdot' => 'ệ',
      'ihook' => 'ỉ', 'ibelowdot' => 'ị',
      'obelowdot' => 'ọ', 'ohook' => 'ỏ',
      'ocircumflexacute' => 'ố', 'ocircumflexgrave' => 'ồ',
      'ocircumflexhook' => 'ổ', 'ocircumflextilde' => 'ỗ',
      'ocircumflexbelowdot' => 'ộ',
      'ohornacute' => 'ớ', 'ohorngrave' => 'ờ', 'ohornhook' => 'ở',
      'ohorntilde' => 'ỡ', 'ohornbelowdot' => 'ợ',
      'ubelowdot' => 'ụ', 'uhook' => 'ủ',
      'uhornacute' => 'ứ', 'uhorngrave' => 'ừ', 'uhornhook' => 'ử',
      'uhorntilde' => 'ữ', 'uhornbelowdot' => 'ự',
      'ybelowdot' => 'ỵ', 'yhook' => 'ỷ', 'ytilde' => 'ỹ', 'ygrave' => 'ỳ'
    }

    expected.each do |name, char|
      assert_equal char, editor.header_keysym_char(name), name
    end
    assert_nil editor.header_keysym_char('dead_acute')
    assert_nil editor.header_keysym_char('Shift_L')
  end
end

class EditorPaneRegressionTest < Minitest::Test
  def test_italic_without_selection_creates_a_pair_and_places_cursor_inside
    pane = EditorPane.allocate
    text = FakeText.new
    app = Object.new
    app.define_singleton_method(:mark_modified) {}

    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)

    pane.insert_italic

    assert_equal '**', text.value
    assert_equal 1, text.cursor
  end

  def test_duplicate_line_handles_an_empty_line
    pane = EditorPane.allocate
    text = FakeText.new("first\n\nthird")
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, Object.new)
    pane.instance_variable_get(:@highlighter).define_singleton_method(:parse_line) { |_line_num| }
    pane.instance_variable_get(:@highlighter).define_singleton_method(:rebuild_headers_cache) {}
    app.define_singleton_method(:update_current_header) {}

    text.mark_set('insert', '2.0')
    pane.duplicate_line

    assert_equal "first\n\n\nthird", text.value
  end

  def test_duplicate_line_marks_the_document_dirty
    pane = EditorPane.allocate
    text = FakeText.new("alpha\nbeta")
    marked = false
    app = Object.new
    app.define_singleton_method(:mark_modified) { marked = true }
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, Object.new)
    pane.instance_variable_get(:@highlighter).define_singleton_method(:parse_line) { |_line_num| }
    pane.instance_variable_get(:@highlighter).define_singleton_method(:rebuild_headers_cache) {}
    app.define_singleton_method(:update_current_header) {}

    text.mark_set('insert', '1.0')
    pane.duplicate_line

    assert marked
    assert_equal "alpha\nalpha\nbeta", text.value
  end

  def test_move_line_up_swaps_with_the_line_above_and_marks_dirty
    pane = EditorPane.allocate
    text = FakeText.new("alpha\nbeta")
    marked = false
    app = Object.new
    app.define_singleton_method(:mark_modified) { marked = true }
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, Object.new)
    pane.instance_variable_get(:@highlighter).define_singleton_method(:parse_line) { |_line_num| }
    pane.instance_variable_get(:@highlighter).define_singleton_method(:rebuild_headers_cache) {}
    app.define_singleton_method(:update_current_header) {}

    text.mark_set('insert', '2.0')
    pane.move_line_up

    assert marked
    assert_equal "beta\nalpha", text.value
    assert_equal '1.0', text.index('insert')
  end

  def test_bold_selection_leaves_the_cursor_after_the_closing_marks
    pane = EditorPane.allocate
    text = FakeText.new('say hello there')
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    text.tag_add('sel', '1.4', '1.9')

    pane.insert_bold

    assert_equal 'say **hello** there', text.value
    assert_equal '1.13', text.index('insert')
  end

  def test_move_line_up_stops_when_the_selection_includes_the_first_line
    pane = EditorPane.allocate
    text = FakeText.new("alpha\nbeta")
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, Object.new)
    text.tag_add('sel', '1.0', '2.4')
    text.mark_set('insert', '2.0')

    pane.move_line_up

    assert_equal "alpha\nbeta", text.value
  end

  def test_move_line_up_rebuilds_the_heading_cache
    pane = EditorPane.allocate
    text = FakeText.new("# One\n# Two")
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    app.define_singleton_method(:update_current_header) {}
    highlighter = MarkdownHighlighter.new(text)
    highlighter.rebuild_headers_cache
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)
    text.mark_set('insert', '2.0')

    pane.move_line_up

    assert_equal '# Two', text.get('1.0', '1.end')
    assert_equal 'Two', highlighter.get_headers[0][:text]
    assert_equal 'One', highlighter.get_headers[1][:text]
  end

  def test_hr_shortcut_drops_mirrored_asterisks
    pane = EditorPane.allocate
    text = FakeText.new('******')
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    app.define_singleton_method(:last_keypress_time=) { |_value| }
    highlighter = Object.new
    highlighter.define_singleton_method(:parse_line) { |_line_num, _force = false| }

    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)

    text.mark_set('insert', '1.3')
    pane.handle_return

    assert_equal '***', text.value
  end

  def test_undo_marks_the_document_dirty_and_refreshes
    pane = EditorPane.allocate
    text = FakeText.new('saved')
    marked = false
    refreshed = false
    app = Object.new
    app.define_singleton_method(:sync_modified_from_saved_text) { marked = true }
    app.define_singleton_method(:last_keypress_time=) { |_value| }
    app.define_singleton_method(:update_current_header) { refreshed = true }
    app.define_singleton_method(:update_status_left) {}
    highlighter = Object.new
    highlighter.define_singleton_method(:parse_current_line) {}
    highlighter.define_singleton_method(:rebuild_headers_cache) {}
    text.define_singleton_method(:edit_undo) { text.value = 'undone' }

    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)

    pane.undo_edit

    assert marked
    assert refreshed
    assert_equal 'undone', text.value
  end

  def test_undo_does_nothing_when_there_is_no_history
    pane = EditorPane.allocate
    text = FakeText.new('saved')
    marked = false
    app = Object.new
    app.define_singleton_method(:mark_modified) { marked = true }
    app.define_singleton_method(:last_keypress_time=) { |_value| }
    text.define_singleton_method(:edit_undo) { raise 'nothing to undo' }

    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)

    pane.undo_edit

    refute marked
    assert_equal 'saved', text.value
  end

  def test_note_paste_marks_dirty_and_reparses
    pane = EditorPane.allocate
    text = FakeText.new('pasted')
    marked = false
    parsed = false
    app = Object.new
    app.define_singleton_method(:mark_modified) { marked = true }
    app.define_singleton_method(:last_keypress_time=) { |_value| }
    app.define_singleton_method(:update_header_list) {}
    app.define_singleton_method(:update_status_left) {}
    highlighter = Object.new
    highlighter.define_singleton_method(:parse_entire_document) { parsed = true }

    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)

    pane.note_paste

    assert marked
    assert parsed
  end

  def test_paste_is_one_undo_group_and_a_second_arm_is_ignored
    pane = EditorPane.allocate
    text = FakeText.new('hello')
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    app.define_singleton_method(:last_keypress_time=) { |_value| }
    app.define_singleton_method(:update_header_list) {}
    app.define_singleton_method(:update_status_left) {}
    highlighter = Object.new
    highlighter.define_singleton_method(:parse_entire_document) {}
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)
    pane.instance_variable_set(:@paste_undo_armed, false)
    pane.instance_variable_set(:@callback_refs, [])

    pane.arm_paste_undo
    pane.arm_paste_undo

    assert_equal 1, text.edit_separators
    assert pane.instance_variable_get(:@paste_undo_armed)

    pane.note_paste

    assert_equal 2, text.edit_separators
    refute pane.instance_variable_get(:@paste_undo_armed)
  end

  def test_paste_does_not_arm_an_undo_group_when_read_only
    pane = EditorPane.allocate
    text = FakeText.new('hello')
    text.define_singleton_method(:cget) { |_key| 'disabled' }
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@paste_undo_armed, false)

    pane.arm_paste_undo

    assert_equal 0, text.edit_separators
    refute pane.instance_variable_get(:@paste_undo_armed)
  end

  def test_move_keeps_a_multi_line_selection_on_the_moved_lines
    pane = pane_for_line_move("alpha\nbeta\ngamma")
    text = pane.text
    text.tag_add('sel', '2.0', '3.end')
    text.mark_set('insert', '2.0')

    pane.move_line_up

    assert_equal "beta\ngamma\nalpha", text.value
    assert_equal "beta\ngamma", text.get('sel.first', 'sel.last')

    text.tag_remove('sel', '1.0', 'end')
    text.tag_add('sel', '1.0', '2.end')
    text.mark_set('insert', '1.0')
    pane.move_line_down

    assert_equal "alpha\nbeta\ngamma", text.value
    assert_equal "beta\ngamma", text.get('sel.first', 'sel.last')
  end

  def test_move_down_uses_the_selection_when_the_cursor_is_on_the_last_line
    pane = pane_for_line_move("a\nb\nc\nd")
    text = pane.text
    text.tag_add('sel', '1.0', '2.end')
    text.mark_set('insert', '4.0')

    pane.move_line_down

    assert_equal "c\na\nb\nd", text.value
    assert_equal "a\nb", text.get('sel.first', 'sel.last')
    assert_equal '4.0', text.index('insert')
  end

  def test_duplicate_of_the_trailing_empty_line_adds_one_blank_line
    pane = pane_for_line_move("alpha\n")
    text = pane.text
    text.mark_set('insert', '2.0')

    pane.duplicate_line

    assert_equal "alpha\n\n", text.value
  end

  def test_duplicate_of_the_last_line_does_not_insert_an_extra_blank
    pane = pane_for_line_move('alpha')
    text = pane.text
    text.mark_set('insert', '1.0')

    pane.duplicate_line

    assert_equal "alpha\nalpha", text.value
  end

  def pane_for_line_move(value)
    pane = EditorPane.allocate
    text = FakeText.new(value)
    app = Object.new
    app.define_singleton_method(:mark_modified) {}
    app.define_singleton_method(:update_current_header) {}
    highlighter = Object.new
    highlighter.define_singleton_method(:parse_line) { |_line_num| }
    highlighter.define_singleton_method(:rebuild_headers_cache) {}
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    pane.instance_variable_set(:@highlighter, highlighter)
    pane
  end
end

class FakeTextRegressionTest < Minitest::Test
  def test_delete_through_end_clears_the_buffer
    text = FakeText.new('hello')
    text.delete('1.0', 'end')
    assert_equal '', text.value
  end
end

class FileOperationRegressionTest < Minitest::Test
  def test_open_file_loads_contents_and_marks_document_clean
    Tempfile.create(['rubyknotte', '.md']) do |file|
      file.write("# Heading\n\nHello")
      file.flush

      editor = MarkdownEditor.allocate
      fake_editor = FakeEditor.new
      notebook = FakeNotebook.new
      status_center = FakeLabel.new
      status_left = FakeLabel.new
      backup_file = File.join(File.dirname(file.path), 'recovery.md')

      editor.instance_variable_set(:@editor, fake_editor)
      editor.instance_variable_set(:@notebook, notebook)
      editor.instance_variable_set(:@tab_frame, Object.new)
      editor.instance_variable_set(:@status_center, status_center)
      editor.instance_variable_set(:@status_left, status_left)
      editor.instance_variable_set(:@is_modified, true)
      editor.instance_variable_set(:@backup_file, backup_file)

      editor.define_singleton_method(:confirm_discard_changes) { |_label| true }
      editor.define_singleton_method(:update_header_list) {}
      editor.define_singleton_method(:update_current_header) {}
      editor.define_singleton_method(:rotate_backups) {}
      Tk.define_singleton_method(:getOpenFile) { |**_kwargs| file.path }

      editor.open_file

      assert_equal "# Heading\n\nHello", fake_editor.text.value
      refute editor.is_modified
      assert_equal "# Heading\n\nHello", editor.instance_variable_get(:@saved_text)
      assert_equal File.basename(file.path), status_center.text
    end
  end

  def test_open_file_aborts_when_discard_is_cancelled
    editor = MarkdownEditor.allocate
    fake_editor = FakeEditor.new('keep me')
    editor.instance_variable_set(:@editor, fake_editor)
    editor.instance_variable_set(:@is_modified, true)
    Tk.define_singleton_method(:messageBox) { |**_kwargs| 'cancel' }
    Tk.define_singleton_method(:getOpenFile) { raise 'file dialog should not open' }

    editor.open_file

    assert_equal 'keep me', fake_editor.text.value
    assert editor.is_modified
  end

  def test_new_file_clears_buffer_after_discard
    editor = MarkdownEditor.allocate
    fake_editor = FakeEditor.new('old text')
    notebook = FakeNotebook.new
    status_center = FakeLabel.new
    status_left = FakeLabel.new

    editor.instance_variable_set(:@editor, fake_editor)
    editor.instance_variable_set(:@notebook, notebook)
    editor.instance_variable_set(:@tab_frame, Object.new)
    editor.instance_variable_set(:@status_center, status_center)
    editor.instance_variable_set(:@status_left, status_left)
    editor.instance_variable_set(:@is_modified, true)

    editor.define_singleton_method(:confirm_discard_changes) { |_label| true }
    editor.define_singleton_method(:rotate_backups) {}
    editor.define_singleton_method(:update_status_left) {}
    editor.define_singleton_method(:update_current_header) {}

    editor.new_file

    assert_equal '', fake_editor.text.value
    refute editor.is_modified
    assert_equal '', editor.instance_variable_get(:@saved_text)
    assert_equal 'Untitled.md', status_center.text
  end

  def test_space_after_a_line_start_star_drops_the_paired_closer
    pane = EditorPane.allocate
    text = FakeText.new
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@pending_line_star, false)
    text.mark_set('insert', '1.0')

    assert pane.line_start_insert?
    text.insert('insert', '*')
    pane.finish_symmetric_pair('*', true)
    assert pane.prepare_line_start_star_space
    text.insert('insert', ' ')

    assert_equal '* ', text.value
  end

  def test_indented_line_start_star_also_drops_the_closer_on_space
    pane = EditorPane.allocate
    text = FakeText.new('  ')
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@pending_line_star, false)
    text.mark_set('insert', '1.2')

    assert pane.line_start_insert?
    text.insert('insert', '*')
    pane.finish_symmetric_pair('*', true)
    assert pane.prepare_line_start_star_space
    text.insert('insert', ' ')

    assert_equal '  * ', text.value
  end

  def test_space_inside_a_mid_line_star_pair_keeps_the_closer
    pane = EditorPane.allocate
    text = FakeText.new('word ')
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@pending_line_star, false)
    text.mark_set('insert', '1.5')

    refute pane.line_start_insert?
    text.insert('insert', '*')
    pane.finish_symmetric_pair('*', false)
    refute pane.prepare_line_start_star_space
    text.insert('insert', ' ')

    assert_equal 'word * *', text.value
  end

  def test_a_line_start_backtick_keeps_its_closer_when_space_is_typed
    pane = EditorPane.allocate
    text = FakeText.new
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@pending_line_star, false)
    text.mark_set('insert', '1.0')
    text.insert('insert', '`')
    pane.finish_symmetric_pair('`', false)
    refute pane.prepare_line_start_star_space
    text.insert('insert', ' ')

    assert_equal '` `', text.value
  end

  def test_auto_close_skips_only_while_the_expected_closer_is_still_there
    pane = EditorPane.allocate
    text = FakeText.new('()')
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@auto_close_marks, [])
    pane.instance_variable_set(:@auto_close_seq, 0)
    text.mark_set('insert', '1.1')
    pane.register_auto_close_mark(')')

    assert pane.consume_auto_close_mark(')')
    assert_empty pane.instance_variable_get(:@auto_close_marks)

    text = FakeText.new('(]')
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@auto_close_marks, [])
    pane.instance_variable_set(:@auto_close_seq, 0)
    text.mark_set('insert', '1.1')
    pane.register_auto_close_mark(')')

    refute pane.consume_auto_close_mark(']')
    refute pane.consume_auto_close_mark(')')
    assert_equal 1, pane.instance_variable_get(:@auto_close_marks).size
  end

  def test_insert_bold_does_nothing_when_the_text_is_read_only
    pane = EditorPane.allocate
    text = FakeText.new('hello')
    text.define_singleton_method(:cget) { |key| key == 'state' ? 'disabled' : nil }
    app = Object.new
    app.define_singleton_method(:mark_modified) { flunk 'read-only edit marked the document dirty' }
    pane.instance_variable_set(:@text, text)
    pane.instance_variable_set(:@app, app)
    text.mark_set('insert', '1.5')

    pane.insert_bold

    assert_equal 'hello', text.value
  end

  def test_enable_editing_releases_the_read_only_button_and_toolbar
    editor = MarkdownEditor.allocate
    text = FakeText.new
    text.state = 'disabled'
    fake = Object.new
    fake.define_singleton_method(:text) { text }
    readonly = button_holding('pressed')
    bold = button_holding('disabled')
    editor.instance_variable_set(:@editor, fake)
    editor.instance_variable_set(:@readonly_btn, readonly)
    editor.instance_variable_set(:@bold_btn, bold)

    editor.enable_editing

    assert_equal 'normal', text.state
    assert_equal '!pressed', readonly.state
    assert_equal '!disabled', bold.state
  end

  def test_heading_insert_does_nothing_when_read_only
    editor = MarkdownEditor.allocate
    text = FakeText.new('line')
    text.define_singleton_method(:cget) { |_key| 'disabled' }
    fake = Object.new
    fake.define_singleton_method(:text) { text }
    editor.instance_variable_set(:@editor, fake)

    editor.insert_h1

    assert_equal 'line', text.value
  end

  def test_header_popup_closes_only_for_a_click_outside_it
    editor = MarkdownEditor.allocate
    popup = Object.new
    popup.define_singleton_method(:exist?) { true }
    popup.define_singleton_method(:winfo_rootx) { 100 }
    popup.define_singleton_method(:winfo_rooty) { 50 }
    popup.define_singleton_method(:winfo_width) { 40 }
    popup.define_singleton_method(:winfo_height) { 20 }
    editor.instance_variable_set(:@header_popup, popup)
    closed = false
    editor.define_singleton_method(:close_header_popup) do
      closed = true
      @header_popup = nil
    end

    editor.dismiss_header_popup_at(110, 55)
    refute closed

    editor.dismiss_header_popup_at(10, 10)
    assert closed
  end

  def button_holding(initial)
    held = initial
    button = Object.new
    button.define_singleton_method(:state) { held }
    button.define_singleton_method(:state=) { |value| held = value }
    button
  end
end

class FileSafetyRegressionTest < Minitest::Test
  def restore_dialogs
    Tk.define_singleton_method(:messageBox) { |**_kwargs| 'ok' }
    Tk.define_singleton_method(:getOpenFile) { |**_kwargs| nil }
  end

  def test_failed_open_names_the_path_and_leaves_the_document
    editor = MarkdownEditor.allocate
    fake = FakeEditor.new('keep me')
    editor.instance_variable_set(:@editor, fake)
    editor.instance_variable_set(:@is_modified, false)
    editor.instance_variable_set(:@current_filepath, '/tmp/original.md')
    editor.instance_variable_set(:@current_filename, 'original.md')
    missing = File.join(Dir.tmpdir, 'rubyknotte-missing-open.md')
    File.delete(missing) if File.exist?(missing)
    messages = []
    Tk.define_singleton_method(:getOpenFile) { |**_kwargs| missing }
    Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'ok' }

    begin
      editor.open_file
    ensure
      restore_dialogs
    end

    assert_equal 'keep me', fake.text.value
    assert_equal '/tmp/original.md', editor.instance_variable_get(:@current_filepath)
    assert_equal 'original.md', editor.instance_variable_get(:@current_filename)
    message = messages.first[:message]
    assert_includes message, missing
    assert_includes message, 'Could not open'
    assert_includes message, 'The open document was not changed.'
  end

  def test_failed_save_names_the_path_and_leaves_the_document
    Dir.mktmpdir('rubyknotte-save') do |dir|
      editor = MarkdownEditor.allocate
      fake = FakeEditor.new('new text')
      status = FakeLabel.new
      note = File.join(dir, 'notes.md')
      blocked = File.join(dir, 'missing', 'notes.md')
      File.write(note, 'old')
      editor.instance_variable_set(:@editor, fake)
      editor.instance_variable_set(:@status_center, status)
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_set(:@is_modified, true)
      editor.instance_variable_set(:@saved_text, 'old')
      editor.instance_variable_set(:@backup_warning, 'Recovery not written')
      status.text = 'notes.md'
      messages = []
      Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'ok' }

      begin
        editor.save_file(blocked)
      ensure
        restore_dialogs
      end

      assert_equal note, editor.instance_variable_get(:@current_filepath)
      assert_equal 'notes.md', editor.instance_variable_get(:@current_filename)
      assert editor.is_modified
      assert_equal 'old', editor.instance_variable_get(:@saved_text)
      assert_equal 'Recovery not written', editor.instance_variable_get(:@backup_warning)
      assert_equal 'old', File.read(note)
      assert_equal 'new text', fake.text.value
      message = messages.first[:message]
      assert_includes message, blocked
      assert_includes message, 'Could not save'
      assert_includes message, 'The file on disk and the open document were left unchanged.'
    end
  end

  def test_failed_recovery_read_names_the_path_and_leaves_the_document
    editor = MarkdownEditor.allocate
    fake = FakeEditor.new('keep me')
    editor.instance_variable_set(:@editor, fake)
    editor.instance_variable_set(:@current_filepath, '/tmp/original.md')
    editor.instance_variable_set(:@is_modified, false)
    missing = File.join(Dir.tmpdir, 'rubyknotte-missing-recovery.md')
    File.delete(missing) if File.exist?(missing)
    messages = []
    Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'ok' }

    begin
      refute editor.load_recovery_file(missing)
    ensure
      restore_dialogs
    end

    assert_equal 'keep me', fake.text.value
    assert_equal '/tmp/original.md', editor.instance_variable_get(:@current_filepath)
    refute editor.is_modified
    message = messages.first[:message]
    assert_includes message, missing
    assert_includes message, 'The open document was not changed.'
  end
end

class SavedTextRegressionTest < Minitest::Test
  def editor_with(text)
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@editor, FakeEditor.new(text))
    editor.instance_variable_set(:@current_filename, 'notes.md')
    editor.instance_variable_set(:@is_modified, false)
    editor.define_singleton_method(:update_window_title) {}
    editor
  end

  def test_undo_back_to_the_saved_text_clears_the_star_and_redo_sets_it
    editor = editor_with('saved')
    editor.instance_variable_set(:@saved_text, 'saved')
    editor.instance_variable_set(:@is_modified, true)
    text = editor.instance_variable_get(:@editor).text

    editor.sync_modified_from_saved_text
    refute editor.is_modified

    text.value = 'edited'
    editor.sync_modified_from_saved_text
    assert editor.is_modified

    text.value = 'saved'
    editor.sync_modified_from_saved_text
    refute editor.is_modified
  end

  def test_recovery_stays_dirty_because_it_has_no_saved_text
    editor = editor_with('crash')
    editor.instance_variable_set(:@saved_text, nil)
    editor.instance_variable_set(:@is_modified, true)

    editor.sync_modified_from_saved_text

    assert editor.is_modified
  end
end

class QuitRegressionTest < Minitest::Test
  def test_save_and_quit_does_not_exit_when_save_does_not_clear_modified_state
    editor = MarkdownEditor.allocate
    root = Object.new
    destroyed = false
    root.define_singleton_method(:destroy) { destroyed = true }

    editor.instance_variable_set(:@root, root)
    editor.instance_variable_set(:@is_modified, true)
    editor.define_singleton_method(:save_file) {}
    Tk.define_singleton_method(:messageBox) { |**_kwargs| 'yes' }

    editor.quit_app

    refute destroyed
  end
end

class UserSettingsRegressionTest < Minitest::Test
  def test_defaults_when_file_is_missing
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      settings = UserSettings.new(File.join(dir, 'settings.json'))

      assert_equal :sepia, settings[:theme]
      assert_equal 'Noto Sans', settings[:font_family]
      assert_equal 12, settings[:font_size]
      assert_equal 11, settings[:ui_font_size]
      assert_equal 4, settings[:line_spacing]
      assert_equal 25, settings[:text_padding_x]
      assert_equal 20, settings[:text_padding_y]
    end
  end

  def test_roundtrip_persists_theme_zoom_spacing_and_padding
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      settings = UserSettings.new(path)
      settings.replace(
        theme: :dark,
        font_family: 'Liberation Serif',
        font_size: 16,
        ui_font_size: 14,
        line_spacing: 8,
        text_padding_x: 30,
        text_padding_y: 24
      )

      assert settings.save

      loaded = UserSettings.new(path)
      assert_equal :dark, loaded[:theme]
      assert_equal 'Liberation Serif', loaded[:font_family]
      assert_equal 16, loaded[:font_size]
      assert_equal 14, loaded[:ui_font_size]
      assert_equal 8, loaded[:line_spacing]
      assert_equal 30, loaded[:text_padding_x]
      assert_equal 24, loaded[:text_padding_y]
    end
  end

  def test_unknown_theme_falls_back_to_sepia
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{"theme":"neon","font_size":14}')

      settings = UserSettings.new(path)

      assert_equal :sepia, settings[:theme]
      assert_equal 14, settings[:font_size]
    end
  end

  def test_corrupt_json_uses_defaults
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{not json')

      settings = UserSettings.new(path)

      assert_equal UserSettings::DEFAULTS, settings.to_h
    end
  end

  def test_clamps_out_of_range_values
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{"font_size":99,"line_spacing":-3,"text_padding_x":1,"ui_font_size":2}')

      settings = UserSettings.new(path)

      assert_equal 24, settings[:font_size]
      assert_equal 9, settings[:ui_font_size]
      assert_equal 0, settings[:line_spacing]
      assert_equal 2, settings[:text_padding_x]
    end
  end

  def test_non_finite_numbers_fall_back_instead_of_raising
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{"font_size":1e999,"line_spacing":1e999,"text_padding_x":1e999}')

      settings = UserSettings.new(path)

      assert_equal 12, settings[:font_size]
      assert_equal 4, settings[:line_spacing]
      assert_equal 25, settings[:text_padding_x]
      assert_equal 20, settings[:text_padding_y]
    end
  end

  def test_whole_numbers_are_clamped_and_other_text_is_rejected
    assert_equal [:ok, 12], UserSettings.whole_number('12', 8, 24)
    assert_equal [:ok, 8], UserSettings.whole_number('+8', 8, 24)
    assert_equal [:clamped, 24], UserSettings.whole_number('99', 8, 24)
    assert_equal [:clamped, 0], UserSettings.whole_number('-3', 0, 40)
    assert_equal [:invalid, nil], UserSettings.whole_number('1.5', 8, 24)
    assert_equal [:invalid, nil], UserSettings.whole_number('abc', 8, 24)
    assert_equal [:invalid, nil], UserSettings.whole_number('  ', 8, 24)
  end

  def test_blank_font_family_stays_noto_sans
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{"font_family":"  "}')

      settings = UserSettings.new(path)

      assert_equal 'Noto Sans', settings[:font_family]
      settings.replace(font_family: "Bad\nName")
      assert_equal 'Noto Sans', settings[:font_family]
    end
  end

  def test_a_settings_file_without_interface_size_uses_eleven
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      File.write(path, '{"theme":"dark","font_family":"Noto Sans","font_size":16,"line_spacing":4,"text_padding_x":25,"text_padding_y":20}')

      settings = UserSettings.new(path)

      assert_equal 16, settings[:font_size]
      assert_equal 11, settings[:ui_font_size]
      assert settings.save

      saved = JSON.parse(File.read(path))
      assert_equal 16, saved['font_size']
      assert_equal 11, saved['ui_font_size']
    end
  end
end

class PersistSettingsRegressionTest < Minitest::Test
  def test_persist_settings_writes_current_editor_values
    Dir.mktmpdir('rubyknotte-settings') do |dir|
      path = File.join(dir, 'settings.json')
      editor = MarkdownEditor.allocate
      editor.instance_variable_set(:@settings, UserSettings.new(path))
      editor.instance_variable_set(:@current_theme, :dark)
      editor.instance_variable_set(:@base_font_size, 18)
      editor.instance_variable_set(:@line_spacing, 6)
      editor.instance_variable_set(:@text_padding_x, 27)
      editor.instance_variable_set(:@text_padding_y, 22)

      assert editor.persist_settings

      loaded = UserSettings.new(path)
      assert_equal :dark, loaded[:theme]
      assert_equal 18, loaded[:font_size]
      assert_equal 6, loaded[:line_spacing]
      assert_equal 27, loaded[:text_padding_x]
      assert_equal 22, loaded[:text_padding_y]
    end
  end

  def test_persist_settings_is_a_noop_without_settings
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@settings, nil)

    refute editor.persist_settings
  end

  def test_spacing_and_padding_stop_at_the_saved_maximum
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@line_spacing, 40)
    editor.instance_variable_set(:@text_padding_x, 100)
    editor.instance_variable_set(:@text_padding_y, 100)
    editor.define_singleton_method(:apply_font_settings) {}
    editor.define_singleton_method(:persist_settings) { true }

    editor.change_spacing(2)
    editor.change_text_padding(2)

    assert_equal 40, editor.instance_variable_get(:@line_spacing)
    assert_equal 100, editor.instance_variable_get(:@text_padding_x)
    assert_equal 100, editor.instance_variable_get(:@text_padding_y)
  end

  def test_apply_appearance_uses_the_typed_values_without_a_reload
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@settings, nil)
    editor.instance_variable_set(:@current_theme, :sepia)
    editor.instance_variable_set(:@font_family, 'Noto Sans')
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@line_spacing, 4)
    editor.instance_variable_set(:@text_padding_x, 25)
    editor.instance_variable_set(:@text_padding_y, 20)
    applied = []
    editor.define_singleton_method(:apply_font_settings) { applied << :font }
    editor.define_singleton_method(:apply_theme) { applied << :theme }
    editor.define_singleton_method(:persist_settings) { true }

    values = editor.apply_appearance(
      font_family: 'Georgia',
      font_size: 99,
      line_spacing: -4,
      text_padding_x: 1,
      text_padding_y: 500
    )

    assert_equal 'Georgia', values[:font_family]
    assert_equal 24, editor.instance_variable_get(:@base_font_size)
    assert_equal 0, editor.instance_variable_get(:@line_spacing)
    assert_equal 2, editor.instance_variable_get(:@text_padding_x)
    assert_equal 100, editor.instance_variable_get(:@text_padding_y)
    assert_equal [:font], applied

    editor.apply_appearance(font_family: '   ', theme: :dark)
    assert_equal 'Noto Sans', editor.instance_variable_get(:@font_family)
    assert_equal :dark, editor.instance_variable_get(:@current_theme)
    assert_equal [:font, :theme, :font], applied
  end

  def test_an_invalid_number_does_not_replace_the_setting
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@settings, nil)
    editor.instance_variable_set(:@current_theme, :sepia)
    editor.instance_variable_set(:@font_family, 'Noto Sans')
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@line_spacing, 4)
    editor.instance_variable_set(:@text_padding_x, 25)
    editor.instance_variable_set(:@text_padding_y, 20)
    editor.define_singleton_method(:apply_font_settings) {}
    editor.define_singleton_method(:apply_theme) {}
    editor.define_singleton_method(:persist_settings) { true }

    status, shown = editor.apply_setting_number(:font_size, 'nope')
    assert_equal :invalid, status
    assert_equal 12, shown
    assert_equal 12, editor.instance_variable_get(:@base_font_size)

    status, shown = editor.apply_setting_number(:text_padding_x, '1')
    assert_equal :applied, status
    assert_equal 2, shown
    assert_equal 2, editor.instance_variable_get(:@text_padding_x)
  end

  def test_a_failed_settings_save_is_reported_once
    editor = MarkdownEditor.allocate
    settings = UserSettings.allocate
    settings.instance_variable_set(:@values, UserSettings::DEFAULTS.dup)
    settings.define_singleton_method(:replace) { |**_attrs| self }
    settings.define_singleton_method(:save) { false }
    editor.instance_variable_set(:@settings, settings)
    editor.instance_variable_set(:@current_theme, :sepia)
    editor.instance_variable_set(:@font_family, 'Noto Sans')
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@line_spacing, 4)
    editor.instance_variable_set(:@text_padding_x, 25)
    editor.instance_variable_set(:@text_padding_y, 20)

    messages = []
    Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'ok' }

    refute editor.persist_settings
    refute editor.persist_settings

    assert_equal 1, messages.length
    assert_equal 'Settings Not Saved', messages.first[:title]
  end

  def test_interface_size_does_not_change_the_document
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@settings, nil)
    editor.instance_variable_set(:@current_theme, :sepia)
    editor.instance_variable_set(:@font_family, 'Noto Sans')
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@ui_font_size, 11)
    editor.instance_variable_set(:@line_spacing, 4)
    editor.instance_variable_set(:@text_padding_x, 25)
    editor.instance_variable_set(:@text_padding_y, 20)
    applied = []
    editor.define_singleton_method(:apply_font_settings) { applied << :font }
    editor.define_singleton_method(:apply_theme) { applied << :theme }
    editor.define_singleton_method(:persist_settings) { true }
    editor.define_singleton_method(:refresh_interface_font) { applied << :ui }

    values = editor.apply_appearance(ui_font_size: 20)

    assert_equal 14, values[:ui_font_size]
    assert_equal 14, editor.instance_variable_get(:@ui_font_size)
    assert_equal 12, editor.instance_variable_get(:@base_font_size)
    assert_equal ['Noto Sans', 14], editor.interface_font
    assert_equal [:theme, :ui], applied

    editor.apply_appearance(font_size: 15)
    assert_equal 15, editor.instance_variable_get(:@base_font_size)
    assert_equal 14, editor.instance_variable_get(:@ui_font_size)
    assert_equal [:theme, :ui, :font], applied
  end

  def test_zoom_does_not_change_interface_size
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@ui_font_size, 11)
    editor.define_singleton_method(:apply_font_settings) {}
    editor.define_singleton_method(:persist_settings) { true }

    editor.zoom_in
    editor.zoom_in
    assert_equal 14, editor.instance_variable_get(:@base_font_size)
    assert_equal 11, editor.instance_variable_get(:@ui_font_size)
    assert_equal ['Noto Sans', 11], editor.interface_font

    editor.reset_zoom
    assert_equal 12, editor.instance_variable_get(:@base_font_size)
    assert_equal 11, editor.instance_variable_get(:@ui_font_size)
  end

  def test_an_invalid_interface_size_is_rejected
    editor = MarkdownEditor.allocate
    editor.instance_variable_set(:@settings, nil)
    editor.instance_variable_set(:@current_theme, :sepia)
    editor.instance_variable_set(:@font_family, 'Noto Sans')
    editor.instance_variable_set(:@base_font_size, 12)
    editor.instance_variable_set(:@ui_font_size, 11)
    editor.instance_variable_set(:@line_spacing, 4)
    editor.instance_variable_set(:@text_padding_x, 25)
    editor.instance_variable_set(:@text_padding_y, 20)
    editor.define_singleton_method(:apply_font_settings) {}
    editor.define_singleton_method(:apply_theme) {}
    editor.define_singleton_method(:persist_settings) { true }

    status, shown = editor.apply_setting_number(:ui_font_size, '11.5')
    assert_equal :invalid, status
    assert_equal 11, shown
    assert_equal 11, editor.instance_variable_get(:@ui_font_size)
    assert_equal 12, editor.instance_variable_get(:@base_font_size)
  end
end

class RecoveryRegressionTest < Minitest::Test
  def setup_editor(dir)
    editor = MarkdownEditor.allocate
    fake = FakeEditor.new
    notebook = FakeNotebook.new
    status_center = FakeLabel.new
    status_left = FakeLabel.new
    editor.instance_variable_set(:@editor, fake)
    editor.instance_variable_set(:@notebook, notebook)
    editor.instance_variable_set(:@tab_frame, Object.new)
    editor.instance_variable_set(:@status_center, status_center)
    editor.instance_variable_set(:@status_left, status_left)
    editor.instance_variable_set(:@backup_dir, dir)
    editor.instance_variable_set(:@backup_file, File.join(dir, 'recovery.md'))
    editor.instance_variable_set(:@recovery_meta, File.join(dir, 'recovery.json'))
    editor.instance_variable_set(:@recovery_lock, File.join(dir, 'recovery.pid'))
    editor.instance_variable_set(:@recovery_writer, true)
    editor.instance_variable_set(:@current_filename, 'Untitled.md')
    editor.instance_variable_set(:@current_filepath, nil)
    editor.instance_variable_set(:@is_modified, false)
    editor.define_singleton_method(:update_header_list) {}
    editor.define_singleton_method(:update_status_left) {}
    editor.define_singleton_method(:update_current_header) {}
    editor
  end

  def test_rotate_moves_text_and_sidecar
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      File.write(editor.instance_variable_get(:@backup_file), "# Kept\n\nbody")
      File.write(editor.instance_variable_get(:@recovery_meta), '{"filename":"notes.md"}')

      editor.rotate_backups

      refute File.exist?(File.join(dir, 'recovery.md'))
      refute File.exist?(File.join(dir, 'recovery.json'))
      assert_equal "# Kept\n\nbody", File.read(File.join(dir, 'recovery.md.bak'))
      assert_equal '{"filename":"notes.md"}', File.read(File.join(dir, 'recovery.json.bak'))
    end
  end

  def test_declining_startup_restore_rotates_and_accepting_keeps_the_file
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      recovery = editor.instance_variable_get(:@backup_file)
      File.write(recovery, "# Crash\n\nstill here")
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => '/tmp/notes.md', 'filename' => 'notes.md'))

      editor.apply_startup_recovery_choice('no')
      assert File.exist?(File.join(dir, 'recovery.md.bak'))
      refute File.exist?(recovery)

      File.write(recovery, "# Crash\n\nstill here")
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => '/tmp/notes.md', 'filename' => 'notes.md'))
      editor.apply_startup_recovery_choice('yes')

      assert File.exist?(recovery)
      assert_equal "# Crash\n\nstill here", editor.instance_variable_get(:@editor).text.value
      assert_equal '/tmp/notes.md', editor.instance_variable_get(:@current_filepath)
      assert_equal 'notes.md', editor.instance_variable_get(:@current_filename)
      assert editor.is_modified
      assert_nil editor.instance_variable_get(:@saved_text)
    end
  end

  def test_new_file_does_not_rotate_recovery
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      fake = editor.instance_variable_get(:@editor)
      fake.text.value = 'old text'
      editor.instance_variable_set(:@is_modified, true)
      editor.define_singleton_method(:confirm_discard_changes) { |_label| true }
      File.write(editor.instance_variable_get(:@backup_file), 'crash text')

      editor.new_file

      assert_equal '', fake.text.value
      assert_equal 'crash text', File.read(editor.instance_variable_get(:@backup_file))
    end
  end

  def test_summary_includes_source_time_size_and_first_line
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      path = editor.instance_variable_get(:@backup_file)
      File.write(path, "\n# Hello recovery\n\nmore")
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('filename' => 'notes.md'))

      summary = editor.recovery_summary(path, 'Latest')

      assert_includes summary, 'Latest: notes.md'
      assert_includes summary, '# Hello recovery'
      assert_includes summary, 'B'
    end
  end

  def test_save_clears_current_recovery_but_not_the_previous_copy
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      File.write(editor.instance_variable_get(:@backup_file), 'unsaved')
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => note, 'filename' => 'notes.md'))
      File.write("#{editor.instance_variable_get(:@backup_file)}.bak", 'older')
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_get(:@editor).text.value = 'saved text'

      editor.save_file

      assert_equal 'saved text', File.read(note)
      assert_equal 'saved text', editor.instance_variable_get(:@saved_text)
      refute File.exist?(editor.instance_variable_get(:@backup_file))
      refute File.exist?(editor.instance_variable_get(:@recovery_meta))
      assert_equal 'older', File.read("#{editor.instance_variable_get(:@backup_file)}.bak")
      refute editor.is_modified
    end
  end

  def test_save_keeps_recovery_that_belongs_to_a_different_file
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'other.md')
      File.write(editor.instance_variable_get(:@backup_file), 'crash text')
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => '/tmp/notes.md', 'filename' => 'notes.md'))
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'other.md')
      editor.instance_variable_get(:@editor).text.value = 'other text'

      editor.save_file

      assert_equal 'crash text', File.read(editor.instance_variable_get(:@backup_file))
      assert File.exist?(editor.instance_variable_get(:@recovery_meta))
    end
  end

  def test_save_keeps_recovery_when_the_owner_is_unknown
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      File.write(editor.instance_variable_get(:@backup_file), 'crash text')
      File.write(editor.instance_variable_get(:@recovery_meta), '{}')
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_get(:@editor).text.value = 'saved text'

      editor.save_file

      assert_equal 'crash text', File.read(editor.instance_variable_get(:@backup_file))
      assert File.exist?(editor.instance_variable_get(:@recovery_meta))
    end
  end

  def test_save_as_from_untitled_clears_a_sidecar_that_names_no_path
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      dest = File.join(dir, 'notes.md')
      File.write(editor.instance_variable_get(:@backup_file), 'unsaved')
      File.write(
        editor.instance_variable_get(:@recovery_meta),
        JSON.generate('path' => nil, 'filename' => 'Untitled.md')
      )
      editor.instance_variable_get(:@editor).text.value = 'saved text'
      Tk.define_singleton_method(:getSaveFile) { |**_kwargs| dest }

      editor.save_as_file

      assert_equal dest, editor.instance_variable_get(:@current_filepath)
      assert_equal 'saved text', File.read(dest)
      refute File.exist?(editor.instance_variable_get(:@backup_file))
      refute editor.is_modified
    end
  end

  def test_save_as_keeps_the_previous_path_when_the_write_fails
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      original = File.join(dir, 'notes.md')
      File.write(original, 'old')
      blocked = File.join(dir, 'missing', 'notes.md')
      editor.instance_variable_set(:@current_filepath, original)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_set(:@is_modified, true)
      editor.instance_variable_set(:@saved_text, 'old')
      editor.instance_variable_get(:@status_center).text = 'notes.md'
      editor.instance_variable_get(:@editor).text.value = 'new text'
      Tk.define_singleton_method(:getSaveFile) { |**_kwargs| blocked }

      editor.save_as_file

      assert_equal original, editor.instance_variable_get(:@current_filepath)
      assert_equal 'notes.md', editor.instance_variable_get(:@current_filename)
      assert_equal 'notes.md', editor.instance_variable_get(:@status_center).text
      assert editor.is_modified
      assert_equal 'old', editor.instance_variable_get(:@saved_text)
      assert_equal 'old', File.read(original)
    end
  end

  def test_backup_writes_sidecar_with_the_open_path
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      editor.instance_variable_set(:@current_filepath, '/tmp/notes.md')
      editor.instance_variable_set(:@current_filename, 'notes.md')

      editor.write_backup_atomic("# Note\n")

      meta = JSON.parse(File.read(editor.instance_variable_get(:@recovery_meta)))
      assert_equal '/tmp/notes.md', meta['path']
      assert_equal 'notes.md', meta['filename']
      assert_equal "# Note\n", File.read(editor.instance_variable_get(:@backup_file))
      refute File.exist?("#{editor.instance_variable_get(:@backup_file)}.tmp")
      refute File.exist?("#{editor.instance_variable_get(:@recovery_meta)}.tmp")
    end
  end

  def test_second_window_does_not_take_a_live_lock
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      pid = Process.spawn('sleep', '30')
      begin
        editor = setup_editor(dir)
        File.write(editor.instance_variable_get(:@recovery_lock), "#{pid}\n")

        editor.claim_recovery_lock

        refute editor.instance_variable_get(:@recovery_writer)
        assert_equal pid.to_s, File.read(editor.instance_variable_get(:@recovery_lock)).strip
      ensure
        Process.kill('TERM', pid)
        Process.wait(pid)
      end
    end
  end

  def test_dead_lock_can_be_claimed
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      pid = Process.spawn('sleep', '0.2')
      Process.wait(pid)
      editor = setup_editor(dir)
      File.write(editor.instance_variable_get(:@recovery_lock), "#{pid}\n")

      editor.claim_recovery_lock

      assert editor.instance_variable_get(:@recovery_writer)
      assert_equal Process.pid.to_s, File.read(editor.instance_variable_get(:@recovery_lock)).strip
      editor.release_recovery_lock
      refute File.exist?(editor.instance_variable_get(:@recovery_lock))
    end
  end

  def test_a_held_lock_is_not_stolen_from_a_dead_pid
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      dead = Process.spawn('sleep', '0.2')
      Process.wait(dead)
      editor = setup_editor(dir)
      lock = editor.instance_variable_get(:@recovery_lock)
      File.write(lock, "#{dead}\n")
      read_io, write_io = IO.pipe
      holder = Process.spawn(
        RbConfig.ruby, '-e',
        'file = File.open(ARGV[0], File::RDWR); file.flock(File::LOCK_EX); $stdout.write("held\n"); $stdout.flush; sleep 30',
        lock,
        out: write_io
      )
      write_io.close
      begin
        assert_equal "held\n", read_io.gets

        editor.claim_recovery_lock

        refute editor.instance_variable_get(:@recovery_writer)
        assert_equal dead.to_s, File.read(lock).strip
      ensure
        begin
          Process.kill('TERM', holder)
        rescue Errno::ESRCH
          nil
        end
        Process.wait(holder) rescue nil
        read_io.close
      end
    end
  end

  def test_save_replaces_the_file_without_leaving_a_temp
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      File.write(note, 'old text')
      File.chmod(0o600, note)
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_get(:@editor).text.value = 'new text'

      editor.save_file

      assert_equal 'new text', File.read(note)
      assert_equal 0o600, File.stat(note).mode & 0o777
      refute Dir.children(dir).any? { |name| name.include?('.tmp') }
      refute editor.is_modified
    end
  end

  def test_delete_refuses_while_this_window_holds_the_lock
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      backup = editor.instance_variable_get(:@backup_file)
      File.write(backup, 'crash')
      messages = []
      Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'yes' }

      begin
        refute editor.delete_recovery_backups
      ensure
        Tk.define_singleton_method(:messageBox) { |**_kwargs| 'ok' }
      end

      assert_equal 'crash', File.read(backup)
      assert_includes messages.first[:message], 'This window is using the recovery files'
    end
  end

  def test_delete_removes_current_and_previous_when_unlocked
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      editor.instance_variable_set(:@recovery_writer, false)
      backup = editor.instance_variable_get(:@backup_file)
      meta = editor.instance_variable_get(:@recovery_meta)
      File.write(backup, 'crash')
      File.write(meta, '{}')
      File.write("#{backup}.bak", 'older')
      File.write("#{meta}.bak", '{}')
      messages = []
      Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'yes' }

      begin
        assert editor.delete_recovery_backups
      ensure
        Tk.define_singleton_method(:messageBox) { |**_kwargs| 'ok' }
      end

      refute File.exist?(backup)
      refute File.exist?(meta)
      refute File.exist?("#{backup}.bak")
      refute File.exist?("#{meta}.bak")
      assert_includes messages.first[:message], 'recovery.md'
      assert_includes messages.first[:message], 'recovery.json.bak'
    end
  end

  def test_delete_leaves_the_files_when_the_user_says_no
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      editor.instance_variable_set(:@recovery_writer, false)
      backup = editor.instance_variable_get(:@backup_file)
      File.write(backup, 'crash')
      Tk.define_singleton_method(:messageBox) { |**_kwargs| 'no' }

      begin
        refute editor.delete_recovery_backups
      ensure
        Tk.define_singleton_method(:messageBox) { |**_kwargs| 'ok' }
      end

      assert_equal 'crash', File.read(backup)
    end
  end

  def test_delete_refuses_when_another_process_holds_the_lock
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      editor.instance_variable_set(:@recovery_writer, false)
      backup = editor.instance_variable_get(:@backup_file)
      lock = editor.instance_variable_get(:@recovery_lock)
      File.write(backup, 'crash')
      File.write(lock, "1\n")
      read_io, write_io = IO.pipe
      holder = Process.spawn(
        RbConfig.ruby, '-e',
        'file = File.open(ARGV[0], File::RDWR); file.flock(File::LOCK_EX); $stdout.write("held\n"); $stdout.flush; sleep 30',
        lock,
        out: write_io
      )
      write_io.close
      messages = []
      begin
        assert_equal "held\n", read_io.gets
        Tk.define_singleton_method(:messageBox) { |**kwargs| messages << kwargs; 'yes' }

        refute editor.delete_recovery_backups

        assert_equal 'crash', File.read(backup)
        assert_includes messages.first[:message], 'Another RubykNotte window'
      ensure
        Tk.define_singleton_method(:messageBox) { |**_kwargs| 'ok' }
        begin
          Process.kill('TERM', holder)
        rescue Errno::ESRCH
          nil
        end
        Process.wait(holder) rescue nil
        read_io.close
      end
    end
  end

  def test_failed_background_backup_sets_a_status_warning_until_the_next_write
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      editor.instance_variable_set(:@is_modified, true)
      editor.define_singleton_method(:write_backup_atomic) { |_content| raise Errno::EACCES }

      editor.perform_background_backup

      assert_equal 'Recovery not written', editor.instance_variable_get(:@backup_warning)

      editor.define_singleton_method(:write_backup_atomic) { |_content| }
      editor.perform_background_backup

      assert_nil editor.instance_variable_get(:@backup_warning)
    end
  end

  def test_undo_back_to_saved_text_clears_the_recovery_of_that_file
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      backup = editor.instance_variable_get(:@backup_file)
      meta = editor.instance_variable_get(:@recovery_meta)
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@current_filename, 'notes.md')
      editor.instance_variable_set(:@saved_text, 'saved')
      editor.instance_variable_set(:@is_modified, true)
      editor.instance_variable_set(:@backup_warning, 'Recovery not written')
      editor.instance_variable_get(:@editor).text.value = 'saved'
      File.write(backup, 'unsaved edit')
      File.write("#{backup}.bak", 'older')
      File.write(meta, JSON.generate('path' => note, 'filename' => 'notes.md'))

      editor.sync_modified_from_saved_text

      refute editor.is_modified
      refute File.exist?(backup)
      refute File.exist?(meta)
      assert_equal 'older', File.read("#{backup}.bak")
      assert_nil editor.instance_variable_get(:@backup_warning)
    end
  end

  def test_undo_back_to_saved_text_keeps_another_files_recovery
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      backup = editor.instance_variable_get(:@backup_file)
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@saved_text, 'saved')
      editor.instance_variable_set(:@is_modified, true)
      editor.instance_variable_get(:@editor).text.value = 'saved'
      File.write(backup, 'other crash')
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => '/tmp/other.md', 'filename' => 'other.md'))

      editor.sync_modified_from_saved_text

      refute editor.is_modified
      assert_equal 'other crash', File.read(backup)
    end
  end

  def test_becoming_dirty_again_does_not_delete_recovery
    Dir.mktmpdir('rubyknotte-recovery') do |dir|
      editor = setup_editor(dir)
      note = File.join(dir, 'notes.md')
      backup = editor.instance_variable_get(:@backup_file)
      editor.instance_variable_set(:@current_filepath, note)
      editor.instance_variable_set(:@saved_text, 'saved')
      editor.instance_variable_set(:@is_modified, false)
      editor.instance_variable_get(:@editor).text.value = 'edited'
      File.write(backup, 'edited')
      File.write(editor.instance_variable_get(:@recovery_meta), JSON.generate('path' => note, 'filename' => 'notes.md'))

      editor.sync_modified_from_saved_text

      assert editor.is_modified
      assert_equal 'edited', File.read(backup)
    end
  end
end
