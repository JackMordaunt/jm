#+build !js
package ui

import "core:testing"
import jdebug "jm:debug"
import "jm:ui/ops"

// Board is a test ui: two focusable text areas, "a" over the left half
// and "b" over the right, that copy "a says hi" on SHORTCUT+C, ask for
// the clipboard on SHORTCUT+V, open a URL on SHORTCUT+O, name the window on
// SHORTCUT+T, and keep what a
// Paste brings.
@(private = "file")
Board :: struct {
	pasted:     [2]string,
	both_read:  bool, // V makes both areas ask, to check each is answered
	write_last: string, // borrowed literal; when set, C writes twice, this second
	clicks:     u8,
	focus_b:    bool, // ask for b's focus this frame
	events:     [2][dynamic]Event,
}

@(private = "file")
BOARD_KINDS :: ops.Event_Kinds{.Press, .Release, .Key, .Text, .Focus, .Blur, .Paste}

@(private = "file")
board :: proc(gtx: ^Ctx, user: rawptr) {
	b := (^Board)(user)
	ids := [2]ops.Area_Id{101, 102}
	for id, i in ids {
		ops.input_area(gtx.scene, id, ops.Rect{f32(i) * 50, 0, 50, 50}, BOARD_KINDS, .Text)
		ops.tag(gtx.scene, id, "a" if i == 0 else "b")
		for e in events(gtx, id) {
			append(&b.events[i], e)
			#partial switch e.kind {
			case .Press:
				b.clicks = e.clicks
			case .Key:
				if e.mods != {SHORTCUT} {
					continue
				}
				#partial switch e.key {
				case .C:
					clipboard_write(gtx, "a says hi")
					if b.write_last != "" {
						clipboard_write(gtx, b.write_last)
					}
				case .O:
					open_url(gtx, "https://example.com/docs")
				case .T:
					set_window_title(gtx, "a's window")
				case .V:
					clipboard_read(gtx, id)
					if b.both_read {
						clipboard_read(gtx, ids[1 - i])
					}
				}
			case .Paste:
				b.pasted[i] = clone_string(e.text, context.allocator)
			}
		}
	}
	if b.focus_b {
		focus_request(gtx, ids[1])
		b.focus_b = false
	}
}

@(private = "file")
board_destroy :: proc(b: ^Board) {
	for s in b.pasted {
		delete(s)
	}
	for e in b.events {
		delete(e)
	}
}

@(test)
test_copy_writes_the_clipboard :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	testing.expect(t, probe_click(&p, "a"))
	probe_key(&p, .C, {SHORTCUT})
	testing.expect_value(t, probe_clipboard(&p), "a says hi")
}

@(test)
test_a_frames_last_clipboard_write_wins :: proc(t: ^testing.T) {
	b := Board{write_last = "second"}
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_click(&p, "a")
	probe_key(&p, .C, {SHORTCUT})
	testing.expect_value(t, probe_clipboard(&p), "second")
}

@(test)
test_paste_reaches_the_area_that_asked :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_set_clipboard(&p, "from elsewhere")
	probe_click(&p, "b")
	probe_key(&p, .V, {SHORTCUT})
	// The read is answered after the frame that asked; the Paste lands in
	// the next one.
	probe_frame(&p)
	testing.expect_value(t, b.pasted[1], "from elsewhere")
	testing.expect_value(t, b.pasted[0], "")
	testing.expect_value(t, len(p.router.readers), 0)
}

@(test)
test_one_paste_answers_every_asker :: proc(t: ^testing.T) {
	b := Board{both_read = true}
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_set_clipboard(&p, "shared")
	probe_click(&p, "a")
	probe_key(&p, .V, {SHORTCUT})
	probe_frame(&p)
	testing.expect_value(t, b.pasted[0], "shared")
	testing.expect_value(t, b.pasted[1], "shared")
}

