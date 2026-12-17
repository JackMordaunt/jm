package web

import "base:runtime"
import "core:slice"
import "core:unicode/utf8"

import "jm:ui"
import "jm:ui/ops"

// web.js sends and takes these by number.
#assert(int(ops.Event_Kind.Press) == 0 && int(ops.Event_Kind.Release) == 1)
#assert(int(ops.Event_Kind.Move) == 2 && int(ops.Event_Kind.Scroll) == 5)
#assert(int(ops.Key.Space) == 14 && int(ops.Key.A) == 15 && int(ops.Key.N0) == 41)
#assert(int(ops.Key.F1) == 51 && int(ops.Key.Shift) == 63 && int(ops.Key.Menu) == 69)
#assert(int(ops.Cursor.None) == 14)
#assert(ui.SCROLL_STEP == 48)

// NO_FRAME is what jm_web_frame returns when nothing is due until input.
@(private = "file")
NO_FRAME :: -1

// page is the one running App. The exports take no pointer to it because the
// browser calls them by name.
@(private = "file")
page: struct {
	build:      ui.UI_Proc,
	user:       rawptr,
	fonts:      []ops.Font_Ref,
	background: ops.Color,
	probe:      ui.Probe,
	ctx:        runtime.Context,
	cursor:     ops.Cursor,
	started:    bool,
}

// run hands app to the page, which starts it once its fonts have loaded. It
// keeps a copy of app.fonts from allocator, and the paths in it as they are.
run :: proc(app: App, allocator := context.allocator) {
	page.build = app.ui
	page.user = app.user
	page.fonts = slice.clone(app.fonts, allocator)
	page.background = app.clear
	page.ctx = context
	js_page(app.title, i32(app.min_width), i32(app.min_height))
	for font in app.fonts {
		js_font(i32(font.id), font.path, font.weight)
	}
}

// jm_web_start lays the first frame out, at w by h CSS pixels.
@(export, private = "file")
jm_web_start :: proc "c" (w, h, density: f32) {
	context = page.ctx
	// The probe is the toolkit's frame loop without a window. Its first frame
	// runs inside probe_init, before it can be given a shaper, so that one is
	// built at no size and the next is the first the app is shown.
	ui.probe_init(&page.probe, blank, nil, {w, h})
	page.probe.ui = page.build
	page.probe.user = page.user
	page.probe.shaper = shaper()
	page.probe.density = density
	ops.add_fonts(&page.probe.scene, page.fonts)
	page.started = true
}

@(private = "file")
blank :: proc(_: ^ui.Ctx, _: rawptr) {}

// jm_web_frame runs and draws one frame, dt seconds after the last, and
// returns the seconds until the next is due: 0 at once, NO_FRAME for not
// until input.
@(export, private = "file")
jm_web_frame :: proc "c" (w, h, density, dt: f32) -> f32 {
	context = page.ctx
	if !page.started {
		return NO_FRAME
	}
	return run_frame({w, h}, density, dt)
}

// run_frame is jm_web_frame once the page has started. It empties scratch, which
// the frame's temporary allocations come from.
@(private = "file")
run_frame :: proc(size: ops.Size, density, dt: f32, scratch := context.temp_allocator) -> f32 {
	context.temp_allocator = scratch
	p := &page.probe
	p.size = size
	p.density = density
	p.dt = clamp(dt, 0, ui.MAX_DT)
	ui.probe_frame(p)
	answer_platform(p)
	draw_frame(ui.probe_current(p), size.x, size.y, page.background)
	free_all(scratch)
	return p.frame_after if p.wants_frame else NO_FRAME
}

// answer_platform does for the page what the frame asked of the platform,
// which the probe has kept.
@(private = "file")
answer_platform :: proc(p: ^ui.Probe) {
	if cursor := ui.probe_cursor(p); cursor != page.cursor {
		page.cursor = cursor
		js_cursor(i32(cursor))
	}
	if len(p.clipboard) > 0 {
		js_copy(string(p.clipboard[:]))
		clear(&p.clipboard)
	}
	if len(p.opened) > 0 {
		js_open(string(p.opened[:]))
		clear(&p.opened)
	}
	if len(p.title) > 0 {
		js_title(string(p.title[:]))
		clear(&p.title)
	}
	if _, picking := ui.probe_picking(p); picking {
		ui.probe_pick(p, "")
	}
}

// jm_web_pointer takes a pointer event; kind is an ops.Event_Kind.
@(export, private = "file")
jm_web_pointer :: proc "c" (kind: i32, x, y: f32, button, clicks: i32, dx, dy: f32, mods: i32) {
	context = page.ctx
	if !page.started {
		return
	}
	ui.router_push(
		&page.probe.router,
		{
			kind = ops.Event_Kind(kind),
			pos = {x, y},
			button = ops.Button(button),
			clicks = u8(clicks),
			scroll = {dx, dy},
			mods = transmute(ops.Mods)u8(mods),
		},
	)
}

// jm_web_key takes a key going down or up; key is an ops.Key, and None going
// up lets go of every key.
@(export, private = "file")
jm_web_key :: proc "c" (key, mods: i32, down: bool) {
	context = page.ctx
	if !page.started {
		return
	}
	ui.router_push(
		&page.probe.router,
		{
			kind = .Key if down else .Key_Up,
			key = ops.Key(key),
			mods = transmute(ops.Mods)u8(mods),
		},
	)
}

// jm_web_text takes one typed character.
@(export, private = "file")
jm_web_text :: proc "c" (char: rune) {
	context = page.ctx
	if !page.started {
		return
	}
	bytes, n := utf8.encode_rune(char)
	ui.router_push(&page.probe.router, {kind = .Text, text = string(bytes[:n])})
}

// jm_web_alloc is n bytes for the page to write a pasted text into.
@(export, private = "file")
jm_web_alloc :: proc "c" (n: i32) -> rawptr {
	context = page.ctx
	return raw_data(paste_buffer(int(n)))
}

@(private = "file")
paste_buffer :: proc(n: int, allocator := context.temp_allocator) -> []u8 {
	return make([]u8, n, allocator)
}

// jm_web_paste pastes n bytes at text, which came with the browser's paste event:
// navigator.clipboard.readText can stop to ask the user's leave. The shortcut
// is pressed here, with the text in hand: one frame to ask for it and one to take it.
@(export, private = "file")
jm_web_paste :: proc "c" (text: [^]u8, n: i32) {
	context = page.ctx
	if !page.started {
		return
	}
	p := &page.probe
	ui.probe_set_clipboard(p, string(text[:n]))
	ui.router_push(&p.router, {kind = .Key, key = .V, mods = {ui.SHORTCUT}})
	ui.probe_frame(p)
	ui.probe_frame(p)
	clear(&p.clipboard)
}
