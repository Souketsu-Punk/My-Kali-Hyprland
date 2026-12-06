-- kali-rice: use the wallpaper-driven colorscheme and live-reload it when the wallpaper changes.
-- Opt out by putting  vim.g.rice_disable = true  in your init.lua.
if vim.g.rice_disable then
	return
end
local uv = vim.uv or vim.loop

local function use_rice()
	if not vim.g.rice_disable then
		pcall(vim.cmd, "colorscheme rice")
	end
end

-- Apply after the rest of your config (so we win over colorschemes it sets).
vim.api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = function()
		vim.schedule(use_rice)
	end,
})
vim.api.nvim_create_autocmd("User", {
	pattern = "VeryLazy", -- lazy.nvim based configs
	once = true,
	callback = function()
		vim.schedule(use_rice)
	end,
})

-- Live reload: every open Neovim re-applies the colours when matugen rewrites the palette.
local dir = vim.fn.stdpath("config") .. "/lua/rice"
local watcher, timer = uv.new_fs_event(), uv.new_timer()
if watcher and timer and vim.fn.isdirectory(dir) == 1 then
	watcher:start(
		dir,
		{},
		vim.schedule_wrap(function(err, fname)
			if err or (fname and fname ~= "palette.lua") then
				return
			end
			timer:stop()
			timer:start(
				150,
				0,
				vim.schedule_wrap(function()
					if vim.g.colors_name == "rice" then
						pcall(vim.cmd, "colorscheme rice")
					end
				end)
			)
		end)
	)
end
