# frozen_string_literal: true

# One window for appearance. Not a document tab. A whole number is clamped
# and saved as it is made. Other text is put back and reported.
class SettingsDialog
  def initialize(root, app)
    @root = root
    @app = app
    @callback_refs = []
    @syncing = false
    @reporting = false

    @dialog = TkToplevel.new(@root) { title 'Settings' }
    @dialog.transient(@root)
    @dialog.resizable(false, false)
    @dialog.configure(borderwidth: 0, highlightthickness: 0)
    @syncing = true

    build
    paint
    sync_from_app
    @syncing = false

    close_proc = proc { @dialog.destroy }
    @callback_refs << close_proc
    @dialog.protocol('WM_DELETE_WINDOW', close_proc)
    @dialog.bind('Escape', close_proc)
    @dialog.grab_set
    @dialog.focus
  end

  def exist?
    @dialog && @dialog.exist?
  end

  def focus
    @dialog.focus
  end

  def toplevel
    @dialog
  end

  private

  def build
    content = Tk::Tile::Frame.new(@dialog)
    content.pack(fill: 'both', expand: true, padx: 18, pady: 16)

    heading = Tk::Tile::Label.new(content) {
      text +'Appearance'
      font Theme::FONTS[:ui]
    }
    heading.grid(row: 0, column: 0, columnspan: 2, sticky: 'w', pady: [0, 12])

    add_label(content, 'Theme', 1)
    theme_row = Tk::Tile::Frame.new(content)
    theme_row.grid(row: 1, column: 1, sticky: 'w', pady: 4)
    @theme = TkVariable.new('sepia')
    theme_var = @theme
    theme_command = proc { commit_theme }
    @callback_refs << theme_command
    [['Sepia', 'sepia'], ['Dark', 'dark'], ['Light', 'light']].each do |label, value|
      theme_label = label.dup
      theme_value = value.dup
      Tk::Tile::RadioButton.new(theme_row) {
        text theme_label
        value theme_value
        variable theme_var
        command theme_command
        font Theme::FONTS[:ui]
      }.pack(side: 'left', padx: [0, 12])
    end

    add_label(content, 'Font', 2)
    @family = Tk::Tile::Combobox.new(content) {
      width 28
      font Theme::FONTS[:ui]
    }
    @family.state('readonly')
    @family.values = font_names
    @family.grid(row: 2, column: 1, sticky: 'w', pady: 4)
    family_command = proc { commit_family }
    @callback_refs << family_command
    @family.bind('<<ComboboxSelected>>', family_command)

    @size = add_number(content, 'Size', 3)
    @spacing = add_number(content, 'Line spacing', 4)
    @pad_x = add_number(content, 'Horizontal padding', 5)
    @pad_y = add_number(content, 'Vertical padding', 6)

    close_command = proc { @dialog.destroy }
    @callback_refs << close_command
    close_button = Tk::Tile::Button.new(content) {
      text +'Close'
      command close_command
      font Theme::FONTS[:ui]
    }
    close_button.grid(row: 7, column: 0, columnspan: 2, sticky: 'e', pady: [16, 0])
  end

  def add_label(parent, caption, row)
    shown = caption.dup
    label = Tk::Tile::Label.new(parent) {
      text shown
      font Theme::FONTS[:ui]
    }
    label.grid(row: row, column: 0, sticky: 'w', padx: [0, 16], pady: 4)
    label
  end

  def add_number(parent, text, row)
    add_label(parent, text, row)
    entry = Tk::Tile::Entry.new(parent) {
      width 8
      font Theme::FONTS[:ui]
    }
    entry.grid(row: row, column: 1, sticky: 'w', pady: 4)
    command = proc { commit_number(entry) }
    @callback_refs << command
    entry.bind('Return', command)
    entry.bind('FocusOut', command)
    entry
  end

  def font_names
    names = Array(TkFont.families).map { |name| name.to_s.strip }.reject(&:empty?)
    names = ['Noto Sans'] if names.empty?
    current = @app.font_family.to_s
    names << current unless current.empty? || names.include?(current)
    names.uniq.sort_by(&:downcase)
  rescue StandardError
    ['Noto Sans']
  end

  def paint
    colors = Theme::THEMES[@app.current_theme] || Theme::THEMES[:sepia]
    @dialog.background(colors[:window_bg])
  end

  def sync_from_app
    values = @app.appearance
    @theme.value = values[:theme].to_s
    @family.set(values[:font_family].to_s)
    @size.value = values[:font_size].to_s
    @spacing.value = values[:line_spacing].to_s
    @pad_x.value = values[:text_padding_x].to_s
    @pad_y.value = values[:text_padding_y].to_s
  end

  def commit_theme
    return if @syncing

    @app.apply_appearance(theme: @theme.value)
    paint
  end

  def commit_family
    return if @syncing

    @app.apply_appearance(font_family: @family.get)
  end

  def commit_number(entry)
    return if @syncing || @reporting

    key = {
      @size => :font_size,
      @spacing => :line_spacing,
      @pad_x => :text_padding_x,
      @pad_y => :text_padding_y
    }[entry]
    return unless key
    return if entry.get.to_s.strip == @app.appearance[key].to_s

    status, shown = @app.apply_setting_number(key, entry.get)
    @syncing = true
    entry.value = shown.to_s
    @syncing = false
    return unless status == :invalid

    label = {
      font_size: 'Size',
      line_spacing: 'Line spacing',
      text_padding_x: 'Horizontal padding',
      text_padding_y: 'Vertical padding'
    }[key]
    range = UserSettings::LIMITS[key]
    @reporting = true
    Tk.messageBox(
      parent: @dialog,
      type: 'ok',
      icon: 'error',
      title: 'Invalid Number',
      message: +"#{label} must be a whole number from #{range.min} to #{range.max}."
    )
    @reporting = false
    entry.focus
  rescue StandardError
    @reporting = false
    @syncing = false
  end
end
