package solfejonator

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"
import "vinland:vui/app"

VERSION :: "0.1.0"

on_event :: proc(a: ^app.App, e: ^sdl.Event) -> bool {
	#partial switch e.type {
	case .DROP_FILE:
		if e.drop.data != nil {
			drop_file(string(e.drop.data))
			app.request_redraw(a)
			return true
		}
	case .KEY_DOWN:
		if key(e.key.scancode, e.key.mod, e.key.repeat) {
			app.request_redraw(a)
			return true
		}
	}
	return false
}

key :: proc(sc: sdl.Scancode, mods: sdl.Keymod, again: bool) -> bool {
	if mods & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return false
	}
	if s.keys_open {
		if sc == .ESCAPE {
			s.keys_open = false
			return true
		}
		return false
	}
	if s.typing {
		return false
	}
	if sc == .F1 || sc == .SLASH && mods & sdl.KMOD_SHIFT != {} {
		s.keys_open = true
		return true
	}
	// A control reached with Tab keeps Space and Enter for itself
	on_control := APP.ctx.focus_id != 0 && APP.ctx.focus_visible
	r := &s.run
	switch {
	case r.phase == .Report:
		q := &r.rounds[clamp(r.seen, 0, len(r.rounds) - 1)]
		#partial switch sc {
		case .ESCAPE:
			song := r.level == &SONG_LEVEL
			session_close(s)
			if !song {
				levels_home()
			}
		case .LEFT:  review_go(-1)
		case .RIGHT: review_go(1)
		case .H:     if !r.report.silent && len(q.semis) > 0 do report_play(s, q, .Melody)
		case .Y:     if len(q.take) > 0 do report_play(s, q, .Yourself)
		case .B:     if len(q.take) > 0 do report_play(s, q, .Both)
		case .R:     if r.level != &SONG_LEVEL do level_open(r.level)
		case .SPACE, .RETURN:
			if on_control || again {
				return false
			}
			if r.level == &SONG_LEVEL {
				session_close(s)
			} else if session_passed(r) {
				report_next()
			} else {
				level_open(r.level)
			}
		case:
			return false
		}
		return true
	case r.phase != .Off:
		#partial switch sc {
		case .ESCAPE: session_close(s)
		case .R:      if r.phase == .Listen || r.phase == .Think || r.phase == .Sing do round_play(s)
		case .SPACE:
			if on_control || again {
				return false
			}
			if r.phase == .Sing {
				sing_done(s)
			}
			session_resume(s)
		case .BACKSPACE: session_unanswer(s)
		case .N:         session_move_on(s)
		case ._1 ..= ._9:
			q := session_round(r)
			if q.kind != .Tell {
				return false
			}
			if k := int(sc) - int(sdl.Scancode._1); r.phase == .Answer && k < len(tell_tones(q)) {
				session_answer(s, tell_tones(q)[k])
			}
		case:
			return false
		}
		return true
	case s.room.open:
		#partial switch sc {
		case .ESCAPE:
			if s.room.taking {
				room_take_drop(s)
			} else {
				room_close(s)
			}
		case .SPACE:
			if on_control || again {
				return false
			}
			if s.room.taking {
				room_take_done(s)
			} else {
				room_play(s, !room_playing(s))
			}
		case .LEFT:         room_go(s, s.room.at - 1)
		case .RIGHT:        room_go(s, s.room.at + 1)
		case .R:            if !again do room_take(s)
		case .L:
			s.room.loop = !s.room.loop
			room_loop(s)
		case .G:            room_guide(s, Guide((int(s.room.guide) + 1) % len(Guide)))
		case .LEFTBRACKET:  if !s.room.taking do room_speed(s, -0.05)
		case .RIGHTBRACKET: if !s.room.taking do room_speed(s, 0.05)
		case .MINUS:        if !s.room.taking do room_shift(s, -1)
		case .EQUALS:       if !s.room.taking do room_shift(s, 1)
		case:
			return false
		}
		return true
	}
	switch s.screen {
	case .Levels:
		#partial switch sc {
		case .UP:    s.pick = max(s.pick - 1, 0)
		case .DOWN:  s.pick = min(s.pick + 1, len(STEPS[s.step].levels) - 1)
		case .LEFT:  step_go(-1)
		case .RIGHT: step_go(1)
		case .RETURN, .SPACE:
			if on_control || again {
				return false
			}
			level_open(&STEPS[s.step].levels[s.pick])
		case:
			return false
		}
		return true
	case .Songs:
		#partial switch sc {
		case .UP:     s.song_pick = max(s.song_pick - 1, 0)
		case .DOWN:   s.song_pick = max(min(s.song_pick + 1, len(s.songs) - 1), 0)
		case .ESCAPE: s.adding = false
		case .RETURN, .SPACE:
			if on_control || again || s.adding || s.song_pick >= len(s.songs) {
				return false
			}
			room_open(s, s.songs[s.song_pick].path)
		case:
			return false
		}
		return true
	case .Free:
		if sc == .SPACE && !on_control && !again && !s.free.working {
			free_take(s)
			return true
		}
	case .Options:
	}
	return false
}

