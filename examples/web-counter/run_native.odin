#+build !js
package main

import "jm:ui"
import "jm:ui/shell"

run :: proc(m: ^Model) {
	shell.run(
		{
			title = "Counter",
			width = 480,
			height = 240,
			ui = view,
			user = m,
			fonts = {{id = 0, path = ui.default_font()}},
		},
	)
}
