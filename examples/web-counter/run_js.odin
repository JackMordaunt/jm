package main

import "jm:ui"
import "jm:ui/web"

run :: proc(m: ^Model) {
	web.run(
		{
			title = "Counter",
			min_width = 320,
			min_height = 160,
			ui = view,
			user = m,
			fonts = {{id = 0, path = ui.default_font()}},
		},
	)
}
