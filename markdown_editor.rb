# frozen_string_literal: true

class MarkdownEditor
  attr_accessor :is_modified, :tab_frame, :status_left, :root, :current_theme, :last_keypress_time

  def initialize
    @root = TkRoot.new { title "Untitled.md — RubykNotte" }
    Tk::Tile::Style.theme_use('clam')
    @callback_refs = []

    disable_tk_emacs_bindings

    @root.minsize(800, 600)
    @root.geometry('900x700')
    @root.pack_propagate(false)

    @is_modified = false
    @saved_text = ''
    @current_filename = 'Untitled.md'
    @current_filepath = nil

    @settings = UserSettings.new
    @base_font_size = @settings[:font_size]
    @ui_font_size = @settings[:ui_font_size]
    @font_family = @settings[:font_family]
    @line_spacing = @settings[:line_spacing]
    @text_padding_x = @settings[:text_padding_x]
    @text_padding_y = @settings[:text_padding_y]
    @current_theme = @settings[:theme]
    @last_keypress_time = Time.now
    @backup_due_time = nil

    @backup_dir = File.join(Dir.home, '.markdown_editor_backups')
    @backup_file = File.join(@backup_dir, 'recovery.md')
    @recovery_meta = File.join(@backup_dir, 'recovery.json')
    @recovery_lock = File.join(@backup_dir, 'recovery.pid')
    @recovery_lock_io = nil
    @recovery_writer = false
    Dir.mkdir(@backup_dir) unless Dir.exist?(@backup_dir)

    claim_recovery_lock

    quit_app_proc = proc { quit_app }
    @callback_refs << quit_app_proc
    @root.protocol('WM_DELETE_WINDOW', quit_app_proc)

    @find_dialog = nil
    @goto_dialog = nil
    @settings_dialog = nil
    @header_popup = nil
    @header_popup_scroll = nil
    
    @popup_close_proc = proc { |ev| dismiss_header_popup_at(ev.x_root, ev.y_root) }
    @callback_refs << @popup_close_proc
    @root.bind('ButtonPress-1', @popup_close_proc)
    Tk.bind_all('ButtonPress-1', @popup_close_proc)

    setup_ui
    apply_theme
    apply_font_settings
    update_window_title

    update_current_header

    offer_startup_recovery
    schedule_next_backup_check(10000)
  end

  def schedule_next_backup_check(ms)
    Tk.after_cancel(@backup_check_timer) if @backup_check_timer
    @backup_check_proc = proc { check_backup }
    @backup_check_timer = Tk.after(ms, &@backup_check_proc)
  end

  def check_backup
    unless @recovery_writer
      schedule_next_backup_check(10000)
      return
    end

    if @is_modified
      time_since_type = Time.now - (@last_keypress_time || Time.now)
      
      if time_since_type > 2
        perform_background_backup
        @backup_due_time = nil
        schedule_next_backup_check(10000)
      else
        @backup_due_time ||= Time.now
        if Time.now - @backup_due_time >= 5
          perform_background_backup
          @backup_due_time = nil
          schedule_next_backup_check(10000)
        else
          schedule_next_backup_check(1000)
        end
      end
    else
      @backup_due_time = nil
      schedule_next_backup_check(10000)
    end
  end

  def perform_background_backup
    return unless @is_modified
    return unless @recovery_writer

    begin
      content = @editor.text.get('1.0', 'end - 1 char')
      write_backup_atomic(content)
      note_backup_warning(nil)
    rescue StandardError
      note_backup_warning('Recovery not written')
    end
  end

  def write_backup_atomic(content)
    return unless @recovery_writer

    Dir.mkdir(@backup_dir) unless Dir.exist?(@backup_dir)
    text_tmp = "#{@backup_file}.tmp"
    meta_tmp = "#{@recovery_meta}.tmp"
    payload = {
      'path' => @current_filepath,
      'filename' => @current_filename,
      'saved_at' => Time.now.strftime('%Y-%m-%dT%H:%M:%S')
    }
    File.write(text_tmp, content, encoding: 'UTF-8')
    File.write(meta_tmp, JSON.generate(payload), encoding: 'UTF-8')
    # Both temps exist before either live file changes. Text is renamed
    # first so a crash keeps the new text even if the sidecar is still old.
    FileUtils.mv(text_tmp, @backup_file, force: true)
    FileUtils.mv(meta_tmp, @recovery_meta, force: true)
  rescue StandardError
    File.delete(text_tmp) if text_tmp && File.exist?(text_tmp)
    File.delete(meta_tmp) if meta_tmp && File.exist?(meta_tmp)
    raise
  end

  def claim_recovery_lock
    @recovery_writer = false
    Dir.mkdir(@backup_dir) unless Dir.exist?(@backup_dir)

    io = File.open(@recovery_lock, File::RDWR | File::CREAT, 0644)
    unless io.flock(File::LOCK_EX | File::LOCK_NB)
      io.close
      return
    end

    pid = Integer(io.read.to_s.strip) rescue 0
    if pid > 0 && pid != Process.pid && process_alive?(pid)
      io.flock(File::LOCK_UN)
      io.close
      return
    end

    io.rewind
    io.truncate(0)
    io.write("#{Process.pid}\n")
    io.flush
    @recovery_lock_io = io
    @recovery_writer = true
  end

  def note_backup_warning(warning)
    return if @backup_warning == warning

    @backup_warning = warning
    update_status_left if @status_left && @editor
  rescue StandardError
    nil
  end

  # A second open in this process can lock the file, because flock is per
  # process. Callers must refuse first when this window is the writer.
  def recovery_lock_blocked?
    return false unless @recovery_lock && File.exist?(@recovery_lock)

    io = nil
    locked = false
    io = File.open(@recovery_lock, File::RDWR)
    locked = io.flock(File::LOCK_EX | File::LOCK_NB)
    return true unless locked

    pid = Integer(io.read.to_s.strip) rescue 0
    pid > 0 && pid != Process.pid && process_alive?(pid)
  rescue SystemCallError
    true
  ensure
    if locked
      begin
        io.flock(File::LOCK_UN)
      rescue SystemCallError
        nil
      end
    end
    begin
      io&.close
    rescue SystemCallError
      nil
    end
  end

  def report_file_error(title, action, path, error)
    detail = error.respond_to?(:message) ? error.message.to_s : error.to_s
    detail = 'Unknown error' if detail.strip.empty?
    unchanged = if action == 'save'
                  'The file on disk and the open document were left unchanged.'
                else
                  'The open document was not changed.'
                end
    Tk.messageBox(
      type: 'ok',
      icon: 'error',
      title: title,
      message: "Could not #{action} #{path}.\n#{detail}\n\n#{unchanged}"
    )
  end

  def process_alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  rescue Errno::EPERM
    true
  end

  def release_recovery_lock
    return unless @recovery_writer && @recovery_lock && File.exist?(@recovery_lock)

    current = File.read(@recovery_lock).strip
    File.delete(@recovery_lock) if current == Process.pid.to_s
  rescue SystemCallError
    nil
  ensure
    @recovery_lock_io&.close
    @recovery_lock_io = nil
  end

  def recovery_has_text?(path)
    File.file?(path) && File.size(path) > 0
  rescue SystemCallError
    false
  end

  def recovery_meta_for(text_path)
    return @recovery_meta if text_path == @backup_file
    return "#{@recovery_meta}.bak" if text_path == "#{@backup_file}.bak"

    "#{text_path}.json"
  end

  def read_recovery_meta(text_path)
    meta_path = recovery_meta_for(text_path)
    return {} unless meta_path && File.file?(meta_path)

    raw = JSON.parse(File.read(meta_path, encoding: 'UTF-8'))
    raw.is_a?(Hash) ? raw : {}
  rescue JSON::ParserError, SystemCallError, EncodingError
    {}
  end

  def first_recovery_line(path)
    line = ''
    File.open(path, 'r:UTF-8') do |file|
      file.each_line do |raw|
        text = raw.strip
        next if text.empty?

        line = text
        break
      end
    end
    return '(empty)' if line.empty?

    line.length > 80 ? "#{line[0, 77]}..." : line
  rescue EncodingError, SystemCallError
    '(unreadable)'
  end

  def format_bytes(size)
    return "#{size} B" if size < 1024

    format('%.1f KB', size / 1024.0)
  end

  def recovery_summary(path, label)
    stat = File.stat(path)
    meta = read_recovery_meta(path)
    name = meta['filename'].to_s
    name = 'Untitled' if name.empty?
    "#{label}: #{name} — #{stat.mtime.strftime('%Y-%m-%d %H:%M')} — #{format_bytes(stat.size)}\n#{first_recovery_line(path)}"
  end

  def recovery_choices
    choices = []
    if recovery_has_text?(@backup_file)
      choices << {
        path: @backup_file,
        label: 'Open latest',
        summary: recovery_summary(@backup_file, 'Latest')
      }
    end
    previous = "#{@backup_file}.bak"
    if recovery_has_text?(previous)
      choices << {
        path: previous,
        label: 'Open previous',
        summary: recovery_summary(previous, 'Previous')
      }
    end
    choices
  end

  def offer_startup_recovery
    unless @recovery_writer
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'Another RubykNotte window is already running. This window will not write a crash recovery.'
      )
      return
    end
    return unless recovery_has_text?(@backup_file)

    answer = Tk.messageBox(
      type: 'yesno', icon: 'question', title: 'Restore recovery?',
      message: "#{recovery_summary(@backup_file, 'Latest')}\n\nRestore this unsaved text?\nYes opens it. No starts blank and keeps this copy as the previous recovery."
    )
    apply_startup_recovery_choice(answer)
  end

  def apply_startup_recovery_choice(answer)
    if answer == 'yes'
      load_recovery_file(@backup_file)
    else
      rotate_backups
    end
  end

  def clear_current_recovery(previous_path = @current_filepath)
    return unless @recovery_writer
    return unless File.exist?(@backup_file) || (@recovery_meta && File.exist?(@recovery_meta))

    meta = read_recovery_meta(@backup_file)
    return unless recovery_belongs_to_save?(meta, previous_path)

    File.delete(@backup_file) if File.exist?(@backup_file)
    File.delete(@recovery_meta) if @recovery_meta && File.exist?(@recovery_meta)
  rescue SystemCallError
    nil
  end

  def recovery_belongs_to_save?(meta, previous_path)
    source = meta['path']
    source = nil unless source.is_a?(String) && !source.strip.empty?
    if source
      source == @current_filepath || source == previous_path
    else
      # A sidecar with no path belongs to the untitled buffer. Missing or
      # unreadable metadata has no filename, so it is left on disk.
      previous_path.nil? && meta['filename'].is_a?(String) && !meta['filename'].strip.empty?
    end
  end

  def disable_tk_emacs_bindings
    @emacs_kill_proc = proc { 'break' }
    @callback_refs << @emacs_kill_proc
    # Ctrl-H stays: it is Tk's backspace (delete the character on the left).
    # Ctrl-D is stopped here because Ctrl+Shift+D often arrives as Control-d
    # and was deleting a character instead of duplicating the line.
    # Ctrl-Up/Down are stopped so paragraph motion cannot run instead of move-line.
    [
      'Control-b', 'Control-i', 'Control-k', 'Control-f', 'Control-g',
      'Control-s', 'Control-o', 'Control-n', 'Control-q', 'Control-d',
      'Control-Up', 'Control-Down', 'Control-Key-Up', 'Control-Key-Down'
    ].each do |key|
      Tk.bind('Text', key, @emacs_kill_proc)
    end
  end

  def mark_modified
    if !@is_modified
      @is_modified = true
      update_window_title
    end
  end

  # Clean text is whatever Save, New, or Open last put in the widget.
  # A recovery has no clean text, so undo cannot clear its star.
  # Returning to the clean text drops the recovery of the undone edit, or the
  # next launch would offer text the user already undid.
  def sync_modified_from_saved_text
    return unless @editor && @editor.text

    current = @editor.text.get('1.0', 'end - 1 char')
    dirty = @saved_text.nil? || current != @saved_text
    return if @is_modified == dirty

    @is_modified = dirty
    update_window_title
    return if dirty

    note_backup_warning(nil)
    clear_current_recovery
  end

  def update_window_title
    return unless @root

    star = @is_modified ? '* ' : ''
    @root.title = "#{star}#{@current_filename} — RubykNotte"
  end

  def setup_ui
    me = self

    @menubar = Tk::Tile::Frame.new(@root)
    @menubar.style = 'Menubar.TFrame'
    @menubar.pack(fill: 'x')

    @file_menu = TkMenu.new(@root, tearoff: 0, font: interface_font)

    new_file_proc = proc { new_file }
    @callback_refs << new_file_proc
    @file_menu.add('command', label: 'New', accel: 'Ctrl+N', command: new_file_proc)

    open_file_proc = proc { open_file }
    @callback_refs << open_file_proc
    @file_menu.add('command', label: 'Open...', accel: 'Ctrl+O', command: open_file_proc)

    save_file_proc = proc { save_file }
    @callback_refs << save_file_proc
    @file_menu.add('command', label: 'Save', accel: 'Ctrl+S', command: save_file_proc)

    save_as_file_proc = proc { save_as_file }
    @callback_refs << save_as_file_proc
    @file_menu.add('command', label: 'Save As...', accel: 'Ctrl+Shift+S', command: save_as_file_proc)
    
    @file_menu.add('separator')

    open_recovery_file_proc = proc { open_recovery_file }
    @callback_refs << open_recovery_file_proc
    @file_menu.add('command', label: 'Open Recovery Backup...', command: open_recovery_file_proc)

    delete_recovery_proc = proc { delete_recovery_backups }
    @callback_refs << delete_recovery_proc
    @file_menu.add('command', label: 'Delete Recovery Backup...', command: delete_recovery_proc)

    @file_menu.add('separator')

    quit_app_proc_menu = proc { quit_app }
    @callback_refs << quit_app_proc_menu
    @file_menu.add('command', label: 'Quit', accel: 'Ctrl+Q', command: quit_app_proc_menu)

    file_btn_cmd = proc {
      x = @file_btn.winfo_rootx
      y = @file_btn.winfo_rooty + @file_btn.winfo_height
      @file_menu.popup(x, y)
    }
    @callback_refs << file_btn_cmd
    @file_btn = Tk::Tile::Button.new(@menubar) {
      style 'Menubar.TButton'
      text "File"
      command file_btn_cmd
    }
    @file_btn.pack(side: 'left', padx: Theme::SPACING[:xs], pady: 2)

    @edit_menu = TkMenu.new(@root, tearoff: 0, font: interface_font)

    open_find_dialog_proc = proc { open_find_dialog }
    @callback_refs << open_find_dialog_proc
    @edit_menu.add('command', label: 'Find / Replace...', accel: 'Ctrl+F', command: open_find_dialog_proc)

    edit_btn_cmd = proc {
      x = @edit_btn.winfo_rootx
      y = @edit_btn.winfo_rooty + @edit_btn.winfo_height
      @edit_menu.popup(x, y)
    }
    @callback_refs << edit_btn_cmd
    @edit_btn = Tk::Tile::Button.new(@menubar) {
      style 'Menubar.TButton'
      text "Edit"
      command edit_btn_cmd
    }
    @edit_btn.pack(side: 'left', padx: Theme::SPACING[:xs], pady: 2)

    @view_menu = TkMenu.new(@root, tearoff: 0, font: interface_font)

    zoom_in_proc = proc { zoom_in }
    @callback_refs << zoom_in_proc
    @view_menu.add('command', label: 'Zoom In', accel: 'Ctrl++', command: zoom_in_proc)

    zoom_out_proc = proc { zoom_out }
    @callback_refs << zoom_out_proc
    @view_menu.add('command', label: 'Zoom Out', accel: 'Ctrl+-', command: zoom_out_proc)

    reset_zoom_proc = proc { reset_zoom }
    @callback_refs << reset_zoom_proc
    @view_menu.add('command', label: 'Reset Zoom', accel: 'Ctrl+0', command: reset_zoom_proc)
    
    @view_menu.add('separator')

    settings_proc = proc { open_settings_dialog }
    @callback_refs << settings_proc
    @view_menu.add('command', label: 'Settings...', command: settings_proc)

    @view_menu.add('separator')

    goto_line_dialog_proc = proc { goto_line_dialog }
    @callback_refs << goto_line_dialog_proc
    @view_menu.add('command', label: 'Go to Line...', accel: 'Ctrl+G', command: goto_line_dialog_proc)

    view_btn_cmd = proc {
      x = @view_btn.winfo_rootx
      y = @view_btn.winfo_rooty + @view_btn.winfo_height
      @view_menu.popup(x, y)
    }
    @callback_refs << view_btn_cmd
    @view_btn = Tk::Tile::Button.new(@menubar) {
      style 'Menubar.TButton'
      text "View"
      command view_btn_cmd
    }
    @view_btn.pack(side: 'left', padx: Theme::SPACING[:xs], pady: 2)

    @theme_menu = TkMenu.new(@root, tearoff: 0, font: interface_font)

    sepia_theme_proc = proc { select_theme(:sepia) }
    @callback_refs << sepia_theme_proc
    @theme_menu.add('command', label: 'Sepia', command: sepia_theme_proc)

    dark_theme_proc = proc { select_theme(:dark) }
    @callback_refs << dark_theme_proc
    @theme_menu.add('command', label: 'Dark', command: dark_theme_proc)

    light_theme_proc = proc { select_theme(:light) }
    @callback_refs << light_theme_proc
    @theme_menu.add('command', label: 'Light', command: light_theme_proc)

    theme_btn_cmd = proc {
      x = @theme_btn.winfo_rootx
      y = @theme_btn.winfo_rooty + @theme_btn.winfo_height
      @theme_menu.popup(x, y)
    }
    @callback_refs << theme_btn_cmd
    @theme_btn = Tk::Tile::Button.new(@menubar) {
      style 'Menubar.TButton'
      text "Theme"
      command theme_btn_cmd
    }
    @theme_btn.pack(side: 'left', padx: Theme::SPACING[:xs], pady: 2)

    header_btn_cmd = proc { me.show_header_popup }
    @callback_refs << header_btn_cmd
    @header_btn = Tk::Tile::Button.new(@menubar) {
      style 'Menubar.TButton'
      text "Headings"
      command header_btn_cmd
    }
    @header_btn.pack(side: 'right', padx: Theme::SPACING[:sm], pady: 2)

    # Thin separator between menu bar and toolbar
    @bar_separator = Tk::Tile::Separator.new(@root) { orient 'horizontal' }
    @bar_separator.pack(fill: 'x')

    @toolbar = Tk::Tile::Frame.new(@root)
    @toolbar.style = 'Toolbar.TFrame'
    @toolbar.pack(fill: 'x')

    # Toolbar groups: emphasis | headings | undo/redo | read-only
    bold_btn_cmd = proc { me.insert_bold }
    @callback_refs << bold_btn_cmd
    @bold_btn = Tk::Tile::Button.new(@toolbar) { text "B"; width 0; style 'Bold.TButton'; command bold_btn_cmd }
    @bold_btn.pack(side: 'left', padx: 2, pady: 2)

    italic_btn_cmd = proc { me.insert_italic }
    @callback_refs << italic_btn_cmd
    @italic_btn = Tk::Tile::Button.new(@toolbar) { text "I"; width 0; style 'Italic.TButton'; command italic_btn_cmd }
    @italic_btn.pack(side: 'left', padx: 2, pady: 2)

    # separator between emphasis and headings
    Tk::Tile::Separator.new(@toolbar) { orient 'vertical' }.pack(side: 'left', fill: 'y', padx: 6, pady: 2)

    h1_btn_cmd = proc { me.insert_h1 }
    @callback_refs << h1_btn_cmd
    @h1_btn = Tk::Tile::Button.new(@toolbar) { text "H1"; width 0; style 'Format.TButton'; command h1_btn_cmd }
    @h1_btn.pack(side: 'left', padx: 1, pady: 2)

    h2_btn_cmd = proc { me.insert_h2 }
    @callback_refs << h2_btn_cmd
    @h2_btn = Tk::Tile::Button.new(@toolbar) { text "H2"; width 0; style 'Format.TButton'; command h2_btn_cmd }
    @h2_btn.pack(side: 'left', padx: 1, pady: 2)

    h3_btn_cmd = proc { me.insert_h3 }
    @callback_refs << h3_btn_cmd
    @h3_btn = Tk::Tile::Button.new(@toolbar) { text "H3"; width 0; style 'Format.TButton'; command h3_btn_cmd }
    @h3_btn.pack(side: 'left', padx: 1, pady: 2)

    Tk::Tile::Separator.new(@toolbar) { orient 'vertical' }.pack(side: 'left', fill: 'y', padx: 6, pady: 2)

    h4_btn_cmd = proc { me.insert_h4 }
    @callback_refs << h4_btn_cmd
    @h4_btn = Tk::Tile::Button.new(@toolbar) { text "H4"; width 0; style 'Format.TButton'; command h4_btn_cmd }
    @h4_btn.pack(side: 'left', padx: 1, pady: 2)

    h5_btn_cmd = proc { me.insert_h5 }
    @callback_refs << h5_btn_cmd
    @h5_btn = Tk::Tile::Button.new(@toolbar) { text "H5"; width 0; style 'Format.TButton'; command h5_btn_cmd }
    @h5_btn.pack(side: 'left', padx: 1, pady: 2)

    h6_btn_cmd = proc { me.insert_h6 }
    @callback_refs << h6_btn_cmd
    @h6_btn = Tk::Tile::Button.new(@toolbar) { text "H6"; width 0; style 'Format.TButton'; command h6_btn_cmd }
    @h6_btn.pack(side: 'left', padx: 1, pady: 2)

    Tk::Tile::Separator.new(@toolbar) { orient 'vertical' }.pack(side: 'left', fill: 'y', padx: 6, pady: 2)

    undo_btn_cmd = proc { @editor.undo_edit }
    @callback_refs << undo_btn_cmd
    @undo_btn = Tk::Tile::Button.new(@toolbar) { text "Undo"; style 'Toolbar.TButton'; command undo_btn_cmd }
    @undo_btn.pack(side: 'left', padx: 2, pady: 2)

    redo_btn_cmd = proc { @editor.redo_edit }
    @callback_refs << redo_btn_cmd
    @redo_btn = Tk::Tile::Button.new(@toolbar) { text "Redo"; style 'Toolbar.TButton'; command redo_btn_cmd }
    @redo_btn.pack(side: 'left', padx: 2, pady: 2)

    readonly_btn_cmd = proc { me.toggle_readonly }
    @callback_refs << readonly_btn_cmd
    @readonly_btn = Tk::Tile::Button.new(@toolbar) { 
      text "Read-Only"; 
      style 'Toolbar.TButton'; 
      command readonly_btn_cmd 
    }
    @readonly_btn.pack(side: 'right', padx: Theme::SPACING[:sm], pady: 2)

    # Single-document layout. Notebook kept out of the visible chrome so a
    # future multi-tab can reintroduce it without a fake single tab strip.
    @tab_frame = Tk::Tile::Frame.new(@root) { style 'Tab.TFrame' }
    @tab_frame.pack(fill: 'both', expand: true)

    @status_bar = Tk::Tile::Frame.new(@tab_frame) { style 'Status.TFrame' }
    @status_bar.pack(fill: 'x', side: 'bottom')

    @status_left = Tk::Tile::Label.new(@status_bar) { text "Words: 0"; style 'Status.TLabel' }
    @status_heading = Tk::Tile::Label.new(@status_bar) { text String.new; style 'Status.TLabel' }
    @status_center = Tk::Tile::Label.new(@status_bar) { style 'Status.TLabel'; anchor 'center' }
    @status_center.text = +@current_filename.to_s
    @status_right = Tk::Tile::Label.new(@status_bar) { text "Edit Mode"; style 'Status.TLabel' }

    @status_left.pack(side: 'left', padx: 12, pady: 4)
    @status_heading.pack(side: 'left', padx: 8, pady: 4)
    @status_center.pack(side: 'left', fill: 'x', expand: true, padx: 8, pady: 4)
    @status_right.pack(side: 'right', padx: 12, pady: 4)

    @editor = EditorPane.new(@tab_frame, self)
  end

  def update_status_left
    text_content = @editor.text.get('1.0', 'end - 1 char')
    words = text_content.split.size
    chars = text_content.length
    minutes = (words / 200.0).ceil
    time_str = minutes < 1 ? "< 1 min" : "#{minutes} min"
    warning = @backup_warning ? " | #{@backup_warning}" : ''
    @status_left.text = "Words: #{words} | Chars: #{chars} | Time: #{time_str}#{warning}"
  end

  def update_header_list
    @editor.highlighter.rebuild_headers_cache
    update_current_header
  end

  def show_header_popup
    close_header_popup

    headers = @editor.highlighter.get_headers
    c = Theme::THEMES[@current_theme]

    @header_popup = TkToplevel.new(@root) do
      overrideredirect true
      borderwidth 1
      relief 'solid'
      background c[:border]
    end

    @popup_list_frame = TkFrame.new(@header_popup) { background c[:editor_bg] }.pack(fill: 'both', expand: true)
    @header_popup_scroll = Tk::Tile::Scrollbar.new(@popup_list_frame).pack(side: 'right', fill: 'y')
    scroll = @header_popup_scroll

    visible_rows = [headers.size, 15].min
    visible_rows = 1 if visible_rows == 0

    header_scroll_set_proc = proc { |first, last| scroll.set(first, last) }
    @callback_refs << header_scroll_set_proc
    
    @popup_list = TkListbox.new(@popup_list_frame, {
      font: interface_font,
      height: visible_rows,
      width: 35,
      background: c[:editor_bg],
      foreground: c[:text_fg],
      selectbackground: c[:selection],
      selectforeground: c[:text_fg],
      borderwidth: 0,
      highlightthickness: 0,
      activestyle: 'none',
      yscrollcommand: header_scroll_set_proc
    })
    @popup_list.pack(side: 'left', fill: 'both', expand: true)
    
    list_yview_proc = proc { |*args| @popup_list.yview(*args) }
    @callback_refs << list_yview_proc
    scroll.command list_yview_proc

    if headers.empty?
      @popup_list.insert('end', 'No Headers Found')
      @popup_list.state = 'disabled'
    else
      current_header_line = @editor.highlighter.get_current_header_line
      headers.each_with_index do |h, idx|
        @popup_list.insert('end', h[:text])
        if h[:line] == current_header_line
          @popup_list.selection_set(idx)
          @popup_list.see(idx)
        end
      end
    end

    header_jump_proc = proc {
      sel_indices = @popup_list.curselection
      if sel_indices && !sel_indices.empty? && !headers.empty?
        sel_idx = sel_indices[0].to_i
        line_num = headers[sel_idx][:line]
        @editor.text.mark_set('insert', "#{line_num}.0")
        @editor.text.see("#{line_num}.0")
        @editor.text.focus
      end
      close_header_popup
    }
    @callback_refs << header_jump_proc

    @popup_list.bind('Return', header_jump_proc)
    @popup_list.bind('Double-Button-1', header_jump_proc)

    header_prefix_proc = proc { |ev| note_header_key(headers, ev) }
    @callback_refs << header_prefix_proc
    @popup_list.bind('KeyPress', header_prefix_proc)
    
    header_escape_proc1 = proc { close_header_popup }
    @callback_refs << header_escape_proc1
    @popup_list.bind('Escape', header_escape_proc1)
    
    header_escape_proc2 = proc { close_header_popup }
    @callback_refs << header_escape_proc2
    @header_popup.bind('Escape', header_escape_proc2)

    Tk.update_idletasks
    
    popup_w = @popup_list.winfo_reqwidth + 20
    popup_h = @popup_list.winfo_reqheight + 4

    screen_w = @root.winfo_screenwidth
    screen_h = @root.winfo_screenheight

    x = @header_btn.winfo_rootx
    y = @header_btn.winfo_rooty + @header_btn.winfo_height

    if x + popup_w > screen_w
      x = screen_w - popup_w - 10
    end
    
    if y + popup_h > screen_h
      y = screen_h - popup_h - 10
    end

    x = 10 if x < 10
    y = 10 if y < 10

    @header_popup.geometry("+#{x}+#{y}")

    @header_popup.deiconify
    @header_popup.raise
    @popup_list.focus
  end

  def dismiss_header_popup_at(x, y)
    return unless @header_popup && @header_popup.exist?

    left = @header_popup.winfo_rootx
    top = @header_popup.winfo_rooty
    right = left + @header_popup.winfo_width
    bottom = top + @header_popup.winfo_height
    return if x >= left && x <= right && y >= top && y <= bottom

    close_header_popup
  end

  def close_header_popup
    return unless @header_popup && @header_popup.exist?

    if @header_popup_scroll
      begin
        @header_popup_scroll.event_generate('ButtonRelease-1')
      rescue
      end
    end

    @header_popup.destroy
    @header_popup = nil
    @header_popup_scroll = nil
    @popup_list = nil
    @popup_list_frame = nil
    @header_prefix = ''
    @header_prefix_at = nil
  end

  # The list text is indented by heading level. The prefix matches the
  # heading words, not those spaces. No extra search field.
  def header_match_index(headers, prefix)
    needle = prefix.to_s.downcase
    return nil if needle.empty?

    headers.each_with_index do |header, idx|
      label = header[:text].to_s.sub(/\A\s+/, '').downcase
      return idx if label.start_with?(needle)
    end
    nil
  end

  # Tk names many letters (eacute, abreve, ecircumflexacute). The prefix
  # wants the character that was typed, which is %A, not that name. A name
  # is used only when the event has no printable character. A tone is the
  # tail of the name, so ecircumflexacute is ê plus an acute. Return,
  # Escape, and the arrows are left alone so their own bindings still run.
  HEADER_KEYSYM_SUFFIXES = [
    ['belowdot', "\u0323"],
    ['circumflex', "\u0302"],
    ['diaeresis', "\u0308"],
    ['cedilla', "\u0327"],
    ['acute', "\u0301"],
    ['grave', "\u0300"],
    ['tilde', "\u0303"],
    ['breve', "\u0306"],
    ['hook', "\u0309"],
    ['horn', "\u031b"],
    ['ring', "\u030a"]
  ].freeze

  HEADER_KEYSYM_LETTERS = {
    'a' => 'a', 'c' => 'c', 'd' => 'd', 'e' => 'e', 'i' => 'i',
    'n' => 'n', 'o' => 'o', 'u' => 'u', 'y' => 'y',
    'ae' => 'æ', 'dstroke' => 'đ', 'eth' => 'ð', 'oslash' => 'ø',
    'ssharp' => 'ß', 'thorn' => 'þ'
  }.freeze

  def header_keysym_char(name)
    folded = name.to_s.downcase
    return nil if folded.empty?

    HEADER_KEYSYM_SUFFIXES.each do |suffix, mark|
      next unless folded.end_with?(suffix) && folded.length > suffix.length

      base = header_keysym_char(folded[0...-suffix.length])
      next unless base&.length == 1

      composed = (base + mark).unicode_normalize(:nfc)
      return composed if composed.length == 1 && header_printable(composed)
    end

    header_printable(HEADER_KEYSYM_LETTERS[folded])
  end

  def header_printable(value)
    return nil unless value.is_a?(String)

    text = value.dup
    text.force_encoding(Encoding::UTF_8)
    return nil unless text.valid_encoding?
    return nil if text.empty? || text.length > 16

    text.each_char do |ch|
      ord = ch.ord
      return nil if ord < 32 || ord == 127
    end
    text
  end

  def header_key_text(event)
    keysym = event.respond_to?(:keysym) ? event.keysym.to_s : ''
    return :backspace if keysym == 'BackSpace'

    typed = header_printable(event.char) if event.respond_to?(:char)
    return typed if typed
    return ' ' if keysym == 'space'

    folded = keysym.downcase
    return folded if folded.length == 1 && header_printable(folded)

    header_keysym_char(folded)
  end

  def note_header_key(headers, event)
    char = header_key_text(event)
    return nil if char.nil?

    note_header_prefix(headers, char)
    'break'
  end

  def note_header_prefix(headers, key)
    now = Time.now
    if @header_prefix_at && now - @header_prefix_at > 1
      @header_prefix = ''
    end
    @header_prefix_at = now
    @header_prefix = @header_prefix.to_s
    @header_prefix = if key == :backspace
                       @header_prefix[0...-1].to_s
                     else
                       @header_prefix + key.to_s
                     end
    idx = header_match_index(headers, @header_prefix)
    return nil if idx.nil? || !@popup_list

    @popup_list.selection_clear(0, 'end')
    @popup_list.selection_set(idx)
    @popup_list.activate(idx) if @popup_list.respond_to?(:activate)
    @popup_list.see(idx)
    idx
  end

  def open_find_dialog
    begin
      if @find_dialog && @find_dialog.exist?
        @find_dialog.focus
        return
      end
    rescue TkCallbackBreak, RuntimeError
      @find_dialog = nil
    end
    @find_dialog = FindReplaceDialog.new(@root, @editor)
  end

  def insert_bold; @editor.insert_bold; end
  def insert_italic; @editor.insert_italic; end

  def insert_h1
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "# ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def insert_h2
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "## ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def insert_h3
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "### ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def insert_h4
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "#### ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def insert_h5
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "##### ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def insert_h6
    return unless editing_allowed?
    @editor.text.edit_separator
    @editor.text.insert('insert linestart', "###### ")
    line = @editor.text.index('insert').split('.')[0].to_i
    @editor.highlighter.parse_line(line)
    @editor.highlighter.rebuild_headers_cache
    @editor.text.edit_separator
    mark_modified
    update_current_header
    update_status_left
  end

  def toggle_readonly
    if editing_allowed?
      @editor.text.state = 'disabled'
      @readonly_btn.state = 'pressed' if @readonly_btn
      set_editing_controls(false)
    else
      enable_editing
    end
    update_current_header
  end

  def editing_allowed?
    return true unless @editor && @editor.text.respond_to?(:cget)

    @editor.text.cget('state').to_s != 'disabled'
  rescue StandardError
    true
  end

  def enable_editing
    @editor.text.state = 'normal' if @editor && @editor.text
    @readonly_btn.state = '!pressed' if @readonly_btn
    set_editing_controls(true)
  end

  def set_editing_controls(enabled)
    flag = enabled ? '!disabled' : 'disabled'
    [@bold_btn, @italic_btn, @h1_btn, @h2_btn, @h3_btn, @h4_btn, @h5_btn, @h6_btn, @undo_btn, @redo_btn].each do |btn|
      btn.state = flag if btn
    end
  end

  def rotate_backups
    return unless File.exist?(@backup_file)

    FileUtils.mv(@backup_file, "#{@backup_file}.bak", force: true)
    return unless @recovery_meta && File.exist?(@recovery_meta)

    FileUtils.mv(@recovery_meta, "#{@recovery_meta}.bak", force: true)
  end

  def confirm_discard_changes(action_label)
    return true unless @is_modified
    answer = Tk.messageBox(
      type: 'yesnocancel', icon: 'question', title: 'Unsaved Changes',
      message: "You have unsaved changes.\nSave before #{action_label}?"
    )
    case answer
    when 'yes'
      save_file
      return !@is_modified
    when 'no'
      return true
    else
      return false
    end
  end

  def new_file
    return unless confirm_discard_changes('creating a new document')
    enable_editing
    @editor.text.delete('1.0', 'end')
    @editor.reset_auto_close_tracking
    @editor.text.edit_reset
    @editor.text.tag_names.each do |tag|
      @editor.text.tag_remove(tag, '1.0', 'end')
    end
    @is_modified = false
    @saved_text = ''
    @current_filename = 'Untitled.md'
    @current_filepath = nil
    @status_center.text = @current_filename
    update_window_title
    @editor.highlighter.rebuild_headers_cache
    update_status_left
    update_current_header
  end

  def open_file
    return unless confirm_discard_changes('opening another file')

    filename = Tk.getOpenFile(filetypes: [["Markdown Files", ".md"], ["All Files", "*"]])
    return if filename.nil? || filename.empty?

    begin
      content = File.read(filename, encoding: 'UTF-8')
    rescue StandardError => e
      report_file_error('Error Opening File', 'open', filename, e)
      return
    end

    enable_editing
    @editor.text.delete('1.0', 'end')
    @editor.text.value = content
    @editor.reset_auto_close_tracking
    @editor.text.edit_reset
    @current_filepath = filename
    @current_filename = File.basename(filename)
    @is_modified = false
    @saved_text = @editor.text.get('1.0', 'end - 1 char')
    @status_center.text = @current_filename
    update_window_title
    update_status_left

    @editor.highlighter.parse_entire_document
    update_current_header
  end

  def open_recovery_file
    choices = recovery_choices
    if choices.empty?
      Tk.messageBox(type: 'ok', icon: 'info', title: 'No Recovery Data',
                    message: 'No crash recovery data was found.')
      return
    end

    chosen_file = choose_recovery_path(choices)
    return unless chosen_file
    return unless confirm_discard_changes('opening recovery backup')

    load_recovery_file(chosen_file)
  end

  def recovery_backup_paths
    return [] unless @backup_file && @recovery_meta

    [@backup_file, @recovery_meta, "#{@backup_file}.bak", "#{@recovery_meta}.bak"]
  end

  def delete_recovery_backups
    if @recovery_writer
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'This window is using the recovery files. They were not deleted.'
      )
      return false
    end

    if recovery_lock_blocked?
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'Another RubykNotte window is using the recovery files. They were not deleted.'
      )
      return false
    end

    present = recovery_backup_paths.select { |path| File.exist?(path) }
    if present.empty?
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'No crash recovery data was found.'
      )
      return false
    end

    names = present.map { |path| File.basename(path) }.join("\n")
    answer = Tk.messageBox(
      type: 'yesno', icon: 'question', title: 'Delete Recovery Backup?',
      message: "Delete these recovery files?\n\n#{names}"
    )
    return false unless answer == 'yes'

    if @recovery_writer
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'This window is using the recovery files. They were not deleted.'
      )
      return false
    end

    # Hold the lock across the delete. Checking and then unlocking would let
    # another window recreate the files before they are removed.
    io = lock_unowned_recovery
    unless io
      Tk.messageBox(
        type: 'ok', icon: 'info', title: 'Recovery',
        message: 'Another RubykNotte window is using the recovery files. They were not deleted.'
      )
      return false
    end

    begin
      present.each { |path| File.delete(path) if File.exist?(path) }
      true
    ensure
      begin
        io.flock(File::LOCK_UN)
      rescue SystemCallError
        nil
      end
      begin
        io.close
      rescue SystemCallError
        nil
      end
    end
  rescue SystemCallError => e
    report_file_error('Error Deleting Recovery', 'delete', present&.first || @backup_dir, e)
    false
  end

  # Lock the recovery file only when no live window owns it. Nil means refuse.
  # Does not write this process id, and does not release a lock this window
  # already holds.
  def lock_unowned_recovery
    return nil unless @recovery_lock

    io = nil
    locked = false
    dir = File.dirname(@recovery_lock)
    Dir.mkdir(dir) unless Dir.exist?(dir)
    io = File.open(@recovery_lock, File::RDWR | File::CREAT, 0644)
    locked = io.flock(File::LOCK_EX | File::LOCK_NB)
    unless locked
      io.close
      return nil
    end

    pid = Integer(io.read.to_s.strip) rescue 0
    if pid > 0 && pid != Process.pid && process_alive?(pid)
      io.flock(File::LOCK_UN)
      io.close
      return nil
    end

    io
  rescue SystemCallError
    begin
      io.flock(File::LOCK_UN) if locked && io
    rescue SystemCallError
      nil
    end
    begin
      io&.close
    rescue SystemCallError
      nil
    end
    nil
  end

  def choose_recovery_path(choices)
    return nil if choices.empty?
    return choices.first[:path] if choices.length == 1

    chosen = nil
    dialog = TkToplevel.new(@root)
    dialog.title = 'Open Recovery'
    dialog.transient(@root) if @root
    c = Theme::THEMES[@current_theme] || Theme::THEMES[:sepia]
    dialog.background(c[:window_bg])

    intro = Tk::Tile::Label.new(dialog)
    intro.text = 'Choose which recovery to open.'
    intro.pack(anchor: 'w', padx: 12, pady: 8)

    choices.each do |choice|
      row = Tk::Tile::Frame.new(dialog)
      row.pack(fill: 'x', padx: 12, pady: 4)
      label = Tk::Tile::Label.new(row)
      label.text = choice[:summary]
      label.configure(wraplength: 420, justify: 'left')
      label.pack(anchor: 'w')
      command = proc { chosen = choice[:path]; dialog.destroy }
      @callback_refs << command
      button = Tk::Tile::Button.new(row)
      button.text = choice[:label]
      button.command = command
      button.pack(anchor: 'w', pady: 2)
    end

    cancel = proc { dialog.destroy }
    @callback_refs << cancel
    cancel_button = Tk::Tile::Button.new(dialog)
    cancel_button.text = 'Cancel'
    cancel_button.command = cancel
    cancel_button.pack(pady: 8)
    dialog.protocol('WM_DELETE_WINDOW', cancel)
    dialog.grab
    dialog.wait_window
    chosen
  end

  def load_recovery_file(path)
    begin
      content = File.read(path, encoding: 'UTF-8')
    rescue SystemCallError, EncodingError => e
      report_file_error('Error Reading Backup', 'open', path, e)
      return false
    end

    meta = read_recovery_meta(path)

    enable_editing
    @editor.text.delete('1.0', 'end')
    @editor.text.value = content
    @editor.reset_auto_close_tracking
    @editor.text.edit_reset
    @editor.text.tag_names.each do |tag|
      @editor.text.tag_remove(tag, '1.0', 'end')
    end

    source = meta['path']
    if source.is_a?(String) && !source.strip.empty?
      @current_filepath = source
      @current_filename = File.basename(source)
    else
      @current_filepath = nil
      @current_filename = 'Untitled.md'
    end
    @is_modified = true
    @saved_text = nil
    @status_center.text = @current_filename
    update_window_title
    @editor.highlighter.parse_entire_document
    update_header_list
    update_status_left
    update_current_header
    true
  end

  def save_file(path = nil)
    path = @current_filepath if path.nil?
    if path.nil?
      save_as_file
      return
    end

    previous_path = @current_filepath
    content = @editor.text.get('1.0', 'end - 1 char')
    begin
      write_document_atomic(path, content)
    rescue StandardError => e
      report_file_error('Error Saving File', 'save', path, e)
      return
    end

    @saved_text = content
    @current_filepath = path
    @current_filename = File.basename(path)
    @is_modified = false
    @status_center.text = @current_filename
    update_window_title
    update_status_left
    note_backup_warning(nil)
    clear_current_recovery(previous_path)
  end

  def write_document_atomic(path, content)
    destination = File.exist?(path) ? File.realpath(path) : path
    tmp = File.join(File.dirname(destination), ".#{File.basename(destination)}.#{Process.pid}.tmp")
    mode = (File.stat(destination).mode & 0777) if File.exist?(destination)
    File.write(tmp, content, encoding: 'UTF-8')
    File.chmod(mode, tmp) if mode
    FileUtils.mv(tmp, destination)
  rescue StandardError
    File.delete(tmp) if tmp && File.exist?(tmp)
    raise
  end

  def save_as_file
    filename = Tk.getSaveFile(filetypes: [["Markdown Files", ".md"], ["All Files", "*"]])
    return if filename.nil? || filename.empty?

    if File.exist?(filename)
      answer = Tk.messageBox(type: 'yesno', icon: 'question', title: 'Overwrite File?',
                            message: "File '#{File.basename(filename)}' already exists. Overwrite?")
      return if answer != 'yes'
    end

    save_file(filename)
  end

  def apply_theme
    c = Theme::THEMES[@current_theme] || Theme::THEMES[:sepia]
    @current_theme = :sepia unless Theme::THEMES.key?(@current_theme)
    ui_font = interface_font

    @root.background(c[:window_bg])

    @editor.text.background(c[:editor_bg])
    @editor.text.foreground(c[:text_fg])
    @editor.text.configure(
      insertbackground: c[:text_fg],
      selectbackground: c[:selection],
      selectforeground: c[:text_fg],
      highlightbackground: c[:border],
      highlightcolor: c[:accent],
      highlightthickness: 2
    )

    Tk::Tile::Style.configure('.',
      background: c[:window_bg],
      foreground: c[:text_fg],
      bordercolor: c[:border],
      darkcolor: c[:border],
      lightcolor: c[:button_bg],
      troughcolor: c[:editor_bg],
      selectbackground: c[:selection],
      selectforeground: c[:text_fg]
    )
    Tk::Tile::Style.map('.',
      background: [:disabled, c[:button_bg], :active, c[:window_bg]],
      foreground: [:disabled, c[:muted_fg]],
      selectbackground: [:'!focus', c[:selection]],
      selectforeground: [:'!focus', c[:text_fg]]
    )

    Tk::Tile::Style.configure('TFrame', background: c[:window_bg])
    Tk::Tile::Style.configure('Menubar.TFrame', background: c[:window_bg])
    Tk::Tile::Style.configure('Toolbar.TFrame', background: c[:toolbar_bg])
    Tk::Tile::Style.configure('Status.TFrame', background: c[:status_bg])
    Tk::Tile::Style.configure('Tab.TFrame', background: c[:window_bg])

    control = "#{Theme::SPACING[:control_x]} #{Theme::SPACING[:control_y]}"
    Tk::Tile::Style.configure('TButton',
      font: ui_font,
      background: c[:button_bg],
      foreground: c[:text_fg],
      bordercolor: c[:border],
      lightcolor: c[:button_bg],
      darkcolor: c[:border],
      borderwidth: 1,
      relief: 'solid',
      focusthickness: 1,
      focuscolor: c[:accent],
      padding: control
    )
    Tk::Tile::Style.map('TButton',
      background: [:disabled, c[:button_bg], :pressed, c[:button_pressed], :active, c[:button_hover]],
      bordercolor: [:disabled, c[:border], :focus, c[:accent], :pressed, c[:button_pressed], :active, c[:border]],
      lightcolor: [:focus, c[:accent], :pressed, c[:button_pressed]],
      darkcolor: [:focus, c[:accent], :pressed, c[:button_pressed]],
      foreground: [:disabled, c[:muted_fg], :active, c[:text_fg]]
    )

    button_face = {
      font: ui_font,
      background: c[:button_bg],
      foreground: c[:text_fg],
      bordercolor: c[:border],
      lightcolor: c[:button_bg],
      darkcolor: c[:border],
      borderwidth: 1,
      relief: 'solid',
      focusthickness: 1,
      focuscolor: c[:accent]
    }
    Tk::Tile::Style.configure('Toolbar.TButton', **button_face, padding: control)
    Tk::Tile::Style.configure('Format.TButton', **button_face, padding: control, width: 0)
    Tk::Tile::Style.configure('Bold.TButton', **button_face, font: [ui_font[0], ui_font[1], 'bold'], padding: control, width: 0)
    Tk::Tile::Style.configure('Italic.TButton', **button_face, font: [ui_font[0], ui_font[1], 'italic'], padding: control, width: 0)
    toolbar_button_map = {
      background: [:disabled, c[:toolbar_bg], :pressed, c[:button_pressed], :active, c[:button_hover]],
      bordercolor: [:disabled, c[:border], :focus, c[:accent], :pressed, c[:button_pressed], :active, c[:border]],
      lightcolor: [:focus, c[:accent], :pressed, c[:button_pressed]],
      darkcolor: [:focus, c[:accent], :pressed, c[:button_pressed]],
      foreground: [:disabled, c[:muted_fg], :active, c[:text_fg]]
    }
    Tk::Tile::Style.map('Toolbar.TButton', **toolbar_button_map)
    Tk::Tile::Style.map('Format.TButton', **toolbar_button_map)
    Tk::Tile::Style.map('Bold.TButton', **toolbar_button_map)
    Tk::Tile::Style.map('Italic.TButton', **toolbar_button_map)

    Tk::Tile::Style.configure('Menubar.TButton',
      font: ui_font,
      background: c[:window_bg],
      foreground: c[:text_fg],
      bordercolor: c[:window_bg],
      lightcolor: c[:window_bg],
      darkcolor: c[:window_bg],
      borderwidth: 1,
      relief: 'flat',
      focusthickness: 1,
      focuscolor: c[:accent],
      padding: "#{Theme::SPACING[:menu_x]} #{Theme::SPACING[:menu_y]}"
    )
    Tk::Tile::Style.map('Menubar.TButton',
      background: [:active, c[:menu_hover], :pressed, c[:button_pressed]],
      bordercolor: [:focus, c[:accent], :active, c[:menu_hover], :pressed, c[:button_pressed]],
      lightcolor: [:focus, c[:accent], :active, c[:menu_hover], :pressed, c[:button_pressed]],
      darkcolor: [:focus, c[:accent], :active, c[:menu_hover], :pressed, c[:button_pressed]],
      foreground: [:disabled, c[:muted_fg], :active, c[:text_fg]]
    )

    Tk::Tile::Style.configure('TLabel', font: ui_font, background: c[:window_bg], foreground: c[:text_fg])
    Tk::Tile::Style.configure('Status.TLabel', font: ui_font, background: c[:status_bg], foreground: c[:muted_fg])
    Tk::Tile::Style.configure('Toolbar.TLabel', font: ui_font, background: c[:toolbar_bg], foreground: c[:text_fg])

    style_input_widgets(c, ui_font)

    Tk::Tile::Style.configure('TNotebook', background: c[:window_bg], borderwidth: 0)
    Tk::Tile::Style.configure('TNotebook.Tab', font: ui_font, padding: "#{Theme::SPACING[:lg]} #{Theme::SPACING[:sm]}", background: c[:toolbar_bg], foreground: c[:muted_fg], borderwidth: 0)
    Tk::Tile::Style.map('TNotebook.Tab',
      background: [:selected, c[:editor_bg]],
      foreground: [:selected, c[:text_fg]]
    )

    Tk::Tile::Style.configure('TSeparator', background: c[:border])

    Tk::Tile::Style.configure('TScrollbar',
      background: c[:button_bg],
      troughcolor: c[:editor_bg],
      bordercolor: c[:border],
      lightcolor: c[:button_bg],
      darkcolor: c[:border],
      arrowcolor: c[:muted_fg],
      borderwidth: 0
    )
    Tk::Tile::Style.map('TScrollbar', background: [:active, c[:button_hover]])

    [@file_menu, @edit_menu, @view_menu, @theme_menu].each do |menu|
      menu.configure(
        background: c[:toolbar_bg],
        foreground: c[:text_fg],
        activebackground: c[:menu_hover],
        activeforeground: c[:text_fg],
        disabledforeground: c[:muted_fg],
        borderwidth: 1,
        relief: 'solid',
        activeborderwidth: 0,
        font: ui_font
      )
    end

    @popup_list.configure(font: ui_font) if @popup_list

    @editor.highlighter.apply_theme(c)
  end

  # Entries, radios, and the font list are ttk. Their clam defaults are a
  # gray frame and a white field, which fights Sepia and Dark. There is no
  # ttk toplevel, so the window itself stays a Tk toplevel painted to match.
  def style_input_widgets(colors, ui_font)
    Tk::Tile::Style.configure(
      'TEntry',
      font: ui_font,
      padding: "#{Theme::SPACING[:field_x]} #{Theme::SPACING[:field_y]}",
      foreground: colors[:text_fg],
      fieldbackground: colors[:editor_bg],
      insertcolor: colors[:text_fg],
      bordercolor: colors[:border],
      lightcolor: colors[:border],
      darkcolor: colors[:border]
    )
    Tk::Tile::Style.map(
      'TEntry',
      foreground: [:disabled, colors[:muted_fg]],
      fieldbackground: [:disabled, colors[:button_bg]],
      bordercolor: [:focus, colors[:accent]],
      lightcolor: [:focus, colors[:accent]],
      darkcolor: [:focus, colors[:accent]]
    )

    Tk::Tile::Style.configure(
      'TCombobox',
      font: ui_font,
      padding: "#{Theme::SPACING[:field_x]} #{Theme::SPACING[:field_y]}",
      foreground: colors[:text_fg],
      fieldbackground: colors[:editor_bg],
      background: colors[:button_bg],
      arrowcolor: colors[:text_fg],
      insertcolor: colors[:text_fg],
      bordercolor: colors[:border],
      lightcolor: colors[:border],
      darkcolor: colors[:border]
    )
    Tk::Tile::Style.map(
      'TCombobox',
      foreground: [:readonly, colors[:text_fg], :disabled, colors[:muted_fg]],
      fieldbackground: [:readonly, colors[:editor_bg], :disabled, colors[:button_bg]],
      background: [:active, colors[:button_hover], :pressed, colors[:button_pressed]],
      arrowcolor: [:disabled, colors[:muted_fg]],
      bordercolor: [:focus, colors[:accent]],
      lightcolor: [:focus, colors[:accent]],
      darkcolor: [:focus, colors[:accent]]
    )
    Tk::Tile::Style.configure(
      'ComboboxPopdownFrame',
      background: colors[:editor_bg],
      bordercolor: colors[:border],
      lightcolor: colors[:border],
      darkcolor: colors[:border]
    )

    mark = {
      font: ui_font,
      padding: "#{Theme::SPACING[:xs]} #{Theme::SPACING[:control_y]}",
      background: colors[:window_bg],
      foreground: colors[:text_fg],
      indicatorbackground: colors[:editor_bg],
      bordercolor: colors[:muted_fg],
      lightcolor: colors[:editor_bg],
      darkcolor: colors[:muted_fg]
    }
    mark_map = {
      background: [:active, colors[:window_bg], :disabled, colors[:window_bg]],
      foreground: [:disabled, colors[:muted_fg]],
      indicatorbackground: [
        :disabled, colors[:button_bg],
        :pressed, colors[:button_pressed],
        :selected, colors[:accent],
        :alternate, colors[:accent]
      ]
    }
    Tk::Tile::Style.configure('TRadiobutton', **mark)
    Tk::Tile::Style.map('TRadiobutton', **mark_map)
    Tk::Tile::Style.configure('TCheckbutton', **mark)
    Tk::Tile::Style.map('TCheckbutton', **mark_map)

    style_combobox_popdown(colors, ui_font)
  end

  def style_combobox_popdown(colors, ui_font)
    return unless defined?(TkOption) && TkOption.respond_to?(:add)

    {
      'background' => colors[:editor_bg],
      'foreground' => colors[:text_fg],
      'selectBackground' => colors[:selection],
      'selectForeground' => colors[:text_fg],
      'font' => "{#{ui_font[0]}} #{ui_font[1]}"
    }.each do |option, value|
      TkOption.add("*TCombobox*Listbox.#{option}", value)
    end
  end

  def apply_font_settings
    family = @font_family.to_s
    family = Theme::FONTS[:editor][0] if family.empty?
    @editor.text.configure(
      font: [family, @base_font_size],
      spacing1: @line_spacing, spacing2: @line_spacing, spacing3: @line_spacing,
      padx: @text_padding_x, pady: @text_padding_y
    )
    @editor.highlighter.apply_font_settings(@base_font_size, family)
  end

  def update_current_header
    header_text = @editor.highlighter.get_current_header_text
    mode_text = @editor.text.cget('state') == 'normal' ? "Edit" : "Read-Only"
    @status_right.text = mode_text

    if header_text
      display_text = header_text.length > 40 ? header_text[0..37] + "..." : header_text
      @status_heading.text = display_text
    else
      @status_heading.text = String.new
    end
    # Headings button always says what it does
    @header_btn.text = "Headings" if @header_btn
  end

  def interface_font
    family = Theme::FONTS[:ui][0]
    size = @ui_font_size || UserSettings::DEFAULTS[:ui_font_size]
    [family, size]
  end

  def appearance
    {
      theme: @current_theme,
      font_family: @font_family,
      font_size: @base_font_size,
      ui_font_size: @ui_font_size || UserSettings::DEFAULTS[:ui_font_size],
      line_spacing: @line_spacing,
      text_padding_x: @text_padding_x,
      text_padding_y: @text_padding_y
    }
  end

  def font_family
    @font_family
  end

  def normalize_appearance(changes)
    current = {
      theme: @current_theme || UserSettings::DEFAULTS[:theme],
      font_family: @font_family || UserSettings::DEFAULTS[:font_family],
      font_size: @base_font_size || UserSettings::DEFAULTS[:font_size],
      ui_font_size: @ui_font_size || UserSettings::DEFAULTS[:ui_font_size],
      line_spacing: @line_spacing || UserSettings::DEFAULTS[:line_spacing],
      text_padding_x: @text_padding_x || UserSettings::DEFAULTS[:text_padding_x],
      text_padding_y: @text_padding_y || UserSettings::DEFAULTS[:text_padding_y]
    }
    changes.each { |key, value| current[key.to_sym] = value }

    probe = UserSettings.allocate
    probe.instance_variable_set(:@values, UserSettings::DEFAULTS.dup)
    probe.replace(current).to_h
  end

  def apply_appearance(changes)
    values = normalize_appearance(changes)
    theme_changed = values[:theme] != @current_theme
    ui_changed = values[:ui_font_size] != (@ui_font_size || UserSettings::DEFAULTS[:ui_font_size])
    layout_changed = values[:font_family] != @font_family ||
                     values[:font_size] != @base_font_size ||
                     values[:line_spacing] != @line_spacing ||
                     values[:text_padding_x] != @text_padding_x ||
                     values[:text_padding_y] != @text_padding_y

    @current_theme = values[:theme]
    @font_family = values[:font_family]
    @base_font_size = values[:font_size]
    @ui_font_size = values[:ui_font_size]
    @line_spacing = values[:line_spacing]
    @text_padding_x = values[:text_padding_x]
    @text_padding_y = values[:text_padding_y]

    apply_theme if theme_changed || ui_changed
    apply_font_settings if layout_changed
    refresh_interface_font if ui_changed
    persist_settings
    values
  end

  # A whole number is applied and clamped. Anything else leaves the setting
  # alone and tells the caller to put the old number back.
  def apply_setting_number(key, text)
    range = UserSettings::LIMITS[key]
    current = appearance[key]
    return [:invalid, current] unless range

    status, number = UserSettings.whole_number(text, range.min, range.max)
    return [:invalid, current] if status == :invalid

    apply_appearance(key => number)
    [:applied, appearance[key]]
  end

  def open_settings_dialog
    begin
      if @settings_dialog && @settings_dialog.exist?
        @settings_dialog.focus
        return
      end
    rescue TkCallbackBreak, RuntimeError
      @settings_dialog = nil
    end

    @settings_dialog = SettingsDialog.new(@root, self)
  end

  def select_theme(name)
    @current_theme = name
    apply_theme
    persist_settings
  end

  def persist_settings
    return false unless @settings

    @settings.replace(
      theme: @current_theme,
      font_family: @font_family,
      font_size: @base_font_size,
      ui_font_size: @ui_font_size || UserSettings::DEFAULTS[:ui_font_size],
      line_spacing: @line_spacing,
      text_padding_x: @text_padding_x,
      text_padding_y: @text_padding_y
    )
    if @settings.save
      @settings_save_reported = false
      true
    else
      report_settings_save_failure
      false
    end
  rescue StandardError
    report_settings_save_failure
    false
  end

  def refresh_interface_font
    dialog = @settings_dialog
    return unless dialog.respond_to?(:refresh_fonts)
    return unless dialog.respond_to?(:exist?) && dialog.exist?

    dialog.refresh_fonts
  rescue StandardError
    nil
  end

  def report_settings_save_failure
    return if @settings_save_reported

    @settings_save_reported = true
    return unless defined?(Tk) && Tk.respond_to?(:messageBox)

    message = +'The change is on screen, but the settings file could not be written. It will not be there after a restart.'
    options = { type: 'ok', icon: 'warning', title: 'Settings Not Saved', message: message }
    parent = settings_dialog_window
    options[:parent] = parent if parent
    Tk.messageBox(**options)
  rescue StandardError
    nil
  end

  def settings_dialog_window
    return unless @settings_dialog.respond_to?(:toplevel)

    window = @settings_dialog.toplevel
    window if window.respond_to?(:exist?) && window.exist?
  rescue StandardError
    nil
  end

  def zoom_in
    @base_font_size = [24, @base_font_size + 1].min
    apply_font_settings
    persist_settings
  end

  def zoom_out
    @base_font_size = [8, @base_font_size - 1].max
    apply_font_settings
    persist_settings
  end

  def reset_zoom
    @base_font_size = 12
    apply_font_settings
    persist_settings
  end

  def goto_line_dialog
    begin
      if @goto_dialog && @goto_dialog.exist?
        @goto_dialog.focus
        return
      end
    rescue TkCallbackBreak, RuntimeError
      @goto_dialog = nil
    end

    @goto_dialog = TkToplevel.new(@root) { title "Go to Line" }
    @goto_dialog.transient(@root)
    # content sizes itself
    @goto_dialog.grab_set
    c = Theme::THEMES[@current_theme] || Theme::THEMES[:sepia]
    @goto_dialog.background(c[:window_bg])

    @goto_label = Tk::Tile::Label.new(@goto_dialog) { text "Enter line number:" }
    @goto_label.pack(pady: 10)
    @goto_entry = Tk::Tile::Entry.new(@goto_dialog) { width 20 }
    @goto_entry.pack(pady: 5)
    @goto_entry.focus

    goto_jump_proc = proc {
      begin
        line_num = Integer(@goto_entry.value)
        total_lines = @editor.text.index('end').split('.')[0].to_i - 1

        if line_num < 1
          Tk.messageBox(type: 'ok', icon: 'error', title: 'Invalid Line', message: 'Line number must be at least 1')
          @goto_entry.focus
          next
        end

        if line_num > total_lines
          Tk.messageBox(type: 'ok', icon: 'error', title: 'Invalid Line', message: "Line number must be at most #{total_lines}")
          @goto_entry.focus
          next
        end

        @editor.text.mark_set('insert', "#{line_num}.0")
        @editor.text.see("#{line_num}.0")
        @editor.text.focus
        @goto_dialog.destroy
      rescue ArgumentError
        Tk.messageBox(type: 'ok', icon: 'error', title: 'Invalid Input', message: 'Please enter a valid number')
        @goto_entry.focus
      end
    }
    @callback_refs << goto_jump_proc

    @goto_entry.bind('Return', goto_jump_proc)
    @goto_btn = Tk::Tile::Button.new(@goto_dialog) { text "Go"; command goto_jump_proc }
    @goto_btn.pack(pady: 5)

    goto_escape_proc = proc { @goto_dialog.destroy }
    @callback_refs << goto_escape_proc
    @goto_dialog.bind('Escape', goto_escape_proc)
    @goto_dialog.protocol('WM_DELETE_WINDOW', goto_escape_proc)
  end

  def change_spacing(amount)
    @line_spacing = [[0, @line_spacing + amount].max, 40].min
    apply_font_settings
    persist_settings
  end

  def change_text_padding(amount)
    @text_padding_x = [[2, @text_padding_x + amount].max, 100].min
    @text_padding_y = [[2, @text_padding_y + amount].max, 100].min
    apply_font_settings
    persist_settings
  end

  def quit_app
    if @is_modified
      answer = Tk.messageBox(type: 'yesnocancel', icon: 'question', title: 'Unsaved Changes', message: 'You have unsaved changes. Do you want to save before quitting?')
      if answer == 'yes'
        save_file
        if @is_modified
          return
        end
      elsif answer == 'cancel'
        return
      end
    end

    Tk.after_cancel(@backup_check_timer) if @backup_check_timer
    @editor.cancel_timers if @editor
    persist_settings
    release_recovery_lock

    @root.destroy
  end

  def emergency_save!
    return unless @editor && @editor.text
    return unless @is_modified
    content = @editor.text.get('1.0', 'end - 1 char')
    write_backup_atomic(content)
  end

  def run
    Tk.mainloop
  end
end
