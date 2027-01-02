// Modified for Job Hunt Simulator. Build the game and all browser files into a clean bin/web.
package karl2d_build_web_tool

import "core:fmt"
import "core:os"

write_file :: proc(path: string, data: []byte) {
	fmt.ensuref(len(data) > 0, "Empty web asset: %s", path)
	err := os.write_entire_file(path, data)
	fmt.ensuref(err == nil, "Failed writing %s: %v", path, err)
}

main :: proc() {
	show_help := len(os.args) < 2
	for arg in os.args[1:] {
		if arg == "-help" || arg == "--help" do show_help = true
	}
	if show_help {
		fmt.eprintln("Usage: odin run karl2d/build_web -- <game directory> [Odin flags]")
		return
	}

	dir := os.args[1]
	game, err := os.stat(dir, context.temp_allocator)
	fmt.ensuref(err == nil && game.type == .Directory, "Invalid game directory: %s", dir)

	entry := fmt.tprintf("%s/build/web", dir)
	out := fmt.tprintf("%s/bin/web", dir)
	wasm := fmt.tprintf("%s/main.wasm", out)

	// Only clean a real output directory. remove_all follows directory symlinks on macOS.
	if info, stat_err := os.lstat(out, context.temp_allocator); stat_err == nil {
		fmt.ensuref(info.type == .Directory, "Expected a directory at %s", out)
		err = os.remove_all(out)
		fmt.ensuref(err == nil, "Failed cleaning %s: %v", out, err)
	}
	for path in ([2]string{entry, out}) {
		if !os.is_directory(path) {
			err = os.make_directory_all(path)
			fmt.ensuref(err == nil, "Failed creating %s: %v", path, err)
		}
	}

	write_file(fmt.tprintf("%s/%s_web_entry.odin", entry, game.name), #load("web_entry_templates/web_entry_template.odin"))
	command: [dynamic]string
	append(&command, "odin", "build", entry, fmt.tprintf("-out:%s", wasm), "-target:js_wasm32")
	append(&command, ..os.args[2:])
	status, stdout, stderr, exec_err := os.process_exec({command = command[:]}, allocator = context.allocator)
	fmt.ensuref(exec_err == nil, "Failed starting Odin: %v", exec_err)
	fmt.print(string(stdout))
	fmt.eprint(string(stderr))
	if status.exit_code != 0 do os.exit(status.exit_code)

	module, stat_err := os.stat(wasm, context.temp_allocator)
	fmt.ensuref(stat_err == nil && module.size > 0, "Missing or empty %s", wasm)
	write_file(fmt.tprintf("%s/index.html", out), #load("web_entry_templates/index_template.html"))
	write_file(fmt.tprintf("%s/odin.js", out), #load(ODIN_ROOT + "core/sys/wasm/js/odin.js"))
	write_file(fmt.tprintf("%s/audio_backend_web_audio.js", out), #load("../audio_backend_web_audio.js"))
	write_file(fmt.tprintf("%s/audio_backend_web_audio_processor.js", out), #load("../audio_backend_web_audio_processor.js"))
	write_file(fmt.tprintf("%s/Karl2D-LICENSE.txt", out), #load("../LICENSE"))
	write_file(fmt.tprintf("%s/Odin-LICENSE.txt", out), #load(ODIN_ROOT + "LICENSE"))
	fmt.printfln("Web build ready in %s", out)
}
