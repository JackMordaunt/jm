#+build !js
package ui

import "core:os"

// debug_env is DEBUG_ENV's value, "" when unset, from allocator.
@(private)
debug_env :: proc(allocator := context.allocator) -> string {
	return os.get_env(DEBUG_ENV, allocator)
}
