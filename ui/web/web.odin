/*
Package web runs a ui proc in a web page: the browser's half of what
ui/shell does for a window. The proc, its layout and its input routing run
in WebAssembly; page/web.js draws each frame on a canvas and sends input back.

	main :: proc() {
		web.run({title = "hello", ui = hello, user = &model, fonts = fonts[:]})
	}

tools/web-build compiles such a program for js_wasm32 and puts the page
beside it. A program that also opens a window keeps the two calls in files of
their own, one under #+build js and the other under #+build !js, as
examples/web-counter does.

run returns at once and the browser calls back for each frame, so whatever
user points at must outlive main: a global, not a local.

Text: the browser shapes it. Each grapheme is measured in the font that
draws it, kerned against its neighbour, and a line's ascent and descent are the
font's own, so lines are as tall as that font asks. A Font_Ref's path is a URL
relative to the page; ui.default_font is the Inter in page/. A rune the font
lacks, or every rune if it cannot be fetched, comes from the system's font.

Frames: one runs when input arrives or when the last asked for another
(ui.request_frame), so a still page costs nothing. Coordinates are CSS pixels
and gtx.density is the device's pixels to each.

What a page does not do: images draw nothing; scripts whose letters join, such
as Arabic, are drawn letter by letter; an input method cannot compose; a file
or folder pick is answered as cancelled; needs and commands go unanswered; and
nothing reaches a screen reader, as web.js describes the canvas to none.
Local times read as UTC: core:time/timezone/tz_js.odin finds no zones.
*/
package web

import "jm:ui"
import "jm:ui/ops"

// App describes a page and the ui proc that fills it. The fields are
// ui/shell.App's of the same names.
App :: struct {
	title:                 string, // the page's, until a frame names it
	min_width, min_height: int, // the least the ui is laid out in, in CSS pixels; a smaller page shows it shrunk to fit
	ui:                    ui.UI_Proc,
	user:                  rawptr,
	fonts:                 []ops.Font_Ref,
	clear:                 ops.Color,
}