@(test)
test_a_paste_nobody_asked_for_is_dropped :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	router_push(&p.router, {kind = .Paste, text = "stray", mime = TEXT_MIME})
	probe_frame(&p)
	testing.expect_value(t, b.pasted, [2]string{})
}

@(test)
test_focus_request_moves_focus_at_the_next_route :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_click(&p, "a")
	testing.expect_value(t, p.router.focus, ops.Area_Id(101))
	b.focus_b = true
	probe_frame(&p) // asks
	probe_frame(&p) // granted, before this frame's events are routed
	testing.expect_value(t, p.router.focus, ops.Area_Id(102))
	blurred, focused := false, false
	for e in b.events[0] {
		blurred |= e.kind == .Blur
	}
	for e in b.events[1] {
		focused |= e.kind == .Focus
	}
	testing.expect(t, blurred && focused, "a is blurred and b focused, as a press would")
}

@(test)
test_open_url_reaches_the_platform_once_the_frame_is_done :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_click(&p, "a")
	testing.expect_value(t, probe_opened_url(&p), "")
	probe_key(&p, .O, {SHORTCUT})
	testing.expect_value(t, probe_opened_url(&p), "https://example.com/docs")
	testing.expect_value(t, len(router_requests(&p.router)), 0) // carried out and forgotten
}

@(test)
test_window_title_reaches_the_platform_once_the_frame_is_done :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	probe_click(&p, "a")
	testing.expect_value(t, probe_title(&p), "")
	probe_key(&p, .T, {SHORTCUT})
	testing.expect_value(t, probe_title(&p), "a's window")
	testing.expect_value(t, len(router_requests(&p.router)), 0)
	probe_frame(&p)
	testing.expect_value(t, probe_title(&p), "a's window") // kept until renamed
}

@(test)
test_title_bar_mode_reaches_the_platform_and_the_last_ask_wins :: proc(t: ^testing.T) {
	// probe_init runs one frame before any ask. The next frame asks twice,
	// and the second replaces the first.
	Ask :: struct {
		frames: int,
	}
	view :: proc(gtx: ^Ctx, user: rawptr) {
		a := (^Ask)(user)
		a.frames += 1
		if a.frames == 1 {
			return
		}
		set_title_bar(gtx, .Unified)
		set_title_bar(gtx, .Drawn)
	}
	a: Ask
	p: Probe
	probe_init(&p, view, &a, {100, 50})
	defer probe_destroy(&p)
	_, ok := probe_title_bar(&p)
	testing.expect(t, !ok)
	probe_frame(&p)
	mode: Title_Bar_Mode
	mode, ok = probe_title_bar(&p)
	testing.expect(t, ok)
	testing.expect_value(t, mode, Title_Bar_Mode.Drawn)
}

@(test)
test_focus_is_visible_from_a_key_until_the_next_press :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	testing.expect(t, !p.router.keyboard)
	probe_click(&p, "a")
	testing.expect(t, !p.router.keyboard)
	probe_key(&p, .Tab)
	testing.expect(t, p.router.keyboard)
	probe_frame(&p)
	testing.expect(t, p.router.keyboard) // a frame without input keeps it
	probe_click(&p, "b")
	testing.expect(t, !p.router.keyboard)
}

@(test)
test_press_carries_the_os_click_count :: proc(t: ^testing.T) {
	b: Board
	defer board_destroy(&b)
	p: Probe
	probe_init(&p, board, &b, {100, 50})
	defer probe_destroy(&p)
	router_push(&p.router, {kind = .Press, pos = {10, 10}, clicks = 2})
	router_push(&p.router, {kind = .Release, pos = {10, 10}, clicks = 2})
	probe_frame(&p)
	testing.expect_value(t, b.clicks, 2)
}

