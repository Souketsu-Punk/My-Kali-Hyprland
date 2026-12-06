-----------------------------------------------------------
-- kali-rice :: Hyprland entry point (Lua config, Hyprland >= 0.55)
-- Everything lives in ./modules. Put YOUR changes in user.lua,
-- which is loaded last and is never overwritten by updates.
-----------------------------------------------------------

local home = os.getenv("HOME")
package.path = home .. "/.config/hypr/?.lua;" .. package.path

-- On `hyprctl reload`, make sure nothing stale is served from require()'s cache,
-- otherwise new wallpaper colours would not be picked up.
for name in pairs(package.loaded) do
	if name == "colors" or name == "user" or name:find("^modules%.") then
		package.loaded[name] = nil
	end
end

-- Make rice scripts (~/.local/bin) and matugen (~/.cargo/bin) visible to launched apps
hl.env("PATH", home .. "/.local/bin:" .. home .. "/.cargo/bin:" .. (os.getenv("PATH") or ""))
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

require("modules.display")
require("modules.look")
require("modules.animations")
require("modules.input")
require("modules.binds")
require("modules.rules")
require("modules.autostart")

-- User overrides (seeded once by install.sh, yours to edit)
local ok, err = pcall(require, "user")
if not ok and not tostring(err):find("module 'user' not found", 1, true) then
	print("kali-rice: error in user.lua: " .. tostring(err))
end
