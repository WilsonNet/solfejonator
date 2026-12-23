package solfejonator

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import ui "vinland:vui"
import "vinland:vui/app"

// ---------------------------------------------------------------------------
// Song list and the form that builds one
// ---------------------------------------------------------------------------

songs_screen :: proc(a: ^app.App) {
	if ui.div("flex h-full min-w-0 flex-1 flex-col overflow-y-auto px-7 py-8 lg:px-11") {
		if ui.div("mb-6 flex shrink-0 items-center gap-4") {
			ui.text("Songs", "flex-1 text-[40px] font-black leading-tight tracking-tight text-hedge")
			if s.build.running {
				ui.text("Building a song", "text-lg font-bold text-muted")
			}
			if !s.adding && len(s.songs) > 0 {
				if ui.button(s.build.running ? "Show progress" : "Add a song", s.build.running ? QUIET : MAIN) {
					s.adding = true
				}
			}
		}
		if s.adding || s.build.running && len(s.songs) == 0 {
			add_song(a)
			return
		}
		if len(s.songs) == 0 {
			if ui.div("max-w-2xl") {
				ui.text("Sing the songs you love in syllables", "text-3xl font-black leading-tight text-hedge")
				ui.text("Give Solfejonator a recording. It takes the singer out, writes down the melody as Do Re Mi, and lets you step in. Quiet songs with one clear voice work best.", "mt-3 text-xl leading-snug text-hedge")
				if ui.div("mt-6 flex gap-3") {
					if ui.button("Add a song", MAIN) {
						s.adding = true
					}
				}
			}
			return
		}
		for e, i in s.songs {
			ui.key(e.path)
			on := i == s.song_pick
			if ui.div(ui.cx("-mx-4 flex shrink-0 items-center gap-5 rounded-xl px-4 py-3" + FOCUS, on ? "bg-here" : "hover:bg-leaf"), {.Focusable}) {
				if ui.div("min-w-0 flex-1") {
					ui.text(e.title, ui.cx("truncate text-[21px] font-extrabold leading-tight", on ? "text-paper" : "text-hedge"))
					ui.text(e.artist, ui.cx("truncate text-base font-bold", on ? "text-paper" : "text-muted"))
				}
				ui.text(fmt.tprintf("%d:%02d", int(e.length) / 60, int(e.length) % 60), ui.cx("text-base font-bold tabular-nums", on ? "text-paper" : "text-muted"))
				if on && ui.button("Open", MAIN + FOCUS_DARK) {
					room_open(s, e.path)
					return
				}
				if ui.double_clicked() {
					room_open(s, e.path)
					return
				} else if ui.clicked() {
					s.song_pick = i
				}
			}
		}
	}
}

@(private = "file")
field :: proc(label, hint, holder: string, buf: ^[dynamic]u8) {
	if ui.div("flex flex-col gap-1.5") {
		ui.text(label, "text-lg font-extrabold text-hedge")
		r := ui.text_input(buf, FIELD, holder)
		s.typing ||= r.focused
		if hint != "" {
			ui.text(hint, "text-base text-muted")
		}
	}
}