@(test)
test_cursor_is_the_topmost_areas :: proc(t: ^testing.T) {
	f: Frame
	frame_init(&f)
	defer frame_destroy(&f)
	// Text under a button: over the button the arrow shows, since the
	// topmost area decides and the button set none.
	append(&f.hits, Hit{area = 1, kinds = {.Press}, shape = ops.Rect{0, 0, 100, 100}, transform = ops.IDENTITY, clip = NO_CLIP, cursor = .Text})
	append(&f.hits, Hit{area = 2, kinds = {.Press, .Release}, shape = ops.Rect{0, 0, 20, 20}, transform = ops.IDENTITY, clip = NO_CLIP, order = 1})
	r: Router
	router_init(&r)
	defer router_destroy(&r)
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Default) // no pointer yet
	router_push(&r, {kind = .Move, pos = {50, 50}})
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Text)
	router_push(&r, {kind = .Move, pos = {10, 10}})
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Default)
	router_push(&r, {kind = .Move, pos = {500, 500}})
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Default)
}

@(test)
test_a_grab_keeps_its_cursor :: proc(t: ^testing.T) {
	f: Frame
	frame_init(&f)
	defer frame_destroy(&f)
	append(&f.hits, Hit{area = 1, kinds = {.Press, .Release, .Move}, shape = ops.Rect{0, 0, 20, 20}, transform = ops.IDENTITY, clip = NO_CLIP, cursor = .Resize_EW})
	r: Router
	router_init(&r)
	defer router_destroy(&r)
	router_push(&r, {kind = .Press, pos = {10, 10}})
	router_push(&r, {kind = .Move, pos = {300, 10}}) // dragged well off the handle
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Resize_EW)
	router_push(&r, {kind = .Release, pos = {300, 10}})
	router_route(&r, &f)
	testing.expect_value(t, router_cursor(&r), ops.Cursor.Default)
}

@(test)
test_clearing_requests_releases_their_copies :: proc(t: ^testing.T) {
	da: jdebug.Allocator
	jdebug.init(&da, context.allocator)
	defer jdebug.destroy(&da)
	r: Router
	router_init(&r, jdebug.allocator(&da))
	defer router_destroy(&r)
	ctx := Ctx{router = &r}
	// The queues' own storage lives as long as the router; the claim is
	// about what each request copies.
	reserve(&r.requests, 4)
	reserve(&r.readers, 4)
	before := jdebug.snapshot(&da)
	clipboard_write(&ctx, "one")
	clipboard_write(&ctx, "two") // replaces one, freeing it
	clipboard_read(&ctx, 7)
	pick_save(&ctx, 8, "report.pdf", "/home/me", {{"PDF document", "pdf"}, {"Any file", "*"}})
	testing.expect_value(t, len(router_requests(&r)), 3)
	router_requests_clear(&r)
	clear(&r.readers)
	testing.expect(t, jdebug.expect_released(&da, before), "every request's copies are freed")
	testing.expect_value(t, jdebug.issue_count(&da), 0)
}

// Picker is a test ui: three areas, asking for a file, a folder and where
// to save when pressed, and keeping what their Picked or Pick_Failed
// brings.
@(private = "file")
Picker :: struct {
	picked: [3]string,
	heard:  [3]int,
	failed: [3]int,
}

@(private = "file")
pick_view :: proc(gtx: ^Ctx, user: rawptr) {
	pk := (^Picker)(user)
	tags := [3]string{"a", "b", "c"}
	for id, i in ([3]ops.Area_Id{201, 202, 203}) {
		ops.input_area(gtx.scene, id, ops.Rect{f32(i) * 50, 0, 50, 50}, {.Press, .Release})
		ops.tag(gtx.scene, id, tags[i])
		for e in events(gtx, id) {
			#partial switch e.kind {
			case .Press:
				// a asks for a file, b for a folder, c where to save.
				switch i {
				case 0:
					pick_file(gtx, id, "/start/notes.md")
				case 1:
					pick_folder(gtx, id, "/start")
				case 2:
					pick_save(
						gtx,
						id,
						"report.pdf",
						"/start",
						{{"PDF document", "pdf"}, {"Any file", "*"}},
					)
				}
			case .Picked:
				pk.picked[i] = clone_string(e.text, context.temp_allocator)
				pk.heard[i] += 1
			case .Pick_Failed:
				pk.picked[i] = clone_string(e.text, context.temp_allocator)
				pk.failed[i] += 1
			}
		}
	}
}

