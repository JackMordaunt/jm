package web

import "core:mem"

import "jm:ui"
import "jm:ui/ops"

// Placement is a grapheme as the browser shaped it: its id is web.js's own, and
// means something only to draw_frame's js_glyphs.
@(private = "file")
Placement :: struct {
	id:      u32,
	cluster: u32, // byte offset in the text
	x:       f32,
}

// web.js writes Placement by these offsets.
#assert(size_of(Placement) == 12)
#assert(offset_of(Placement, cluster) == 4)
#assert(offset_of(Placement, x) == 8)

@(private)
shaper :: proc() -> ui.Shaper {
	return {shape = shape, metrics = metrics}
}

@(private = "file")
shape :: proc(
	_: rawptr,
	font: ops.Font_Id,
	size: f32,
	text: string,
	allocator: mem.Allocator,
) -> ops.Glyph_Run {
	run := ops.Glyph_Run {
		font = font,
		size = size,
	}
	if len(text) == 0 {
		return run
	}
	// No text has more graphemes than bytes. The entry past the last holds
	// the pen's position after it.
	placed := make([]Placement, len(text) + 1, context.temp_allocator)
	n := int(js_shape(i32(font), size, text, raw_data(placed)))
	run.glyphs = make([]ops.Glyph, n, allocator)
	for &glyph, ii in run.glyphs {
		glyph = {
			id      = placed[ii].id,
			cluster = placed[ii].cluster,
			x       = placed[ii].x,
			font    = font,
		}
	}
	run.advance = placed[n].x
	return run
}

// metrics leaves line_gap 0, which is Inter's. A canvas does not tell a font's,
// so one that has a gap loses it.
@(private = "file")
metrics :: proc(_: rawptr, font: ops.Font_Id, size: f32) -> ui.Font_Metrics {
	extents: [2]f32
	js_metrics(i32(font), &extents)
	return {ascent = extents[0] * size, descent = extents[1] * size}
}