add_song :: proc(a: ^app.App) {
	j := &s.build
	if ui.div("flex max-w-2xl flex-col gap-5 pb-8") {
		sync.lock(&j.mutex)
		busy, problem := j.running, j.problem
		steps := j.steps
		shown := j.source != ""
		sync.unlock(&j.mutex)
		if busy || shown && problem != "" {
			for st, i in steps {
				ui.key(i)
				if ui.div("flex items-center gap-4") {
					if ui.div("flex size-7 shrink-0 items-center justify-center") {
						#partial switch st.state {
						case .Done: ui.icon(IC.check_circle, "size-7 text-hedge")
						case .Fail: ui.icon(IC.exclamation_triangle, "size-7 text-brick")
						case .Skip: ui.icon(IC.minus, "size-6 text-muted")
						case .Run:  ui.icon(IC.arrow_path, s.settings.reduce_motion ? "size-6 text-here" : "size-6 text-here animate-spin")
						case:       ui.el("size-3 rounded-full bg-seam")
						}
					}
					if ui.div("min-w-0 flex-1") {
						ui.text(st.title, ui.cx("text-xl font-extrabold", st.state == .Waiting ? "text-muted" : "text-hedge"))
						if st.msg != "" && st.state != .Fail {
							ui.text(st.state == .Run && st.p > 0.02 ? fmt.tprintf("%s, %.0f%%", st.msg, st.p * 100) : st.msg, "text-base text-muted")
						}
					}
				}
			}
			if problem != "" {
				ui.text(problem, "text-lg font-bold leading-snug text-brick")
				if ui.div("flex gap-3") {
					if ui.button("Change and try again", MAIN) {
						build_reset(j)
					}
					if ui.button("Back to songs", QUIET) {
						build_reset(j)
						s.adding = false
					}
				}
			} else {
				ui.text("This takes a few minutes. You can go and sing a level in the meantime.", "text-lg text-hedge")
				if ui.div("flex gap-3") {
					if ui.button("Stop", QUIET) {
						build_stop(j)
					}
					if len(s.songs) > 0 && ui.button("Back to songs", QUIET) {
						s.adding = false
					}
				}
			}
			return
		}
		field("Recording", "A link, or the path of an audio file. You can also drop a file on this window. A .vikingloot from VikingForge works too.", "https://… or /home/you/Music/song.flac", &s.in_source)
		if ui.div("grid grid-cols-2 gap-4") {
			field("Title", "", "Used to find the words", &s.in_title)
			field("Artist", "", "Used to find the words", &s.in_artist)
		}
		if ui.div("flex items-center gap-4") {
			if len(s.in_lyrics) > 0 {
				ui.text(fmt.tprintf("%d lines of words pasted", strings.count(string(s.in_lyrics[:]), "\n") + 1), "text-lg font-bold text-hedge")
				if ui.button("Remove", QUIET) {
					clear(&s.in_lyrics)
				}
			} else {
				if ui.button("Paste the words", QUIET) {
					clear(&s.in_lyrics)
					if text := (a.ctx.clipboard_get != nil ? a.ctx.clipboard_get(context.temp_allocator) : ""); strings.trim_space(text) != "" {
						append(&s.in_lyrics, text)
					} else {
						say(s, "Copy the words first, then press Paste")
					}
				}
				ui.text("Or leave it: they are looked up on LRCLIB.", "text-base text-muted")
			}
		}
		switch_box(&s.in_fast, "Faster, with more of the singer left in the background")
		ui.text("Use only recordings you have the right to use. The recording stays on this computer. Title and artist are sent to LRCLIB, MusicBrainz and Deezer to find words and cover.", "text-base text-muted")
		if ui.div("flex gap-3") {
			ready := len(strings.trim_space(string(s.in_source[:]))) > 0
			if ui.button("Build the song", MAIN, ready ? {} : {.Disabled}) && ready {
				build_start(j, string(s.in_source[:]), string(s.in_title[:]), string(s.in_artist[:]), string(s.in_lyrics[:]), s.in_fast)
			}
			if ui.button("Cancel", QUIET) {
				s.adding = false
			}
		}
	}
	_ = a
}

// A file dropped on the window
drop_file :: proc(path: string) {
	low := strings.to_lower(path, context.temp_allocator)
	if strings.has_suffix(low, ".solpak") {
		session_close(s)
		room_open(s, path)
		return
	}
	if os.is_dir(path) {
		append(&s.settings.library_dirs, strings.clone(path))
		settings_save(&s.settings)
		go(.Songs)
		return
	}
	go(.Songs)
	s.adding = true
	clear(&s.in_source)
	append(&s.in_source, path)
}

// ---------------------------------------------------------------------------
// The song room
// ---------------------------------------------------------------------------

