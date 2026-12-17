// One ui proc in a window and in a web page: a count, two buttons and a name
// to edit. run_js.odin and run_native.odin are all that differs between them.
//
//	just web-counter          build the page into build/web-counter
//	odin run examples/web-counter -collection:jm=.
package main

import "core:fmt"

import "jm:ui"
import "jm:ui/ops"
import "jm:ui/primer"

Model :: struct {
	count: int,
	name:  ui.Text_State,
}

// A global, since a page goes on after main returns.
model: Model

main :: proc() {
	run(&model)
}

view :: proc(gtx: ^ui.Ctx, user: rawptr) {
	m := (^Model)(user)
	size := gtx.constraints.max
	ops.fill(gtx.scene, ops.Rect{0, 0, size.x, size.y}, primer.color(.Bg_Color_Default))

	ui.inset(gtx, ui.pad_all(24))
	ui.column(gtx, gap = 16)
	primer.text_input(gtx, &m.name, "Name")
	{
		ui.row(gtx, gap = 12, align = .Center)
		if primer.button(gtx, "Fewer") do m.count -= 1
		primer.text(gtx, fmt.aprintf("AVA %d", m.count, allocator = gtx.allocator))
		if primer.button(gtx, "More") do m.count += 1
	}
}