// Commands for tests (vui-ctl). `sing` stands in for a voice: it hands the current round a
// synthesized take, so the whole path from sound to review runs without a microphone.
on_command :: proc(a: ^app.App, cmd: string, args: map[string]string) -> string {
	defer app.request_redraw(a)
	num :: proc(args: map[string]string, k: string, def: int) -> int {
		v, ok := strconv.parse_int(args[k] or_else "")
		return ok ? v : def
	}
	switch cmd {
	case "level":
		l, si, li := level_by_id(args["id"])
		if l == nil {
			return `{"ok":false,"err":"no such level"}`
		}
		if si >= 0 {
			s.step, s.pick = si, li
		}
		if args["open"] != "no" {
			level_open(l)
		}
	case "phase":
		return fmt.tprintf(`{{"ok":true,"phase":"%v","round":%d,"rounds":%d,"in_tune":%d,"asked":%d,"drill":%t,"fails":%d,"cleared":%t}}`, s.run.phase, s.run.at, len(s.run.rounds), s.run.report.in_tune, s.run.report.asked, s.run.drilling, s.run.fails, s.run.cleared)
	case "skip":
		// Straight to the learner's turn
		if s.run.phase == .Listen || s.run.phase == .Think || s.run.phase == .Echo {
			s.run.ends = 0
		}
	case "sing":
		// sing [cents=20] [wrong=<note number>]: sings the round and finishes it
		if s.run.phase != .Sing {
			return `{"ok":false,"err":"not the time to sing"}`
		}
		q := session_round(&s.run)
		notes := make([]Target, max(len(q.targets), 1), context.temp_allocator)
		notes[0] = {0, 3, 57}
		copy(notes, q.targets)
		if args["silent"] == "yes" {
			mic_fake(&s.audio.mic, make([]f32, RATE, context.temp_allocator))
			sing_done(s)
			return `{"ok":true}`
		}
		off := make([]f32, len(notes), context.temp_allocator)
		for &n, i in notes {
			n.t += 0.25
			n.d *= 0.93
			off[i] = f32(num(args, "cents", 0))
			if i == num(args, "wrong", 0) - 1 {
				n.midi += 2
			}
		}
		last := notes[len(notes) - 1]
		x := fake_voice(notes, off, RATE, last.t + last.d + 0.3)
		mic_fake(&s.audio.mic, x)
		delete(x)
		sing_done(s)
	case "answer":
		q := session_round(&s.run)
		if s.run.phase == .Answer {
			for len(q.chosen) < len(q.want) && s.run.phase == .Answer {
				session_answer(s, args["wrong"] == "yes" ? tell_tones(q)[0] : q.want[len(q.chosen)])
			}
		}
	case "open":
		if !room_open(s, args["path"]) {
			return fmt.tprintf(`{{"ok":false,"err":"%s"}}`, s.notice)
		}
	case "phrase":
		room_go(s, num(args, "n", 1) - 1)
	case "take":
		// take from=1 to=3 [cents=0]: a take over those phrases, reviewed
		from, to := num(args, "from", 1) - 1, num(args, "to", 2) - 1
		r := &s.room
		if !r.open || to >= len(r.phrases) || from > to {
			return `{"ok":false,"err":"no such phrase"}`
		}
		room_go(s, from)
		room_take(s)
		first := r.phrases[from].first
		last := r.phrases[to].last
		notes := make([]Target, last - first + 1, context.temp_allocator)
		off := make([]f32, len(notes), context.temp_allocator)
		for n, i in r.song.melody.notes[first:last + 1] {
			notes[i] = {f32(n.t - r.take_from), f32(n.d), n.midi}
			off[i] = f32(num(args, "cents", 0))
		}
		x := fake_voice(notes, off, RATE, f32(r.phrases[to].end - r.take_from) + 1)
		mic_fake(&s.audio.mic, x)
		delete(x)
		s.audio.song.heard = r.phrases[to].end + 0.3
		room_take_done(s)
	case "free":
		if !s.free.taking {
			free_take(s)
		}
		notes := []Target{{0.1, 0.5, s.free.do_midi}, {0.6, 0.5, s.free.do_midi + 2}, {1.1, 0.5, s.free.do_midi + 4}, {1.6, 0.5, s.free.do_midi + 7}, {2.1, 0.9, s.free.do_midi}}
		x := fake_voice(notes, {0, 0, -35, 0, 0}, RATE, 3.4)
		mic_fake(&s.audio.mic, x)
		delete(x)
		free_take(s)
	case:
		return ""
	}
	return `{"ok":true}`
}

main :: proc() {
	for arg in os.args[1:] {
		switch arg {
		case "--version", "-V":
			fmt.println("solfejonator", VERSION)
			return
		case "--help", "-h":
			fmt.println("Usage: solfejonator [song.solpak]")
			return
		}
	}
	app.run({
		config = {
			title        = "Solfejonator",
			size         = {1280, 800},
			min_size     = {860, 560},
			control_port = 7440,
			vsync        = true,
			app_id       = "solfejonator",
		},
		setup = proc(a: ^app.App) {
			APP = a
			theme_apply(a.ctx)
			app.keep(&s)
			a.on_event = on_event
			a.on_command = on_command
			_ = sdl.EventEnabled(.DROP_FILE)
		},
		init = proc(a: ^app.App) {
			s = new(State)
			s.settings = settings_load()
			s.progress = progress_load()
			audio_init(&s.audio)
			levels_home()
			songs_scan(&s.songs, s.settings.library_dirs[:])
			for arg in os.args[1:] {
				if strings.has_suffix(strings.to_lower(arg, context.temp_allocator), ".solpak") {
					room_open(s, arg)
				}
			}
		},
		frame = frame,
		shutdown = proc(a: ^app.App) {
			build_stop(&s.build)
			build_reset(&s.build)
			room_close(s)
			free_clear(s)
			audio_shutdown(&s.audio)
		},
	})
}