@(test)
test_a_pick_answers_only_the_area_that_asked :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	pk: Picker
	p: Probe
	probe_init(&p, pick_view, &pk, {150, 50})
	defer probe_destroy(&p)
	_, open := probe_picking(&p)
	testing.expect(t, !open)
	probe_click(&p, "b")
	q, asked := probe_picking(&p)
	testing.expect(t, asked)
	testing.expect_value(t, q.area, ops.Area_Id(202))
	testing.expect_value(t, q.kind, Pick_Kind.Folder)
	testing.expect_value(t, q.start, "/start")
	// The dialog stays open over frames; the answer lands when it closes.
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{0, 0, 0})
	testing.expect(t, probe_pick(&p, "/home/me/vault"))
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{0, 1, 0})
	testing.expect_value(t, pk.picked[1], "/home/me/vault")
	// A cancel is an empty answer, and nothing is left open.
	probe_click(&p, "b")
	testing.expect(t, probe_pick(&p, ""))
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{0, 2, 0})
	testing.expect_value(t, pk.picked[1], "")
	testing.expect(t, !probe_pick(&p, "late"))
	// A file pick is the same, its dialog for a file.
	probe_click(&p, "a")
	q, asked = probe_picking(&p)
	testing.expect(t, asked)
	testing.expect_value(t, q.area, ops.Area_Id(201))
	testing.expect_value(t, q.kind, Pick_Kind.File)
	testing.expect_value(t, q.start, "/start/notes.md")
	testing.expect(t, probe_pick(&p, "/start/other.md"))
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{1, 2, 0})
	testing.expect_value(t, pk.picked[0], "/start/other.md")
}

@(test)
test_a_save_pick_carries_its_name_and_filters :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	pk: Picker
	p: Probe
	probe_init(&p, pick_view, &pk, {150, 50})
	defer probe_destroy(&p)
	probe_click(&p, "c")
	q, asked := probe_picking(&p)
	testing.expect(t, asked)
	testing.expect_value(t, q.area, ops.Area_Id(203))
	testing.expect_value(t, q.kind, Pick_Kind.Save)
	testing.expect_value(t, q.start, "/start")
	testing.expect_value(t, q.name, "report.pdf")
	testing.expect_value(t, len(q.filters), 2)
	if len(q.filters) == 2 {
		testing.expect_value(t, q.filters[0], Pick_Filter{"PDF document", "pdf"})
		testing.expect_value(t, q.filters[1], Pick_Filter{"Any file", "*"})
	}
	// Answered as an open is: the path, then a cancel.
	testing.expect(t, probe_pick(&p, "/elsewhere/mine.pdf"))
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{0, 0, 1})
	testing.expect_value(t, pk.picked[2], "/elsewhere/mine.pdf")
	probe_click(&p, "c")
	testing.expect(t, probe_pick(&p, ""))
	probe_frame(&p)
	testing.expect_value(t, pk.heard, [3]int{0, 0, 2})
	testing.expect_value(t, pk.picked[2], "")
	// A platform that cannot show the dialog says so, and only to the asker.
	probe_click(&p, "c")
	testing.expect(t, probe_pick_fail(&p, "no portal"))
	probe_frame(&p)
	testing.expect_value(t, pk.failed, [3]int{0, 0, 1})
	testing.expect_value(t, pk.heard, [3]int{0, 0, 2})
	testing.expect_value(t, pk.picked[2], "no portal")
	testing.expect(t, !probe_pick_fail(&p))
}
