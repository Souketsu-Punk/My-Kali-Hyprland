-- kali-rice colorscheme: colours come from the wallpaper (lua/rice/palette.lua)
vim.cmd("hi clear")
if vim.fn.exists("syntax_on") == 1 then
	vim.cmd("syntax reset")
end
require("rice.theme").apply()
