-- Look and feel. Border colours come from the wallpaper-derived palette.
local c = require("modules.palette")

hl.config({
	general = {
		gaps_in = 5,
		gaps_out = 12,
		border_size = 2,

		col = {
			active_border = { colors = { c.primary, c.tertiary }, angle = 45 },
			inactive_border = c.inactive,
		},

		resize_on_border = false,
		allow_tearing = false,
		layout = "dwindle",
	},

	decoration = {
		rounding = 12,
		rounding_power = 2,

		active_opacity = 1.0,
		inactive_opacity = 0.95,

		shadow = {
			enabled = true,
			range = 4,
			render_power = 3,
			color = 0xee1a1a1a,
		},

		blur = {
			enabled = true,
			size = 6,
			passes = 2,
			vibrancy = 0.1696,
		},
	},

	animations = { enabled = true },
})

hl.config({ dwindle = { preserve_split = true } })
hl.config({ master = { new_status = "master" } })
hl.config({ scrolling = { fullscreen_on_one_column = true } })
hl.config({
	misc = {
		force_default_wallpaper = -1,
		disable_hyprland_logo = false,
	},
})
hl.config({ layers = { allow_new_top_layers_over_existing_fullscreen = true } })

-- If hyprlock ever crashes you would be stuck on the red "lockscreen died" screen.
-- This lets you start a lock screen again (e.g. from a text console) instead of having to reboot.
-- pcall: an option your Hyprland version does not know can never break the rest of the config.
pcall(hl.config, { misc = { allow_session_lock_restore = true } })
