-- Window rules.
hl.window_rule({
	name = "suppress-maximize-events",
	match = { class = ".*" },
	suppress_event = "maximize",
})

hl.window_rule({
	name = "fix-xwayland-drags",
	match = {
		class = "^$",
		title = "^$",
		xwayland = true,
		float = true,
		fullscreen = false,
		pin = false,
	},
	no_focus = true,
})

hl.window_rule({
	name = "move-hyprland-run",
	match = { class = "hyprland-run" },
	move = "20 monitor_h-120",
	float = true,
})

-- Tutorial window (rice-welcome): floating, centred. Wrapped in pcall so an option that
-- your Hyprland version does not know can never break the rest of the config.
local welcome_match = { class = "^rice-welcome$" }
if not pcall(hl.window_rule, { name = "rice-welcome", match = welcome_match, float = true, center = true, size = "800 640" }) then
	pcall(hl.window_rule, { name = "rice-welcome-float", match = welcome_match, float = true })
end
