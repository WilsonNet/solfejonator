package solfejonator

import "core:encoding/json"
import "core:fmt"
import "core:hash"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"

// ---------------------------------------------------------------------------
// Building a song pack: runs tools/forge/build_song.py through `uv` and follows its progress.
// ---------------------------------------------------------------------------

@(private = "file")
SCRIPTS := [?]struct {
	name: string,
	data: []u8,
} {
	{"build_song.py", #load("../tools/forge/build_song.py")},
	{"melody.py", #load("../tools/forge/melody.py")},
	{"gpu_guard.py", #load("../tools/forge/gpu_guard.py")},
	{"sw_onnx.py", #load("../tools/forge/sw_onnx.py")},
}

Build_Step :: struct {
	id, title: string,
	state:     enum u8 {Waiting, Run, Done, Skip, Fail},
	p:         f32,
	msg:       string,
}

BUILD_STEPS := [5]Build_Step {
	{id = "audio", title = "Get the recording"},
	{id = "voice", title = "Take the voice out"},
	{id = "lyrics", title = "Find and time the words"},
	{id = "melody", title = "Listen for the melody"},
	{id = "cover", title = "Find the cover"},
}

Build_Job :: struct {
	mutex:   sync.Mutex,
	steps:   [5]Build_Step,
	running: bool,
	done:    bool, // finished, not yet picked up by the screen
	stop:    bool,
	has_process: bool,
	process: os.Process,
	worker:  ^thread.Thread,
	problem: string,
	out:     string,
	// What was asked for
	source, title, artist, lyrics: string,
	fast:    bool,
}

find_uv :: proc() -> string {
	home := os.get_env("HOME", context.temp_allocator)
	for p in ([]string{"uv", fmt.tprintf("%s/.local/bin/uv", home), "/opt/homebrew/bin/uv"}) {
		state, _, _, e := os.process_exec({command = {p, "--version"}}, context.temp_allocator)
		if e == nil && state.exit_code == 0 {
			return p
		}
	}
	return ""
}

build_start :: proc(j: ^Build_Job, source, title, artist, lyrics: string, fast: bool) {
	if j.running {
		return
	}
	build_reset(j)
	j.source = strings.clone(strings.trim_space(source))
	j.title = strings.clone(strings.trim_space(title))
	j.artist = strings.clone(strings.trim_space(artist))
	j.lyrics = strings.clone(lyrics)
	j.fast = fast
	j.steps = BUILD_STEPS
	j.running = true
	j.worker = thread.create_and_start_with_poly_data(j, proc(j: ^Build_Job) {
		problem := build_run(j)
		sync.lock(&j.mutex)
		j.problem = problem
		j.running = false
		j.done = true
		sync.unlock(&j.mutex)
		free_all(context.temp_allocator)
	})
}

build_reset :: proc(j: ^Build_Job) {
	if j.worker != nil {
		thread.join(j.worker)
		thread.destroy(j.worker)
		j.worker = nil
	}
	for x in ([]string{j.source, j.title, j.artist, j.lyrics, j.problem, j.out}) {
		delete(x)
	}
	for st in j.steps {
		delete(st.msg)
	}
	j^ = {}
}

build_stop :: proc(j: ^Build_Job) {
	sync.lock(&j.mutex)
	defer sync.unlock(&j.mutex)
	j.stop = true
	if j.has_process {
		_ = os.process_terminate(j.process)
	}
}

@(private = "file")
build_run :: proc(j: ^Build_Job) -> string {
	uv := find_uv()
	if uv == "" {
		return strings.clone("The song builder needs uv, a small program that fetches its tools. Install it from docs.astral.sh/uv, then try again")
	}
	base := os.get_env("XDG_CACHE_HOME", context.temp_allocator)
	if base == "" {
		base = fmt.tprintf("%s/.cache", os.get_env("HOME", context.temp_allocator))
	}
	tools := fmt.tprintf("%s/solfejonator/tools", base)
	is_link := strings.has_prefix(j.source, "http://") || strings.has_prefix(j.source, "https://")
	key := j.source
	if !is_link {
		info, e := os.stat(j.source, context.temp_allocator)
		if e != nil {
			return fmt.aprintf("There is no file at %s", j.source)
		}
		key = fmt.tprintf("%s|%d|%d", j.source, info.size, info.modification_time._nsec)
	}
	dir := fmt.tprintf("%s/solfejonator/jobs/%016x", base, hash.fnv64a(transmute([]u8)key))
	_ = os.make_directory_all(tools)
	_ = os.make_directory_all(dir)
	for f in SCRIPTS {
		if os.write_entire_file(fmt.tprintf("%s/%s", tools, f.name), f.data) != nil {
			return fmt.aprintf("Could not write to %s", tools)
		}
	}
	Job :: struct {
		audio, title, artist, lyrics, lyrics_text, stems, out_dir: string,
		gpu: bool,
	}
	text, _ := json.marshal(Job{j.source, j.title, j.artist, "auto", j.lyrics, j.fast ? "fast" : "best", songs_folder(), true}, allocator = context.temp_allocator)
	if os.write_entire_file(fmt.tprintf("%s/job.json", dir), text) != nil {
		return fmt.aprintf("Could not write to %s", dir)
	}

	r, w, perr := os.pipe()
	if perr != nil {
		return strings.clone("Could not start the song builder")
	}
	defer os.close(r)
	log_path := fmt.tprintf("%s/log.txt", dir)
	log, _ := os.create(log_path)
	{
		sync.lock(&j.mutex)
		defer sync.unlock(&j.mutex)
		p, e := os.process_start({command = {uv, "run", "--quiet", "--no-project", "--script", fmt.tprintf("%s/build_song.py", tools), dir}, stdout = w, stderr = log})
		os.close(w)
		if log != nil {
			os.close(log)
		}
		if e != nil {
			return strings.clone("Could not start the song builder")
		}
		j.process = p
		j.has_process = true
		delete(j.steps[0].msg)
		j.steps[0].state = .Run
		j.steps[0].msg = strings.clone("Getting the tools ready. The first time downloads about 3 GB")
		if j.stop {
			_ = os.process_terminate(p)
		}
	}
	line := make([dynamic]u8, context.temp_allocator)
	buf: [2048]u8
	for {
		n, e := os.read(r, buf[:])
		if n <= 0 || e != nil {
			break
		}
		for c in buf[:n] {
			if c == '\n' {
				build_line(j, line[:])
				clear(&line)
			} else {
				append(&line, c)
			}
		}
	}
	state, _ := os.process_wait(j.process)
	sync.lock(&j.mutex)
	defer sync.unlock(&j.mutex)
	j.has_process = false
	if j.stop {
		return strings.clone("Stopped. What was finished is kept, so a second try goes faster")
	}
	if state.exit_code != 0 {
		for st in j.steps {
			if st.state == .Fail && st.msg != "" {
				return strings.clone(st.msg)
			}
		}
		return fmt.aprintf("The song builder stopped. Details are in %s", log_path)
	}
	return ""
}

@(private = "file")
build_line :: proc(j: ^Build_Job, line: []u8) {
	Line :: struct {
		step, state, msg: string,
		p: f32,
	}
	m: Line
	if len(line) == 0 || line[0] != '{' || json.unmarshal(line, &m, allocator = context.temp_allocator) != nil {
		return
	}
	sync.lock(&j.mutex)
	defer sync.unlock(&j.mutex)
	if m.step == "all" {
		j.out = strings.clone(m.msg)
		return
	}
	for &st in j.steps {
		if st.id != m.step {
			continue
		}
		switch m.state {
		case "run":  st.state = .Run
		case "done": st.state = .Done
		case "skip": st.state = .Skip
		case "fail": st.state = .Fail
		}
		st.p = m.p
		delete(st.msg)
		st.msg = strings.clone(m.msg)
	}
	if APP != nil {
		wake_app()
	}
}