room_screen :: proc(a: ^app.App) {
	r := &s.room
	now := room_now(s)
	playing := room_playing(s)
	sync.lock(&s.audio.mutex)
	speed, shift, length := s.audio.song.speed, s.audio.song.shift, s.audio.song.length
	sync.unlock(&s.audio.mutex)
	notes := r.song.melody.notes
	if ui.div("flex h-full w-full flex-col") {
		ground := ground_to(r.taking ? SUN : GROUND)
		ui.style().bg = ground
		if ui.div("flex shrink-0 flex-wrap items-center gap-4 px-8 pt-6") {
			if ui.div("min-w-0 flex-1") {
				ui.text(r.song.info.title, "truncate text-2xl font-black leading-tight tracking-tight text-hedge")
				ui.text(r.song.info.artist, "truncate text-base font-bold text-muted")
			}
			if !r.taking {
				home_picker(r)
				if ui.button("Leave", QUIET) {
					room_close(s)
					return
				}
			}
		}
		if len(r.phrases) > 0 {
			ph := r.phrases[r.at]
			count := ph.last - ph.first + 1
			birds := make([]Bird, count, context.temp_allocator)
			do_midi := 60 + do_pitch_class(r.song.key, {minor = .La_Based})
			total: f32
			for n in notes[ph.first:ph.last + 1] {
				total += f32(clamp(n.d * 2.5, 0.7, 2))
			}
			at: f32
			for n, i in notes[ph.first:ph.last + 1] {
				w := f32(clamp(n.d * 2.5, 0.7, 2)) / total
				name := room_name(s, ph.first + i)
				b := Bird{semis = n.midi - do_midi, step = bird_step(n.midi - do_midi, room_going(s, ph.first + i)), x = at + w / 2, wide = w}
				switch r.words {
				case .Names:  b.name = name
				case .Lyrics: b.name = n.lyric
				case .Both:
					b.name = name
					b.note = n.lyric
				}
				// Shows the place in the song, not how well it is sung
				b.singing = playing && now >= n.t && now < n.t + n.d
				birds[i] = b
				at += w
			}
			chart("min-h-0 w-full flex-1", {birds = birds, home = r.song.key.minor ? -3 : 0, lo = birds[0].semis, hi = birds[0].semis + 5, home_name = note_name(r.song.key.tonic + 60, r.song.key, naming(&s.settings)), ground = ground, live = &s.room_birds})
			ui.text(ph.text, "mx-auto min-h-9 max-w-4xl shrink-0 px-8 text-center text-2xl font-extrabold text-hedge")
		}
		// Where we are
		if ui.div("mx-8 mt-3 flex h-7 shrink-0 cursor-pointer items-center") {
			box := ui.prev_rect()
			if ui.div("relative h-2.5 w-full overflow-hidden rounded-full bg-seam") {
				ui.el("h-full bg-hedge")
				ui.last_style().width = ui.pct(100 * f32(now / max(length, 1)))
			}
			if ui.clicked() && !r.taking && box.w > 0 {
				sec := f64((a.ctx.input.mouse.x - box.x) / box.w) * length
				room_seek(s, sec)
				if r.loop {
					r.loop = false
					room_loop(s)
				}
			}
		}
		if ui.div("flex shrink-0 flex-wrap items-center gap-x-3 gap-y-3 px-8 pb-7 pt-2") {
			if r.taking {
				ui.text("Your turn", "text-[40px] font-black leading-none tracking-tight text-hedge")
				ui.text(fmt.tprintf("Phrase %d of %d. The review comes when you stop.", r.at + 1, len(r.phrases)), "text-lg font-bold tabular-nums text-hedge")
				ui.el("flex-1")
				if ui.button("Stop and review", MAIN) {
					room_take_done(s)
				}
				return
			}
			if ui.button(playing ? "Pause" : "Play", MAIN + " min-w-24") {
				room_play(s, !playing)
			}
			if ui.button("Sing a take", QUIET) {
				room_take(s)
			}
			if ui.div("flex items-center") {
				if ui.div("rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, r.at == 0 ? {.Disabled} : {.Focusable}) {
					ui.icon(IC.chevron_left, "size-7 text-hedge")
					if ui.clicked() {
						room_go(s, r.at - 1)
					}
				}
				ui.text(fmt.tprintf("Phrase %d of %d", r.at + 1, len(r.phrases)), "min-w-32 text-center text-base font-bold tabular-nums text-hedge")
				if ui.div("rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, r.at >= len(r.phrases) - 1 ? {.Disabled} : {.Focusable}) {
					ui.icon(IC.chevron_right, "size-7 text-hedge")
					if ui.clicked() {
						room_go(s, r.at + 1)
					}
				}
			}
			if switch_box(&r.loop, "Stay on it") {
				room_loop(s)
			}
			ui.el("flex-1")
			if k := choice({"Names", "Words", "Both"}, int(r.words)); k >= 0 {
				r.words = Words_View(k)
			}
			if ui.div("flex items-center gap-2") {
				ui.text("Singer", "text-base font-bold text-muted")
				if k := choice({"Off", "Quiet", "Full"}, int(r.guide)); k >= 0 {
					room_guide(s, Guide(k))
				}
			}
			if d := stepper("Speed", fmt.tprintf("%.0f%%", speed * 100)); d != 0 {
				room_speed(s, f64(d) * 0.05)
			}
			if d := stepper("Pitch", shift == 0 ? "as sung" : fmt.tprintf("%+d", shift)); d != 0 {
				room_shift(s, d)
			}
		}
	}
}

