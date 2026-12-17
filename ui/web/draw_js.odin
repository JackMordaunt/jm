package web

import "jm:ui"
import "jm:ui/ops"

// web.js reads a run's glyphs by these offsets.
#assert(size_of(ops.Glyph) == 20)
#assert(offset_of(ops.Glyph, id) == 0)
#assert(offset_of(ops.Glyph, x) == 8)
#assert(offset_of(ops.Glyph, y) == 12)
#assert(offset_of(ops.Glyph, font) == 16)

// draw_frame draws frame on the page's canvas, w by h CSS pixels. Clips are
// set only where they change; every draw sets its own transform and alpha.
@(private)
draw_frame :: proc(frame: ^ui.Frame, w, h: f32, background: ops.Color) {
	js_begin(w, h, rgba32(background))

	clip := ui.NO_CLIP
	for draw in frame.draws {
		if draw.clip != clip {
			clip = draw.clip
			js_unclip()
			set_clip(frame, clip)
		}
		set_transform(draw.transform)
		js_alpha(1 - draw.fade)
		switch cmd in draw.cmd {
		case ops.Fill:
			rule := trace_shape(frame.scene, cmd.shape)
			if set_paint(cmd.paint) {
				js_fill(rule)
			}
		case ops.Stroke:
			trace_shape(frame.scene, cmd.shape)
			if set_paint(cmd.paint) {
				js_stroke(cmd.style.width, i32(cmd.style.cap), i32(cmd.style.join))
			}
		case ops.Glyphs:
			run := frame.scene.runs[cmd.run]
			js_glyphs(
				raw_data(run.glyphs),
				i32(len(run.glyphs)),
				run.size,
				cmd.origin.x,
				cmd.origin.y,
				rgba32(cmd.color),
			)
		case ops.Shadow:
			r := cmd.rect
			js_shadow(r.x, r.y, r.w, r.h, cmd.radius, cmd.blur, rgba32(cmd.color))
		case ops.Image:
			js_unsupported("images")
		}
	}

	js_end()
}

@(private = "file")
set_clip :: proc(frame: ^ui.Frame, clip: ui.Clip_Id) {
	for at := clip; at != ui.NO_CLIP; at = frame.clips[at].parent {
		c := frame.clips[at]
		set_transform(c.transform)
		js_clip(trace_shape(frame.scene, c.shape))
	}
}

@(private = "file")
set_transform :: proc(m: ops.Affine) {
	js_transform(m.a, m.b, m.c, m.d, m.e, m.f)
}

// trace_shape makes shape the canvas's current path and returns its fill
// rule, an ops.Fill_Rule.
@(private = "file")
trace_shape :: proc(scene: ^ops.Scene, shape: ops.Shape) -> (rule: i32) {
	js_path()
	switch s in shape {
	case ops.Rect:
		js_rect(s.x, s.y, s.w, s.h, 0)
	case ops.Round_Rect:
		js_rect(s.rect.x, s.rect.y, s.rect.w, s.rect.h, s.radius)
	case ops.Ellipse:
		js_ellipse(s.rect.x, s.rect.y, s.rect.w, s.rect.h)
	case ops.Path_Ref:
		path := scene.paths[s.id]
		trace_path(path)
		return i32(path.rule)
	}
	return 0
}

// trace_path stops where the points run out, as ui/render's build_path does.
@(private = "file")
trace_path :: proc(path: ops.Path) {
	points := path.points
	for verb in path.verbs {
		switch verb {
		case .Move:
			if len(points) < 1 {
				return
			}
			js_move(points[0].x, points[0].y)
			points = points[1:]
		case .Line:
			if len(points) < 1 {
				return
			}
			js_line(points[0].x, points[0].y)
			points = points[1:]
		case .Cubic:
			if len(points) < 3 {
				return
			}
			a, b, c := points[0], points[1], points[2]
			js_cubic(a.x, a.y, b.x, b.y, c.x, c.y)
			points = points[3:]
		case .Close:
			js_close()
		}
	}
}

// set_paint makes paint the canvas's style; false for one it cannot draw.
@(private = "file")
set_paint :: proc(paint: ops.Paint) -> bool {
	switch p in paint {
	case ops.Color:
		js_color(rgba32(p))
	case ops.Linear_Gradient:
		js_linear(p.p0.x, p.p0.y, p.p1.x, p.p1.y)
		set_stops(p.stops)
	case ops.Radial_Gradient:
		js_radial(p.center.x, p.center.y, p.radius)
		set_stops(p.stops)
	case ops.Image_Paint:
		js_unsupported("image paint")
		return false
	case:
		return false
	}
	return true
}

@(private = "file")
set_stops :: proc(stops: []ops.Gradient_Stop) {
	for stop in stops {
		js_stop(stop.t, rgba32(stop.color))
	}
}

// rgba32 is c as web.js's css_color reads it, red in the high byte.
@(private = "file")
rgba32 :: proc(c: ops.Color) -> u32 {
	return u32(c[0]) << 24 | u32(c[1]) << 16 | u32(c[2]) << 8 | u32(c[3])
}
