package web

import "jm:ui/ops"

// What page/web.js provides, one to each function of its imports table. A
// string crosses as its address and length.
foreign import "jm_web"

@(private, default_calling_convention = "contextless")
foreign jm_web {
	@(link_name = "page")
	js_page :: proc(title: string, min_width, min_height: i32) ---
	@(link_name = "font")
	js_font :: proc(id: i32, url: string, weight: f32) ---
	@(link_name = "shape")
	js_shape :: proc(font: i32, size: f32, text: string, placed: rawptr) -> i32 ---
	@(link_name = "metrics")
	js_metrics :: proc(font: i32, extents: ^[2]f32) --- // ascent and descent at size 1

	@(link_name = "cursor")
	js_cursor :: proc(cursor: i32) ---
	@(link_name = "copy")
	js_copy :: proc(text: string) ---
	@(link_name = "open")
	js_open :: proc(url: string) ---
	@(link_name = "title")
	js_title :: proc(title: string) ---
	@(link_name = "unsupported")
	js_unsupported :: proc(what: string) ---

	@(link_name = "begin")
	js_begin :: proc(w, h: f32, background: u32) ---
	@(link_name = "end")
	js_end :: proc() ---
	@(link_name = "clip")
	js_clip :: proc(rule: i32) ---
	@(link_name = "unclip")
	js_unclip :: proc() ---
	@(link_name = "transform")
	js_transform :: proc(a, b, c, d, e, f: f64) ---
	@(link_name = "alpha")
	js_alpha :: proc(alpha: f32) ---

	@(link_name = "path")
	js_path :: proc() ---
	@(link_name = "move")
	js_move :: proc(x, y: f32) ---
	@(link_name = "line")
	js_line :: proc(x, y: f32) ---
	@(link_name = "cubic")
	js_cubic :: proc(ax, ay, bx, by, x, y: f32) ---
	@(link_name = "close")
	js_close :: proc() ---
	@(link_name = "rect")
	js_rect :: proc(x, y, w, h, radius: f32) ---
	@(link_name = "ellipse")
	js_ellipse :: proc(x, y, w, h: f32) ---

	@(link_name = "color")
	js_color :: proc(color: u32) ---
	@(link_name = "linear")
	js_linear :: proc(x0, y0, x1, y1: f32) ---
	@(link_name = "radial")
	js_radial :: proc(x, y, radius: f32) ---
	@(link_name = "stop")
	js_stop :: proc(t: f32, color: u32) ---

	@(link_name = "fill")
	js_fill :: proc(rule: i32) ---
	@(link_name = "stroke")
	js_stroke :: proc(width: f32, cap, join: i32) ---
	@(link_name = "shadow")
	js_shadow :: proc(x, y, w, h, radius, blur: f32, color: u32) ---
	@(link_name = "glyphs")
	js_glyphs :: proc(glyphs: [^]ops.Glyph, n: i32, size, x, y: f32, color: u32) ---
}