stepper :: proc(label, value: string, loc := #caller_location) -> (by: int) {
	ui.push_id(label)
	defer ui.pop_id()
	if ui.div("flex items-center gap-1", loc = loc) {
		ui.text(label, "mr-1 text-base font-bold text-muted")
		if ui.div("rounded-md bg-leaf p-2 hover:bg-seam" + FOCUS, {.Focusable}) {
			ui.icon(IC.minus, "size-5 text-hedge")
			if ui.clicked() {
				by = -1
			}
		}
		ui.text(value, "min-w-16 text-center text-base font-extrabold tabular-nums text-hedge")
		if ui.div("rounded-md bg-leaf p-2 hover:bg-seam" + FOCUS, {.Focusable}) {
			ui.icon(IC.plus, "size-5 text-hedge")
			if ui.clicked() {
				by = 1
			}
		}
	}
	return
}

// Which note is home. The builder guesses it; the ear decides.
home_picker :: proc(r: ^Room) {
	names := key_uses_flats(r.song.key) ? LETTER_FLAT : LETTER_SHARP
	if d := stepper("Home", fmt.tprintf("%s %s", names[mod12(r.song.key.tonic)], r.song.key.minor ? "minor" : "major")); d != 0 {
		room_set_key(s, r.song.key.tonic + d, r.song.key.minor)
	}
	if ui.button(r.song.key.minor ? "Make it major" : "Make it minor", QUIET) {
		room_set_key(s, r.song.key.tonic, !r.song.key.minor)
	}
	if ui.button("Hear home", QUIET) {
		room_play(s, false)
		tonic := 48 + mod12(r.song.key.tonic)
		do_midi := r.song.key.minor ? tonic + 3 : tonic
		play_cadence(s, do_midi, r.song.key.minor ? -3 : 0, audio_now(&s.audio) + 0.1)
	}
}

// ---------------------------------------------------------------------------
// Singing freely
// ---------------------------------------------------------------------------

