-- kali-rice: builds Neovim highlight groups from the wallpaper palette.
local M = {}

-- Used for any key missing from the generated palette (older/stale file).
local fallback = {
	bg = "#11111b", bg_alt = "#1e1e2e", bg_hi = "#28283a",
	fg = "#cdd6f4", fg_dim = "#a6adc8",
	outline = "#6c7086", outline_variant = "#45475a",
	primary = "#00e5ff", on_primary = "#00363d",
	primary_container = "#004f58", on_primary_container = "#97f0ff",
	secondary = "#7c8cf8", secondary_container = "#3a4393", on_secondary_container = "#dfe0ff",
	tertiary = "#c084fc", tertiary_container = "#5b2b8c", on_tertiary_container = "#f0dbff",
	error = "#f38ba8", error_container = "#93000a",
}

local function load_palette()
	package.loaded["rice.palette"] = nil -- always re-read the generated file
	local ok, generated = pcall(require, "rice.palette")
	local p = vim.deepcopy(fallback)
	if ok and type(generated) == "table" then
		for k, v in pairs(generated) do
			p[k] = v
		end
	end
	return p
end

local function is_dark(hex)
	local r, g, b = tostring(hex):match("#(%x%x)(%x%x)(%x%x)")
	if not r then
		return true
	end
	return (0.299 * tonumber(r, 16) + 0.587 * tonumber(g, 16) + 0.114 * tonumber(b, 16)) < 128
end

