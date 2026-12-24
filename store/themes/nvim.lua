-- Written by {{name}}. Use it with: colorscheme {{name_file}}
vim.cmd("highlight clear")
vim.o.background = "{{mode}}"
vim.g.colors_name = "{{name_file}}"
for group, look in pairs({
  Normal = { fg = "{{colors.on_surface.default.hex}}", bg = "{{colors.surface.default.hex}}" },
  NormalFloat = { fg = "{{colors.on_surface.default.hex}}", bg = "{{colors.surface_container.default.hex}}" },
  CursorLine = { bg = "{{colors.surface_container_low.default.hex}}" },
  CursorColumn = { bg = "{{colors.surface_container_low.default.hex}}" },
  LineNr = { fg = "{{colors.outline.default.hex}}" },
  CursorLineNr = { fg = "{{colors.primary.default.hex}}" },
  Visual = { fg = "{{colors.on_primary_container.default.hex}}", bg = "{{colors.primary_container.default.hex}}" },
  Search = { fg = "{{colors.on_primary_container.default.hex}}", bg = "{{colors.primary_container.default.hex}}" },
  IncSearch = { fg = "{{colors.on_primary.default.hex}}", bg = "{{colors.primary.default.hex}}" },
  Pmenu = { fg = "{{colors.on_surface.default.hex}}", bg = "{{colors.surface_container.default.hex}}" },
  PmenuSel = { fg = "{{colors.on_primary_container.default.hex}}", bg = "{{colors.primary_container.default.hex}}" },
  StatusLine = { fg = "{{colors.on_surface.default.hex}}", bg = "{{colors.surface_container_high.default.hex}}" },
  StatusLineNC = { fg = "{{colors.on_surface_variant.default.hex}}", bg = "{{colors.surface_container.default.hex}}" },
  WinSeparator = { fg = "{{colors.outline_variant.default.hex}}" },
  Comment = { fg = "{{colors.on_surface_variant.default.hex}}" },
  Constant = { fg = "{{colors.orange.default.hex}}" },
  String = { fg = "{{colors.green.default.hex}}" },
  Identifier = { fg = "{{colors.on_surface.default.hex}}" },
  Function = { fg = "{{colors.blue.default.hex}}" },
  Statement = { fg = "{{colors.magenta.default.hex}}" },
  Operator = { fg = "{{colors.cyan.default.hex}}" },
  PreProc = { fg = "{{colors.pink.default.hex}}" },
  Type = { fg = "{{colors.yellow.default.hex}}" },
  Special = { fg = "{{colors.teal.default.hex}}" },
  Title = { fg = "{{colors.primary.default.hex}}" },
  Error = { fg = "{{colors.error.default.hex}}" },
  DiagnosticError = { fg = "{{colors.error.default.hex}}" },
  DiagnosticWarn = { fg = "{{colors.yellow.default.hex}}" },
  DiagnosticInfo = { fg = "{{colors.blue.default.hex}}" },
  DiagnosticHint = { fg = "{{colors.cyan.default.hex}}" },
  Added = { fg = "{{colors.green.default.hex}}" },
  Removed = { fg = "{{colors.red.default.hex}}" },
  Changed = { fg = "{{colors.yellow.default.hex}}" },
  MatchParen = { fg = "{{colors.primary.default.hex}}", bg = "{{colors.surface_container_high.default.hex}}" },
  Directory = { fg = "{{colors.primary.default.hex}}" },
  NonText = { fg = "{{colors.outline.default.hex}}" },
}) do
  vim.api.nvim_set_hl(0, group, look)
end
vim.g.terminal_color_0 = "{{colors.terminal_normal_black.default.hex}}"
vim.g.terminal_color_1 = "{{colors.terminal_normal_red.default.hex}}"
vim.g.terminal_color_2 = "{{colors.terminal_normal_green.default.hex}}"
vim.g.terminal_color_3 = "{{colors.terminal_normal_yellow.default.hex}}"
vim.g.terminal_color_4 = "{{colors.terminal_normal_blue.default.hex}}"
vim.g.terminal_color_5 = "{{colors.terminal_normal_magenta.default.hex}}"
vim.g.terminal_color_6 = "{{colors.terminal_normal_cyan.default.hex}}"
vim.g.terminal_color_7 = "{{colors.terminal_normal_white.default.hex}}"
vim.g.terminal_color_8 = "{{colors.terminal_bright_black.default.hex}}"
vim.g.terminal_color_9 = "{{colors.terminal_bright_red.default.hex}}"
vim.g.terminal_color_10 = "{{colors.terminal_bright_green.default.hex}}"
vim.g.terminal_color_11 = "{{colors.terminal_bright_yellow.default.hex}}"
vim.g.terminal_color_12 = "{{colors.terminal_bright_blue.default.hex}}"
vim.g.terminal_color_13 = "{{colors.terminal_bright_magenta.default.hex}}"
vim.g.terminal_color_14 = "{{colors.terminal_bright_cyan.default.hex}}"
vim.g.terminal_color_15 = "{{colors.terminal_bright_white.default.hex}}"