free_screen :: proc(a: ^app.App) {
	f := &s.free
	if f.do_midi == 0 {
		f.do_midi = clamp(int(s.settings.voice_note > 0 ? s.settings.voice_note : 55) - 4, 40, 72)
	}
	n := level_naming()
	if ui.div("flex h-full min-w-0 flex-1 flex-col") {
		if f.taking {
			ui.style().bg = ground_to(SUN)
		}
		if ui.div("shrink-0 px-7 pt-8 lg:px-11") {
			ui.text("Sing freely", "text-[40px] font-black leading-tight tracking-tight text-hedge")
			ui.text("Hear Do, sing anything around it, and read back the names of what you sang.", "mt-1 text-lg leading-snug text-muted")
		}
		PAGE :: 14
		if len(f.found) > 0 {
			pages := (len(f.found) - 1) / PAGE + 1
			f.page = clamp(f.page, 0, pages - 1)
			from := f.page * PAGE
			to := min(from + PAGE, len(f.found))
			// Notes sung far from Do belong to another octave of it
			mids := make([]f32, len(f.found), context.temp_allocator)
			for x, i in f.found {
				mids[i] = x.pitch - f32(f.do_midi)
			}
			octave := int((median(mids) + 144 + 2.5) / 12) * 12 - 144
			semis := make([]int, to - from, context.temp_allocator)
			beats := make([]f32, to - from, context.temp_allocator)
			for x, i in f.found[from:to] {
				semis[i] = int(x.pitch + 0.5) - f.do_midi - octave
				beats[i] = clamp((x.t1 - x.t0) * 2.5, 0.7, 2)
			}
			birds := birds_of(semis, beats, n)
			for &b, i in birds {
				x := f.found[from + i]
				off := (x.pitch - f32(int(x.pitch + 0.5))) * 100
				b.cents = off
				b.note = abs(off) < 20 ? "" : off < 0 ? "a bit low" : "a bit high"
			}
			chart("min-h-0 w-full flex-1", {birds = birds, lo = 0, hi = 7, home_name = degree_name(0, n.spelling == .Letters ? .Ti : n.spelling)})
			if pages > 1 {
				if ui.div("flex shrink-0 items-center justify-center gap-2") {
					if ui.button("Before", QUIET) {
						f.page -= 1
					}
					ui.text(fmt.tprintf("Page %d of %d", f.page + 1, pages), "px-2 text-base font-bold tabular-nums text-hedge")
					if ui.button("After", QUIET) {
						f.page += 1
					}
				}
			}
		} else {
			if ui.div("flex min-h-0 flex-1 items-center justify-center px-8") {
				ui.text(f.taking ? "Singing" : f.working ? "Listening back to you" : f.tried ? "No notes were found. Sing a little louder or closer to the microphone." : "Nothing shows while you sing. The names come when you stop.", "max-w-xl text-center text-2xl font-extrabold leading-snug text-hedge")
			}
		}
		if ui.div("flex shrink-0 flex-wrap items-center gap-3 px-7 pb-8 pt-4 lg:px-11") {
			if ui.button(f.taking ? "Stop" : len(f.found) > 0 ? "Sing again" : "Start singing", MAIN, f.working ? {.Disabled} : {}) && !f.working {
				free_take(s)
			}
			if !f.taking {
				if ui.button("Hear Do", QUIET) {
					audio_hush(&s.audio)
					audio_note(&s.audio, s.settings.instrument, f.do_midi, audio_now(&s.audio) + 0.05, 1.6)
				}
				if d := stepper("Do is", LETTER_SHARP[mod12(f.do_midi)]); d != 0 {
					f.do_midi = clamp(f.do_midi + d, 36, 76)
				}
				if len(f.take) > 0 && ui.button("Hear yourself", QUIET) {
					q := Round{take = f.take}
					report_play(s, &q, .Yourself)
				}
			}
		}
	}
	_ = a
}

// ---------------------------------------------------------------------------
// Options
// ---------------------------------------------------------------------------

@(private = "file")
row :: proc(title, about: string) {
	if ui.div("w-full shrink-0 lg:w-80") {
		ui.text(title, "text-lg font-extrabold text-hedge")
		if about != "" {
			ui.text(about, "text-base leading-snug text-muted")
		}
	}
}

