# frozen_string_literal: true

module Theme
  # Still read by the modules that have not moved these values
  # onto themselves yet.
  SPACING = {
    xs: 2, sm: 6, md: 8, lg: 12, xl: 16,
    editor_x: 25, editor_y: 20,
    control_x: 8, control_y: 4,
    menu_x: 8, menu_y: 4,
    field_x: 6, field_y: 4
  }

  # ui size here is only the default. The live size is UserSettings :ui_font_size.
  # The editor size is the document, and zoom does not change the interface.
  FONTS = {
    ui: ['Noto Sans', 11],
    editor: ['Noto Sans', 12]
  }

  THEMES = {
    sepia: {
      window_bg: '#F4E6CF', toolbar_bg: '#EAD9BC', status_bg: '#EAD9BC',
      editor_bg: '#FBF4E6', text_fg: '#3C2A1C', muted_fg: '#7D6A55',
      border: '#D2C0A4', button_bg: '#E6D4B6', button_hover: '#D9C4A0',
      button_pressed: '#CDB58C', accent: '#B56E38', selection: '#E8C992',
      menu_hover: '#D9C4A0', md_symbol: '#A08B70',
      code_bg: '#EFE0C6', code_fg: '#9A5528',
      blockquote_fg: '#7D6A55', hr_color: '#C4B094',
      strike_fg: '#A08B74'
    },
    dark: {
      window_bg: '#2C241C', toolbar_bg: '#241E18', status_bg: '#241E18',
      editor_bg: '#322920', text_fg: '#F0E2D0', muted_fg: '#B5A48E',
      border: '#4E4338', button_bg: '#3C322A', button_hover: '#4A3E34',
      button_pressed: '#564838', accent: '#E0A56A', selection: '#6A5138',
      menu_hover: '#4A3E34', md_symbol: '#8C7A64',
      code_bg: '#3E342C', code_fg: '#E8A878',
      blockquote_fg: '#B5A48E', hr_color: '#8C7A64',
      strike_fg: '#8A7864'
    },
    light: {
      window_bg: '#F7F1E7', toolbar_bg: '#EFE6D6', status_bg: '#EFE6D6',
      editor_bg: '#FFFBF4', text_fg: '#2E261F', muted_fg: '#7A6E62',
      border: '#E2D5C4', button_bg: '#E9DFD0', button_hover: '#DDD0BC',
      button_pressed: '#D0C1A8', accent: '#C17A45', selection: '#F0D9B0',
      menu_hover: '#DDD0BC', md_symbol: '#A89884',
      code_bg: '#F4EBDD', code_fg: '#9A4E32',
      blockquote_fg: '#7A6E62', hr_color: '#CDBFA8',
      strike_fg: '#A89888'
    }
  }
end
