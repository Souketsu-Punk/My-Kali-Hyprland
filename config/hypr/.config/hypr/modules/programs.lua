-- Default programs. Override in user.lua if you prefer others.
return {
	terminal = "kitty",
	fileManager = "rice-filemanager", -- opens your default file manager
	menu = "hyprlauncher",
	browser = "rice-browser", -- opens your DEFAULT browser (see README to change it)
	rofi = "rofi -show drun -theme ~/.config/rofi/rice.rasi -theme-str 'entry { placeholder: \"Search applications...\"; }'",
}