options_screen :: proc(a: ^app.App) {
	o := &s.settings
	old := o^
	ROW :: "flex shrink-0 flex-wrap items-center gap-x-8 gap-y-2 border-b-2 border-seam py-4"
	if ui.div("flex h-full min-w-0 flex-1 flex-col overflow-y-auto px-7 py-8 lg:px-11") {
		ui.text("Options", "mb-3 text-[40px] font-black leading-tight tracking-tight text-hedge")
		if ui.div(ROW) {
			row("Do", o.do_mode == .Movable ? "Do is home, in every key. Best for training the ear." : "Do is always C, as in many conservatories.")
			if k := choice({"Moves with the key", "Always C"}, int(o.do_mode)); k >= 0 {
				o.do_mode = Do_Mode(k)
			}
		}
		if ui.div(ROW) {
			row("Names", "How the notes are written everywhere.")
			if k := choice({"Do Re Mi Ti", "Do Re Mi So Ti", "Dó Ré Mi Si", "1 2 3", "C D E"}, int(o.spelling)); k >= 0 {
				o.spelling = Spelling(k)
			}
		}
		if o.do_mode == .Movable {
			if ui.div(ROW) {
				row("Songs in minor", o.minor == .La_Based ? "Home is La. The half steps keep their names." : "Home stays Do, with Me, Le and Te.")
				if k := choice({"Rest on La", "Rest on Do"}, int(o.minor)); k >= 0 {
					o.minor = Minor_Mode(k)
				}
			}
		}
		if ui.div(ROW) {
			row("Mistakes", o.review_only ? "The level runs through. The review shows what slipped." : "A missed note comes back alone until it is right. Then the melody starts over.")
			if k := choice({"Correct right away", "Only in the review"}, o.review_only ? 1 : 0); k >= 0 {
				o.review_only = k == 1
			}
		}
		if ui.div(ROW) {
			row("Names while you sing", "Fewer names ask more of your ear.")
			if k := choice({"All", "Only the first", "None"}, int(o.show_names)); k >= 0 {
				o.show_names = Show_Names(k)
			}
		}
		if ui.div(ROW) {
			row("Sound", "What plays the notes for you.")
			names := INSTRUMENT_NAMES
			if k := choice({names[.Piano], names[.Electric], names[.Vibraphone], names[.Organ], names[.Voice]}, int(o.instrument)); k >= 0 {
				o.instrument = Instrument(k)
				audio_hush(&s.audio)
				t := audio_now(&s.audio) + 0.1
				base := clamp(int(o.voice_note > 0 ? o.voice_note : 57), 45, 72)
				for x, i in ([]int{0, 4, 7, 12}) {
					audio_note(&s.audio, o.instrument, base + x - 5, t + f64(i) * 0.32, 0.5)
				}
			}
		}
		if ui.div(ROW) {
			row("Loudness", "")
			ui.slider(&o.volume, 0, 1, "w-64")
		}
		if ui.div(ROW) {
			row("Tempo of the levels", "")
			at := o.slower > 1.4 ? 0 : o.slower > 1.1 ? 1 : o.slower < 0.9 ? 3 : 2
			if k := choice({"Very slow", "Slow", "Normal", "Quick"}, at); k >= 0 {
				slow := [4]f32{1.6, 1.25, 1, 0.8}
				o.slower = slow[k]
			}
		}
		if ui.div(ROW) {
			row("While you sing", "Use headphones with these, or the microphone hears them too.")
			if ui.div("flex flex-wrap gap-6") {
				switch_box(&o.drone, "Keep home sounding softly")
				switch_box(&o.pulse, "Tick the beat")
			}
		}
		if ui.div(ROW) {
			row("Microphone", "Recordings stay in memory and are gone when you leave the review.")
			mics := mic_names()
			names := make([]string, len(mics) + 1, context.temp_allocator)
			names[0] = "System default"
			at := 0
			for m, i in mics {
				names[i + 1] = m
				if m == o.microphone {
					at = i + 1
				}
			}
			if k := choice(names, at, "max-w-full"); k >= 0 {
				o.microphone = k == 0 ? "" : strings.clone(names[k])
			}
		}
		if ui.div(ROW) {
			row("Your easy note", o.voice_note > 0 ? "Every level starts around it." : "Not found yet. The first level finds it.")
			if o.voice_note > 0 {
				if d := stepper("", fmt.tprintf("%s%d", LETTER_SHARP[mod12(int(o.voice_note))], int(o.voice_note) / 12 - 1)); d != 0 {
					o.voice_note = clamp(o.voice_note + f32(d), 38, 76)
					audio_hush(&s.audio)
					audio_note(&s.audio, o.instrument, int(o.voice_note), audio_now(&s.audio) + 0.05, 0.9)
				}
			}
			if ui.button(o.voice_note > 0 ? "Find it again" : "Find it", QUIET) {
				level_open(&STEPS[0].levels[0])
				return
			}
		}
		if ui.div("flex shrink-0 flex-wrap items-center gap-x-8 gap-y-2 py-4") {
			row("Movement", "")
			switch_box(&o.reduce_motion, "Keep things still")
		}
	}
	if o.do_mode != old.do_mode || o.review_only != old.review_only || o.minor != old.minor || o.spelling != old.spelling || o.show_names != old.show_names || o.instrument != old.instrument || o.volume != old.volume || o.slower != old.slower || o.drone != old.drone || o.pulse != old.pulse || o.reduce_motion != old.reduce_motion || o.voice_note != old.voice_note || o.microphone != old.microphone {
		settings_save(o)
	}
	_ = a
}
