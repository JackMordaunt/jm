package ui

// debug_env is "" here: a web page has no environment. DEBUG_TOGGLE_KEY
// still opens the debug tray.
@(private)
debug_env :: proc(allocator := context.allocator) -> string {
	return ""
}
