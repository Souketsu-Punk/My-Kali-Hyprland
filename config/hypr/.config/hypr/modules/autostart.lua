-- Session recorder: writes a small log of every session to disk (it survives a freeze), runs even in safe mode.
-- Disable with: touch ~/.config/hypr/.rice-nolog
hl.on("hyprland.start", function()
	hl.exec_cmd("rice-sessionlog")
end)

-- Safe mode: `touch ~/.config/hypr/.rice-safe` and log in again to start NOTHING automatically.
-- Handy to find out whether a login problem comes from an autostart entry. Delete the file to undo.
do
	local f = io.open((os.getenv("HOME") or "") .. "/.config/hypr/.rice-safe", "r")
	if f then
		f:close()
		return
	end
end

-- Autostart. rice-wallpaper init restores your last wallpaper
-- (the theme files are already generated, so no recolour/reload happens here).
hl.on("hyprland.start", function()
	hl.exec_cmd("waybar")
	hl.exec_cmd("rice-wallpaper init")
	hl.exec_cmd("/usr/libexec/hyprpolkitagent")
	hl.exec_cmd("rice-welcome --boot") -- tutorial; stops appearing once "Don't show again" is ticked
end)
