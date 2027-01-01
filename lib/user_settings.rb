# frozen_string_literal: true

# Tiny JSON preferences file. Invalid or missing files fall back to defaults
# so a corrupt settings.json can never keep the editor from starting.
class UserSettings
  DEFAULTS = {
    theme: :sepia,
    font_family: 'Noto Sans',
    font_size: 12,
    ui_font_size: 11,
    line_spacing: 4,
    text_padding_x: 25,
    text_padding_y: 20
  }.freeze

  LIMITS = {
    font_size: 8..24,
    ui_font_size: 9..14,
    line_spacing: 0..40,
    text_padding_x: 2..100,
    text_padding_y: 2..100
  }.freeze

  # :ok and :clamped carry the number that should be stored.
  # :invalid means the text was not a whole number.
  def self.whole_number(value, min, max)
    text = value.to_s.strip
    return [:invalid, nil] unless text.match?(/\A[+-]?\d+\z/)

    number = Integer(text, 10)
    stored = [[number, min].max, max].min
    [stored == number ? :ok : :clamped, stored]
  rescue ArgumentError, TypeError, RangeError
    [:invalid, nil]
  end

  def self.default_path
    File.join(Dir.home, '.markdown_editor_backups', 'settings.json')
  end

  attr_reader :path

  def initialize(path = nil)
    @path = path || self.class.default_path
    @values = DEFAULTS.dup
    load_from_disk
  end

  def [](key)
    @values[key]
  end

  def to_h
    @values.dup
  end

  def replace(attrs)
    attrs.each do |key, value|
      key = key.to_sym
      next unless DEFAULTS.key?(key)
      @values[key] = normalize(key, value)
    end
    self
  end

  def save
    FileUtils.mkdir_p(File.dirname(@path))
    tmp_path = "#{@path}.tmp.#{Process.pid}"
    File.write(tmp_path, JSON.pretty_generate(serializable), encoding: 'UTF-8')
    FileUtils.mv(tmp_path, @path, force: true)
    true
  rescue SystemCallError, JSON::GeneratorError
    false
  ensure
    File.delete(tmp_path) if defined?(tmp_path) && tmp_path && File.exist?(tmp_path)
  end

  private

  def load_from_disk
    return unless File.file?(@path)

    raw = JSON.parse(File.read(@path, encoding: 'UTF-8'))
    return unless raw.is_a?(Hash)

    replace(raw)
  rescue JSON::ParserError, SystemCallError, EncodingError, RangeError
    @values = DEFAULTS.dup
  end

  def normalize(key, value)
    case key
    when :theme
      name = value.to_s.to_sym
      Theme::THEMES.key?(name) ? name : DEFAULTS[:theme]
    when :font_family
      clean_font_family(value)
    when :font_size, :ui_font_size, :line_spacing, :text_padding_x, :text_padding_y
      range = LIMITS[key]
      clamp_int(value, range.min, range.max, DEFAULTS[key])
    else
      value
    end
  end

  def clamp_int(value, min, max, fallback)
    return fallback if value.is_a?(Numeric) && !value.finite?

    n = Integer(value)
    [[n, min].max, max].min
  rescue ArgumentError, TypeError, RangeError
    fallback
  end

  def clean_font_family(value)
    text = value.is_a?(String) ? value.dup : value.to_s.dup
    text.force_encoding(Encoding::UTF_8)
    return DEFAULTS[:font_family] unless text.valid_encoding?

    text = text.strip
    return DEFAULTS[:font_family] if text.empty? || text.length > 80
    return DEFAULTS[:font_family] if text.match?(/[[:cntrl:]]/)

    text
  rescue ArgumentError, TypeError, RangeError, EncodingError
    DEFAULTS[:font_family]
  end

  def serializable
    {
      'theme' => @values[:theme].to_s,
      'font_family' => @values[:font_family].to_s,
      'font_size' => @values[:font_size],
      'ui_font_size' => @values[:ui_font_size],
      'line_spacing' => @values[:line_spacing],
      'text_padding_x' => @values[:text_padding_x],
      'text_padding_y' => @values[:text_padding_y]
    }
  end
end