function M.apply()
	local p = load_palette()
	local warn = "#f59e0b" -- fixed amber, same as the Waybar low-battery colour

	-- Changing 'background' re-sources the colorscheme if colors_name is set: avoid that.
	vim.g.colors_name = nil
	vim.o.termguicolors = true
	local want = is_dark(p.bg) and "dark" or "light"
	if vim.o.background ~= want then
		vim.o.background = want
	end

	local groups = {
		-- editor
		Normal = { fg = p.fg, bg = p.bg },
		NormalNC = { fg = p.fg, bg = p.bg },
		NormalFloat = { fg = p.fg, bg = p.bg_alt },
		FloatBorder = { fg = p.primary, bg = p.bg_alt },
		FloatTitle = { fg = p.primary, bg = p.bg_alt, bold = true },
		Cursor = { fg = p.on_primary, bg = p.primary },
		CursorLine = { bg = p.bg_alt },
		CursorColumn = { bg = p.bg_alt },
		ColorColumn = { bg = p.bg_alt },
		CursorLineNr = { fg = p.primary, bold = true },
		LineNr = { fg = p.outline },
		SignColumn = { fg = p.outline, bg = p.bg },
		FoldColumn = { fg = p.outline },
		Folded = { fg = p.fg_dim, bg = p.bg_alt },
		EndOfBuffer = { fg = p.bg },
		NonText = { fg = p.outline_variant },
		Whitespace = { fg = p.outline_variant },
		SpecialKey = { fg = p.outline_variant },
		Visual = { bg = p.primary_container },
		VisualNOS = { bg = p.primary_container },
		Search = { fg = p.on_secondary_container, bg = p.secondary_container },
		IncSearch = { fg = p.on_primary, bg = p.primary },
		CurSearch = { fg = p.on_primary, bg = p.primary },
		Substitute = { fg = p.on_primary, bg = p.tertiary },
		MatchParen = { fg = p.tertiary, bold = true, underline = true },
		Pmenu = { fg = p.fg, bg = p.bg_alt },
		PmenuSel = { fg = p.on_primary_container, bg = p.primary_container, bold = true },
		PmenuSbar = { bg = p.bg_hi },
		PmenuThumb = { bg = p.outline },
		StatusLine = { fg = p.fg, bg = p.bg_alt },
		StatusLineNC = { fg = p.outline, bg = p.bg_alt },
		WinSeparator = { fg = p.outline_variant },
		VertSplit = { fg = p.outline_variant },
		TabLine = { fg = p.fg_dim, bg = p.bg_alt },
		TabLineSel = { fg = p.on_primary, bg = p.primary, bold = true },
		TabLineFill = { bg = p.bg_alt },
		Directory = { fg = p.primary },
		Title = { fg = p.primary, bold = true },
		ErrorMsg = { fg = p.error, bold = true },
		WarningMsg = { fg = warn },
		MoreMsg = { fg = p.secondary },
		ModeMsg = { fg = p.primary, bold = true },
		Question = { fg = p.primary },
		SpellBad = { sp = p.error, undercurl = true },
		SpellCap = { sp = warn, undercurl = true },
		SpellRare = { sp = p.tertiary, undercurl = true },
		SpellLocal = { sp = p.secondary, undercurl = true },

		-- syntax
		Comment = { fg = p.outline, italic = true },
		Constant = { fg = p.on_tertiary_container },
		String = { fg = p.secondary },
		Character = { fg = p.secondary },
		Number = { fg = p.on_tertiary_container },
		Boolean = { fg = p.on_tertiary_container },
		Float = { fg = p.on_tertiary_container },
		Identifier = { fg = p.fg },
		Function = { fg = p.tertiary },
		Statement = { fg = p.primary },
		Conditional = { link = "Statement" },
		Repeat = { link = "Statement" },
		Label = { link = "Statement" },
		Keyword = { link = "Statement" },
		Exception = { link = "Statement" },
		Operator = { fg = p.fg_dim },
		PreProc = { fg = p.on_secondary_container },
		Include = { link = "PreProc" },
		Define = { link = "PreProc" },
		Macro = { link = "PreProc" },
		PreCondit = { link = "PreProc" },
		Type = { fg = p.on_primary_container },
		StorageClass = { link = "Type" },
		Structure = { link = "Type" },
		Typedef = { link = "Type" },
		Special = { fg = p.on_secondary_container },
		SpecialChar = { link = "Special" },
		Tag = { link = "Special" },
		Delimiter = { fg = p.fg_dim },
		SpecialComment = { link = "Special" },
		Debug = { link = "Special" },
		Underlined = { fg = p.primary, underline = true },
		Error = { fg = p.error },
		Todo = { fg = p.on_primary, bg = p.tertiary, bold = true },

		-- diff
		DiffAdd = { bg = p.secondary_container },
		DiffChange = { bg = p.bg_hi },
		DiffDelete = { fg = p.error, bg = p.error_container },
		DiffText = { bg = p.primary_container },
		Added = { fg = p.secondary },
		Changed = { fg = p.primary },
		Removed = { fg = p.error },

		-- diagnostics / LSP
		DiagnosticError = { fg = p.error },
		DiagnosticWarn = { fg = warn },
		DiagnosticInfo = { fg = p.primary },
		DiagnosticHint = { fg = p.secondary },
		DiagnosticOk = { fg = p.secondary },
		DiagnosticUnderlineError = { sp = p.error, undercurl = true },
		DiagnosticUnderlineWarn = { sp = warn, undercurl = true },
		DiagnosticUnderlineInfo = { sp = p.primary, undercurl = true },
		DiagnosticUnderlineHint = { sp = p.secondary, undercurl = true },
		LspReferenceText = { bg = p.bg_hi },
		LspReferenceRead = { bg = p.bg_hi },
		LspReferenceWrite = { bg = p.bg_hi },

		-- common plugins (harmless if you don't use them)
		GitSignsAdd = { fg = p.secondary },
		GitSignsChange = { fg = p.primary },
		GitSignsDelete = { fg = p.error },
		TelescopeNormal = { link = "NormalFloat" },
		TelescopeBorder = { link = "FloatBorder" },
		TelescopeSelection = { link = "PmenuSel" },
		TelescopeMatching = { fg = p.tertiary, bold = true },
		CmpItemAbbrMatch = { fg = p.primary, bold = true },
		CmpItemKind = { fg = p.on_primary_container },
	}

	for name, spec in pairs(groups) do
		vim.api.nvim_set_hl(0, name, spec)
	end
	vim.g.colors_name = "rice"
end

return M
