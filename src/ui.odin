package solfejonator

import "core:fmt"
import "core:math"
import ui "vinland:vui"
import "vinland:vui/app"

FOCUS :: " cursor-pointer focus-visible:outline-3 focus-visible:outline-offset-2 focus-visible:outline-hedge"
// The same ring for controls on the dark rail and in the blue row
FOCUS_DARK :: " focus-visible:outline-paper"
MAIN  :: "shrink-0 whitespace-nowrap rounded-lg bg-action px-5 py-2.5 text-base font-extrabold text-hedge hover:bg-action-hi active:bg-action disabled:opacity-50" + FOCUS
QUIET :: "shrink-0 whitespace-nowrap rounded-lg bg-leaf px-3 lg:px-4 py-2.5 text-base font-bold text-hedge hover:bg-seam active:bg-leaf disabled:opacity-50" + FOCUS
FIELD :: "w-full rounded-lg border-2 border-seam bg-paper px-3 py-2.5 text-base text-hedge placeholder:text-muted focus:border-here"

// A switch with its label; the label can be pressed as well
switch_box :: proc(value: ^bool, label: string, loc := #caller_location) -> (changed: bool) {
	if ui.div("flex items-center gap-2.5", loc = loc) {
		changed = ui.toggle(value)
		ui.text(label, "cursor-pointer text-base font-bold text-hedge")
		if n := ui.last(); n != nil && n.state != nil && n.state.clicked {
			value^ = !value^
			changed = true
		}
	}
	return
}

// One choice out of a few, as a row of joined buttons. Returns the new choice, or -1.
choice :: proc(options: []string, at: int, class := "") -> int {
	out := -1
	if ui.div(ui.cx("flex shrink-0 flex-wrap gap-1 rounded-lg bg-leaf p-1", class)) {
		for o, i in options {
			ui.key(i)
			if ui.button(o, "whitespace-nowrap rounded-md px-3 py-1.5 text-base font-bold text-hedge hover:bg-seam aria-selected:bg-hedge aria-selected:text-paper" + FOCUS, i == at ? {.Selected} : {}) {
				out = i
			}
		}
	}
	return out
}

frame :: proc(a: ^app.App) {
	now := a.ctx.time
	dt := s.last_time > 0 ? clamp(now - s.last_time, 0, 0.25) : 0
	s.last_time = now
	s.dt = f32(min(dt, 0.05))
	s.typing = false
	audio_tick(&s.audio, dt)
	s.audio.volume = s.settings.volume
	live := false
	if s.run.phase != .Off {
		live |= session_update(s)
	}
	live |= room_update(s)
	live |= free_update(s)
	if s.build.running {
		live = true
	}
	if s.build.done {
		s.build.done = false
		if s.build.problem == "" {
			say(s, "The song is ready")
			songs_scan(&s.songs, s.settings.library_dirs[:])
			s.adding = false
		}
	}
	if live {
		app.request_redraw(a)
	}

	if ui.div("flex h-full bg-ground text-hedge") {
		if s.run.phase != .Off {
			if s.run.phase == .Report {
				report_screen(a)
			} else {
				take_screen(a)
			}
		} else if s.room.open {
			room_screen(a)
		} else {
			rail()
			switch s.screen {
			case .Levels:  levels_screen(a)
			case .Songs:   songs_screen(a)
			case .Free:    free_screen(a)
			case .Options: options_screen(a)
			}
		}
	}
	if s.notice != "" {
		if s.notice_at == 0 {
			s.notice_at = now
		}
		left := 6 - (now - s.notice_at)
		if left <= 0 {
			delete(s.notice)
			s.notice = ""
		} else {
			a.ctx.wake_at = now + left
			if ui.div("pointer-events-none fixed inset-x-0 bottom-6 z-50 flex justify-center") {
				ui.text(s.notice, "max-w-xl rounded-lg bg-hedge px-5 py-3 text-base font-bold text-paper shadow-lg")
			}
		}
	}
	if s.keys_open {
		keys_sheet()
	}
}

rail :: proc() {
	if ui.div("flex h-full w-[84px] shrink-0 flex-col gap-1 bg-hedge px-3 py-7 lg:w-[220px] lg:px-5") {
		ui.text("Solfejonator", "mb-9 hidden px-3 text-[25px] font-black tracking-tight text-paper lg:block")
		items := [Screen]struct {
			name: string,
			icon: ui.Icon,
		} {
			.Levels  = {"Levels", IC.home},
			.Songs   = {"Songs", IC.musical_note},
			.Free    = {"Sing freely", IC.chat_bubble_left},
			.Options = {"Options", IC.adjustments_horizontal},
		}
		for it, screen in items {
			ui.key(int(screen))
			on := s.screen == screen
			if ui.div(ui.cx("flex flex-col items-center gap-1 rounded-lg px-1 py-2.5 lg:flex-row lg:gap-3 lg:px-3" + FOCUS + FOCUS_DARK, on ? "bg-action text-hedge" : "text-paper hover:bg-hedge-soft"), {.Focusable}) {
				ui.icon(it.icon, on ? "size-5 text-hedge" : "size-5 text-paper")
				ui.text(it.name, ui.cx("text-center text-[13px] leading-tight lg:text-lg", on ? "font-extrabold text-hedge" : "font-bold text-paper"))
				if ui.clicked() {
					go(screen)
				}
			}
		}
		ui.el("flex-1")
		if ui.button("Keys", "rounded-lg px-1 py-2 text-[13px] font-bold text-paper hover:bg-hedge-soft lg:px-3 lg:text-left lg:text-base" + FOCUS + FOCUS_DARK) {
			s.keys_open = true
		}
	}
}

go :: proc(screen: Screen) {
	if s.free.taking {
		free_take(s)
	}
	audio_hush(&s.audio)
	s.screen = screen
	if screen == .Songs {
		songs_scan(&s.songs, s.settings.library_dirs[:])
	}
}

// ---------------------------------------------------------------------------
// Levels
// ---------------------------------------------------------------------------

level_open :: proc(l: ^Level) {
	session_open(s, l)
	session_start(s)
}

levels_screen :: proc(a: ^app.App) {
	st := &STEPS[s.step]
	s.pick = clamp(s.pick, 0, len(st.levels) - 1)
	if ui.div("flex h-full w-[410px] shrink-0 flex-col overflow-y-auto px-6 py-8 lg:w-[490px] lg:pl-11 lg:pr-7") {
		if ui.div("flex items-center gap-2") {
			if ui.div("-ml-2 rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, s.step == 0 ? {.Disabled} : {.Focusable}) {
				ui.icon(IC.chevron_left, "size-6 text-hedge")
				if ui.clicked() && s.step > 0 {
					step_go(-1)
				}
			}
			ui.text(fmt.tprintf("Step %d of %d", s.step + 1, len(STEPS)), "whitespace-nowrap text-base font-bold tabular-nums text-muted")
			if ui.div("rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, s.step == len(STEPS) - 1 ? {.Disabled} : {.Focusable}) {
				ui.icon(IC.chevron_right, "size-6 text-hedge")
				if ui.clicked() && s.step < len(STEPS) - 1 {
					step_go(1)
				}
			}
			if ui.div("ml-auto flex items-end gap-1") {
				for x, i in STEPS {
					ui.key(i)
					done := 0
					for l in x.levels {
						done += progress_done(&s.progress, l.id) ? 1 : 0
					}
					if ui.div(ui.cx("flex h-6 w-3.5 items-end rounded-sm bg-seam hover:bg-muted" + FOCUS, i == s.step ? "ring-2 ring-hedge" : ""), {.Focusable}) {
						ui.el("w-full rounded-sm bg-hedge")
						ui.last_style().height = ui.pct(100 * f32(done) / f32(len(x.levels)))
						if ui.clicked() {
							s.step = i
							s.pick = first_open(i)
						}
					}
				}
			}
		}
		ui.text(st.title, "mt-2 text-[34px] font-black leading-tight tracking-tight text-hedge lg:text-[40px]")
		ui.text(st.about, "mb-5 mt-1 max-w-prose text-lg leading-snug text-muted")
		for &l, i in st.levels {
			ui.key(l.id)
			on := i == s.pick
			if ui.div(ui.cx("group -mx-4 flex shrink-0 items-center gap-3 rounded-xl px-4 py-3.5" + FOCUS, on ? "my-1 bg-here py-4" : "hover:bg-leaf"), {.Focusable}) {
				rec := progress_of(&s.progress, l.id)
				ui.text(l.title, ui.cx("min-w-0 flex-1 text-[21px] font-extrabold leading-tight", on ? "text-paper" : "text-hedge"))
				if progress_done(&s.progress, l.id) {
					ui.icon(IC.check, on ? "size-6 text-paper" : "size-6 text-hedge")
				}
				if on {
					if ui.button(progress_done(&s.progress, l.id) ? "Again" : "Start", MAIN + FOCUS_DARK + " -my-1") {
						level_open(&l)
					}
				} else {
					ui.text(fmt.tprintf("%d min", level_minutes(&l)), "text-base font-bold tabular-nums text-muted")
				}
				if ui.double_clicked() {
					level_open(&l)
				} else if ui.clicked() {
					s.pick = i
				}
			}
		}
		if len(s.progress.levels) >= 4 {
			ui.el("my-4 h-0.5 shrink-0 bg-seam")
			if ui.div("flex shrink-0 items-center gap-4 pb-2") {
				if ui.div("min-w-0 flex-1") {
					ui.text("Daily mix", "text-[21px] font-extrabold text-hedge")
					ui.text("Eight rounds of what you have met, weak notes first.", "text-base text-muted")
				}
				if ui.button("Start mix", QUIET) {
					level_open(&MIX_LEVEL)
				}
			}
		}
	}
	// The wires: this level's notes at their height
	if ui.div("flex h-full min-w-0 flex-1 flex-col") {
		l := &st.levels[s.pick]
		notes := level_notes(l)
		shown := birds_of(notes, nil, level_naming())
		if len(notes) == 0 {
			// Any note will do here, so it has no name yet
			shown = birds_of([]int{4}, nil, level_naming())
			shown[0].name = ""
		}
		chart("min-h-0 w-full flex-1", {birds = shown, ladder = true, home = l.home, home_name = "", lo = l.home, hi = l.home + 7})
		if ui.div("flex shrink-0 flex-col items-start gap-3 px-6 pb-7 pt-2 lg:flex-row lg:items-end lg:gap-6 lg:px-10 lg:pb-9") {
			ui.text(l.how, "max-w-[34rem] text-lg font-bold leading-snug text-hedge lg:flex-1 lg:text-xl")
			if len(notes) > 0 {
				if ui.button("Hear these notes", QUIET) {
					hear_notes(l, notes)
				}
			}
		}
	}
	_ = a
}

step_go :: proc(by: int) {
	s.step = clamp(s.step + by, 0, len(STEPS) - 1)
	s.pick = first_open(s.step)
}

first_open :: proc(step: int) -> int {
	for l, i in STEPS[step].levels {
		if !progress_done(&s.progress, l.id) {
			return i
		}
	}
	return 0
}

level_naming :: proc() -> Naming {
	return naming(&s.settings)
}

// The different notes of a level, low to high
level_notes :: proc(l: ^Level) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	add :: proc(out: ^[dynamic]int, v: int) {
		for x, i in out {
			if x == v {
				return
			}
			if x > v {
				inject_at(out, i, v)
				return
			}
		}
		append(out, v)
	}
	if l.kind == .Match || l.kind == .Hold || l.kind == .Comfort {
		return nil
	}
	for t in l.tones {
		add(&out, t)
	}
	for n in l.tune {
		add(&out, n.semis)
	}
	return out[:]
}

hear_notes :: proc(l: ^Level, notes: []int) {
	audio_hush(&s.audio)
	q := Round{semis = notes, beat = 0.55, do_midi = clamp(int(s.settings.voice_note > 0 ? s.settings.voice_note : 55) - (notes[0] + notes[len(notes) - 1]) / 2, 40, 76)}
	beats := make([]f32, len(notes), context.temp_allocator)
	for &b in beats {
		b = 1
	}
	q.beats = beats
	play_pattern(s, &q, audio_now(&s.audio) + 0.1)
	_ = l
}

// ---------------------------------------------------------------------------
// A level being sung
// ---------------------------------------------------------------------------

PHASE_WORDS := [Phase]string {
	.Off     = "",
	.Ready   = "Ready?",
	.Listen  = "Listen",
	.Think   = "Hear it inside",
	.Sing    = "Your turn",
	.Answer  = "What was it?",
	.Echo    = "This is how it sounds",
	.Check   = "Listening back",
	.Working = "Listening back to you",
	.Report  = "",
}

take_screen :: proc(a: ^app.App) {
	r := &s.run
	q := session_round(r)
	if s.shown_phase != r.phase {
		s.shown_phase = r.phase
		s.phase_at = a.ctx.time
		if r.phase == .Sing {
			s.heard = false
		}
	}
	// Checking a take is mostly a blink: then the turn stays on screen until something follows
	phase := r.phase
	brief := phase == .Check && a.ctx.time - s.phase_at < 0.6
	ground := ground_to(phase == .Think ? DUSK : phase == .Sing || brief ? SUN : GROUND)
	tell := q.kind == .Tell
	if ui.div("flex h-full w-full flex-col") {
		ui.style().bg = ground
		if ui.div("flex shrink-0 items-center gap-5 px-8 pt-6") {
			ui.text(r.level.title, "text-2xl font-black tracking-tight text-hedge")
			if len(r.rounds) > 1 {
				ui.text(fmt.tprintf("Round %d of %d", r.at + 1, len(r.rounds)), "text-lg font-bold tabular-nums text-muted")
			}
			ui.el("flex-1")
			if ui.button("Leave", QUIET) {
				session_close(s)
				return
			}
		}
		if r.mic_error {
			if ui.div("flex flex-1 flex-col items-center justify-center gap-4 px-8") {
				ui.text("The microphone could not be opened", "text-3xl font-black text-hedge")
				ui.text("Plug one in or choose another one in Options. Another program may be using it alone.", "max-w-xl text-center text-lg text-hedge")
				if ui.div("flex gap-3") {
					if ui.button("Try again", MAIN) {
						session_start(s)
					}
					if ui.button("Open Options", QUIET) {
						session_close(s)
						go(.Options)
						return
					}
				}
			}
			return
		}
		// Birds above, the hint in the middle, buttons below. None of them moves during a level.
		high := a.ctx.viewport.y
		board := max(high * 0.43, 290)
		if tell {
			board = min(board, high - 370)
		}
		if ui.div("flex w-full shrink-0 flex-col") {
			ui.style().height = ui.px(board)
			take_board(q, ground)
		}
		take_hint(phase, brief)
		if tell {
			tell_answers(q)
		}
		ui.el("min-h-0 flex-1")
		if ui.div("flex shrink-0 items-center gap-3 px-8 pb-7") {
			if can_move_on(r) {
				if ui.button("Move on", QUIET) {
					session_move_on(s)
					return
				}
			}
			ui.el("flex-1")
			// The same buttons in the same place all the time; the ones without a use now are pale
			STEADY :: " transition-opacity duration-500"
			again := phase == .Listen || phase == .Think || phase == .Sing || phase == .Answer
			if ui.button("Hear it again", QUIET + STEADY, again ? {} : {.Disabled}) && again {
				if phase == .Answer {
					audio_hush(&s.audio)
					t := audio_now(&s.audio) + 0.15
					audio_note(&s.audio, s.settings.instrument, q.do_midi + q.home, t, 0.8)
					play_pattern(s, q, t + 1)
				} else {
					round_play(s)
				}
			}
			if tell {
				some := phase == .Answer && len(q.chosen) > 0
				if ui.button("Undo", QUIET + STEADY, some ? {} : {.Disabled}) && some {
					session_unanswer(s)
				}
			} else if phase == .Ready {
				if ui.button("Go on", MAIN) {
					session_resume(s)
				}
			} else {
				if ui.button("Done", MAIN + STEADY, phase == .Sing ? {} : {.Disabled}) && phase == .Sing {
					sing_done(s)
				}
			}
		}
	}
}

// Two lines that never move: what to do, and why
take_hint :: proc(phase: Phase, brief: bool) {
	r := &s.run
	q := session_round(r)
	word := PHASE_WORDS[brief ? .Sing : phase]
	line := ""
	#partial switch phase {
	case .Listen, .Think, .Ready, .Answer:
		line = r.message
		if line == "" && (q.kind == .Match || q.kind == .Hold || q.kind == .Comfort) {
			line = plain_task(q.kind)
		}
	case .Sing:
		// Once heard, heard: a light that follows the voice would blink with every breath
		s.heard ||= mic_hears(&s.audio.mic)
		line = s.heard ? "The microphone hears you" : q.kind == .Match || q.kind == .Hold || q.kind == .Comfort ? plain_task(q.kind) : "Waiting for your voice"
	case .Check:
		line = brief ? string(s.line.now[:s.line.now_n]) : ""
	}
	if ui.div("flex h-[104px] w-full shrink-0 flex-col items-center justify-center gap-2.5 px-8") {
		fader(&s.word, word, "h-12 text-center text-[44px] font-black leading-none tracking-tight text-hedge")
		fader(&s.line, line, "h-8 truncate text-center text-xl font-bold leading-8 text-hedge")
	}
}

plain_task :: proc(kind: Level_Kind) -> string {
	return kind == .Comfort ? "Any note that feels easy, on “ah”" : kind == .Hold ? "One long “ah”, soft and even" : "The same note, on “ah”"
}

take_board :: proc(q: ^Round, ground: ui.Color) {
	r := &s.run
	kind := q.kind
	s.take_birds.glide = true
	if kind == .Echo || kind == .Names || kind == .Tune {
		birds := birds_of(q.semis, q.beats, level_naming())
		if r.drilling {
			// The feathers it wore in the melody
			birds[0].name = r.drill_name
			birds[0].step = r.drill_step
		}
		now := audio_now(&s.audio)
		for &b, i in birds {
			switch s.settings.show_names {
			case .All:
			case .First: b.name = i == 0 ? b.name : ""
			case .None:  b.name = ""
			}
			// While it plays, the bird that sounds opens its beak. Never while the learner sings.
			if r.phase == .Listen || r.phase == .Echo {
				t0, t1 := round_note_time(q, i, r.ends - (r.phase == .Echo ? 0.5 : 0))
				b.singing = now >= t0 && now < t1 && (r.phase == .Echo || kind != .Names)
			}
		}
		chart("min-h-0 w-full flex-1", {birds = birds, home = q.home, lo = q.home, hi = q.home + 5, home_name = home_word(q), ground = ground, live = &s.take_birds})
	} else if kind == .Home {
		// Only the way home: the pattern itself is for the ear
		show := []int{q.want[0]}
		chart("min-h-0 w-full flex-1", {birds = birds_of(show, nil, level_naming()), home = q.home, lo = q.home - 2, hi = q.home + 7, ground = ground, live = &s.take_birds})
	} else if kind == .Tell {
		tell_board(q)
	} else {
		s.beak = ease(s.beak, r.phase == .Listen && kind != .Comfort ? 1 : 0, 6)
		if ui.div("flex min-h-0 flex-1 flex-col items-center justify-end") {
			ui.canvas("h-56 w-80", proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
				y := r.y + r.h * 0.78
				pts: [17][2]f32
				for &p, i in pts {
					u := f32(i) / 16
					p = {r.x + r.w * u, y + 30 * u * (1 - u)}
				}
				ui.draw_polyline(ctx, pts[:], HEDGE, 3)
				draw_bird(ctx, {r.x + r.w / 2, y + 7}, 58, PLUMAGE[4], s.beak)
			})
		}
	}
}

home_word :: proc(q: ^Round) -> string {
	return s.settings.show_names == .None ? "" : degree_name(q.home, s.settings.spelling == .Letters ? .Ti : s.settings.spelling)
}

// Start and end of note i when the pattern ends at clock second `end`
round_note_time :: proc(q: ^Round, i: int, end: f64) -> (f64, f64) {
	total, before: f64
	for b, k in q.beats {
		d := f64(b) * q.beat
		total += d
		if k < i {
			before += d
		}
	}
	t := end - total + before
	return t, t + f64(q.beats[i]) * q.beat * 0.94
}

tell_tones :: proc(q: ^Round) -> []int {
	l := s.run.level
	if l.kind == .Mix {
		for &st in STEPS {
			for &x in st.levels {
				if x.kind != .Tell {
					continue
				}
				all := true
				for w in q.want {
					found := false
					for t in x.tones {
						found ||= t == w
					}
					all &&= found
				}
				if all {
					return x.tones
				}
			}
		}
	}
	return l.tones
}

tell_board :: proc(q: ^Round) {
	tones := tell_tones(q)
	n := level_naming()
	if ui.div("relative min-h-0 w-full flex-1") {
		chart("absolute inset-0", {birds = birds_of(tones, nil, n), ladder = true, home = q.home, lo = q.home, hi = q.home + 7, ground = s.ground})
		// One column to press per bird; the padding is the chart's own
		if ui.div("absolute inset-0 flex pl-[52px] pr-[26px]") {
			for t, i in tones {
				ui.key(i)
				if ui.div("h-full min-w-0 flex-1 rounded-xl hover:bg-white/35" + FOCUS, s.run.phase == .Answer ? {.Focusable} : {.Disabled}) {
					if ui.clicked() {
						session_answer(s, t)
					}
				}
			}
		}
	}
}

tell_answers :: proc(q: ^Round) {
	n := level_naming()
	names := make([]string, len(q.chosen), context.temp_allocator)
	for c, i in q.chosen {
		names[i] = birds_of(q.chosen[i:i + 1], nil, n)[0].name
	}
	queue("h-28 w-full shrink-0", {names = names, semis = q.chosen[:], count = len(q.want)})
}

// Octave in words, for lists where height cannot show it
tone_label :: proc(semis: int, name: string) -> string {
	return semis < 0 ? fmt.tprintf("low %s", name) : semis >= 12 ? fmt.tprintf("high %s", name) : name
}

// ---------------------------------------------------------------------------
// The review
// ---------------------------------------------------------------------------

report_screen :: proc(a: ^app.App) {
	r := &s.run
	p := &r.report
	n := level_naming()
	song := r.level == &SONG_LEVEL
	if ui.div("flex h-full w-full") {
		if ui.div("flex h-full w-[372px] shrink-0 flex-col px-6 py-8 lg:w-[440px] lg:px-9") {
			if ui.div("-mr-3 flex min-h-0 flex-1 flex-col overflow-y-auto pr-5") {
			ui.text(p.headline, "text-[34px] font-black leading-tight tracking-tight text-hedge lg:text-[38px]")
			ui.text(song ? s.room.song.info.title : r.level.title, "mt-1 text-lg font-bold text-muted")
			if r.fresh_best {
				ui.text("Your best so far on this level.", "mt-1 text-lg font-bold text-here")
			}
			if p.after != "" {
				ui.text(p.after, "mt-2 text-lg font-bold leading-snug text-hedge")
			}
			ui.text(p.advice, "mt-3 text-xl font-bold leading-snug text-hedge")
			if len(p.lines) > 0 && r.level.kind != .Match && r.level.kind != .Hold {
				if ui.div("mt-6 flex flex-col") {
					#reverse for l, i in p.lines {
						ui.key(i)
						if ui.div("flex items-center gap-3 border-b-2 border-seam py-2") {
							name := asked_names(r, l.semis, n)
							ui.el("size-3.5 shrink-0 rounded-full")
							ui.last_style().bg = PLUMAGE[asked_step(r, l.semis)].body
							ui.text(name, "w-20 shrink-0 text-lg font-black text-hedge")
							ui.text(fmt.tprintf("%d of %d", l.in_tune, l.tries), "w-[76px] shrink-0 whitespace-nowrap text-lg font-bold tabular-nums text-hedge")
							ui.text(what_happened(r, l, n), "min-w-0 text-base font-bold leading-tight text-muted")
						}
					}
				}
			}
			}
			if ui.div("flex shrink-0 gap-2 pt-5 lg:gap-3") {
				if song {
					if ui.button("Back to the song", MAIN) {
						session_close(s)
						return
					}
				} else {
					passed := session_passed(r)
					again := r.level.kind == .Tell || r.level.kind == .Mix ? "Try it again" : "Sing it again"
					if ui.button(passed ? "Next level" : again, MAIN + " max-lg:px-3.5 max-lg:text-[15px]") {
						if passed {
							report_next()
						} else {
							level_open(r.level)
						}
						return
					}
					if ui.button(passed ? again : "Next level", QUIET + " max-lg:px-2.5 max-lg:text-[15px]") {
						if passed {
							level_open(r.level)
						} else {
							report_next()
						}
						return
					}
					if ui.button("All levels", QUIET + " max-lg:px-2.5 max-lg:text-[15px]") {
						session_close(s)
						levels_home()
						return
					}
				}
			}
		}
		// Round by round
		if ui.div("flex min-h-0 min-w-0 flex-1 flex-col bg-ground") {
			if p.silent {
				return
			}
			q := &r.rounds[clamp(r.seen, 0, len(r.rounds) - 1)]
			if r.level.kind == .Comfort {
				if ui.div("flex flex-1 flex-col items-center justify-center gap-2") {
					ui.text(LETTER_SHARP[mod12(int(p.voice + 0.5))], "text-8xl font-black text-hedge")
					ui.text("is where your voice rests", "text-2xl font-bold text-hedge")
				}
				return
			}
			chart("min-h-0 w-full flex-1", {birds = review_birds(q, n), home = q.home, lo = q.home, hi = q.home + 5, home_name = home_word(q)})
			ui.canvas("h-9 w-full shrink-0", q.kind == .Tell ? key_tell : key_sung)
			if ui.div("flex shrink-0 items-center gap-1 px-4 pb-8 pt-2 lg:gap-3 lg:px-9") {
				if ui.div("rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, r.seen == 0 ? {.Disabled} : {.Focusable}) {
					ui.icon(IC.chevron_left, "size-7 text-hedge")
					if ui.clicked() {
						review_go(-1)
					}
				}
				ui.text(fmt.tprintf("%s %d of %d", song ? "Phrase" : "Round", r.seen + 1, len(r.rounds)), "shrink-0 whitespace-nowrap text-base font-bold tabular-nums text-hedge lg:text-lg")
				if ui.div("rounded-md p-1.5 hover:bg-leaf disabled:opacity-30" + FOCUS, r.seen == len(r.rounds) - 1 ? {.Disabled} : {.Focusable}) {
					ui.icon(IC.chevron_right, "size-7 text-hedge")
					if ui.clicked() {
						review_go(1)
					}
				}
				ui.el("flex-1")
				narrow := a.ctx.viewport.x < 1024
				HEAR :: QUIET + " max-lg:px-3 max-lg:text-[15px]"
				if narrow {
					ui.text("Hear", "text-[15px] font-bold text-hedge")
				}
				if ui.button(narrow ? "melody" : "Hear the melody", HEAR) {
					report_play(s, q, .Melody)
				}
				if len(q.take) > 0 {
					if ui.button(narrow ? "yourself" : "Hear yourself", HEAR) {
						report_play(s, q, .Yourself)
					}
					if ui.button(narrow ? "both" : "Hear both", HEAR) {
						report_play(s, q, .Both)
					}
				}
			}
		}
	}
	_ = a
}

// The name a note was asked by; both of them when it was asked going up and going down
asked_names :: proc(r: ^Session, semis: int, n: Naming) -> string {
	first, second: string
	for &q in r.rounds {
		for b in birds_of(q.want, nil, n) {
			if b.semis != semis || b.name == first {
				continue
			}
			if first == "" {
				first = b.name
			} else {
				second = b.name
			}
		}
	}
	if first == "" {
		first = birds_of([]int{semis}, nil, n)[0].name
	}
	return second != "" ? fmt.tprintf("%s, %s", first, second) : tone_label(semis, first)
}

asked_step :: proc(r: ^Session, semis: int) -> int {
	for &q in r.rounds {
		for b in birds_of(q.want, nil, {}) {
			if b.semis == semis {
				return b.step
			}
		}
	}
	return degree_step(semis)
}

// One line about a note: what it turned into, else which way it leans
what_happened :: proc(r: ^Session, l: Tone_Line, n: Naming) -> string {
	times :: proc(k: int) -> string {
		return k == 1 ? "once" : k == 2 ? "twice" : fmt.tprintf("%d times", k)
	}
	went: [128]int
	missing := 0
	for &q in r.rounds {
		for w, i in q.want {
			if w != l.semis {
				continue
			}
			to := w
			if q.kind == .Tell {
				to = i < len(q.chosen) ? q.chosen[i] : w
			} else if i < len(q.grade.notes) {
				if x := q.grade.notes[i]; x.verdict == .Missing {
					missing += 1
				} else if x.verdict == .Other {
					to = nearest_midi(x) - q.do_midi
				}
			} else {
				missing += 1
			}
			if to != w {
				went[clamp(to + 64, 0, 127)] += 1
			}
		}
	}
	best := 0
	for c, i in went {
		if c > went[best] {
			best = i
		}
	}
	switch {
	case went[best] > 0:
		return fmt.tprintf("%s as %s", times(went[best]), tone_label(best - 64, birds_of([]int{best - 64}, nil, n)[0].name))
	case missing > 0:
		return fmt.tprintf("%s not sung", times(missing))
	case len(l.errs) == 0:
		return ""
	case abs(l.lean) < 12:
		return "steady"
	}
	return fmt.tprintf("%s %s", abs(l.lean) < 25 ? "a touch" : abs(l.lean) < 50 ? "a little" : "too", l.lean < 0 ? "low" : "high")
}

// What the drawings of the review mean
key_sung :: proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
	key_draw(ctx, r, true)
}

key_tell :: proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
	key_draw(ctx, r, false)
}

@(private = "file")
key_draw :: proc(ctx: ^ui.Context, r: ui.Rect, sung: bool) {
	SIZE :: 15
	x := r.x + (r.w > 600 ? 36 : 18)
	y := r.y + r.h - 9
	word :: proc(ctx: ^ui.Context, x: ^f32, y: f32, text: string) {
		st := ui.Style{font_family = "sans", font_size = SIZE, font_weight = 700}
		w := ui.measure_string(&ctx.fonts, &ctx.theme, text, &st)
		ui.draw_text(ctx, {x^ + w / 2, y}, text, SIZE, HEDGE, "Nunito Sans", 700)
		x^ += w + 22
	}
	p := PLUMAGE[0]
	pale := GROUND + (p.body - GROUND) * 0.3
	draw_bird(ctx, {x + 12, y + 2}, 11, {pale, pale}, 0, true)
	x += 32
	word(ctx, &x, y, "where it belongs")
	draw_bird(ctx, {x + 12, y + 2}, 11, p)
	x += 32
	word(ctx, &x, y, sung ? "where you sang" : "your answer")
	if sung {
		pts: [13][2]f32
		for &q, i in pts {
			q = {x + f32(i) * 2.4, y - 5 + 4 * math.sin(f32(i) * 1.0)}
		}
		col := p.wing
		col.a = 0.55
		ui.draw_polyline(ctx, pts[:], col, 3)
		x += 38
		word(ctx, &x, y, "your voice")
	}
}

review_go :: proc(by: int) {
	audio_hush(&s.audio)
	s.run.seen = clamp(s.run.seen + by, 0, len(s.run.rounds) - 1)
}

report_next :: proc() {
	_, si, li := level_by_id(s.run.level.id)
	session_close(s)
	if si < 0 {
		levels_home()
		return
	}
	s.step = si
	s.pick = li + 1
	if s.pick >= len(STEPS[si].levels) {
		s.step = min(si + 1, len(STEPS) - 1)
		s.pick = si + 1 < len(STEPS) ? 0 : li
	}
	level_open(&STEPS[s.step].levels[s.pick])
}

levels_home :: proc() {
	s.screen = .Levels
	s.step, s.pick = progress_next(&s.progress)
}

// Where the notes should have been, pale, and where they were
review_birds :: proc(q: ^Round, n: Naming) -> []Bird {
	base := birds_of(q.want, q.kind == .Home ? nil : q.beats, n)
	if q.kind == .Match || q.kind == .Hold {
		base[0].name = "ah"
	}
	out := make([dynamic]Bird, context.temp_allocator)
	for b, i in base {
		if q.kind != .Tell && i < len(q.grade.notes) && q.grade.notes[i].verdict == .In_Tune && abs(q.grade.notes[i].cents) < 25 {
			continue // it stands where it should
		}
		if q.kind == .Tell && i < len(q.chosen) && q.chosen[i] == q.want[i] {
			continue
		}
		g := b
		g.ghost = true
		append(&out, g)
	}
	for b, i in base {
		if q.kind == .Tell {
			if i >= len(q.chosen) {
				continue
			}
			x := b
			mine := birds_of(q.chosen[i:i + 1], nil, n)[0]
			x.semis, x.name, x.step = mine.semis, mine.name, mine.step
			if q.chosen[i] != q.want[i] {
				x.note = fmt.tprintf("it was %s", b.name)
			}
			append(&out, x)
			continue
		}
		note := i < len(q.grade.notes) ? q.grade.notes[i] : Sung{verdict = .Missing}
		if note.verdict == .Missing {
			x := b
			x.ghost = true
			x.note = "not sung"
			append(&out, x)
			continue
		}
		x := b
		x.cents = note.cents
		switch note.verdict {
		case .In_Tune: x.note = abs(note.cents) < 25 ? "in tune" : note.cents < 0 ? "a bit low, fine" : "a bit high, fine"
		case .Near:    x.note = note.cents < 0 ? "too low" : "too high"
		case .Other:
			other := nearest_midi(note) - q.do_midi
			switch {
			case other == b.semis:
				x.note = note.cents < 0 ? "too low" : "too high"
			case mod12(other - b.semis) == 0:
				x.note = other < b.semis ? "an octave low" : "an octave high"
			case:
				x.note = fmt.tprintf("sounds like %s", birds_of([]int{other}, nil, n)[0].name)
			}
		case .Missing:
		}
		x.over = note.cents > 50 && note.cents < 500
		// The voice itself, squeezed into the place of the note
		trace := make([dynamic][2]f32, context.temp_allocator)
		f0, f1 := int(note.t0 * PITCH_FPS), int(note.t1 * PITCH_FPS)
		for f := f0; f < f1 && f < len(q.track.midi); f += max((f1 - f0) / 60, 1) {
			if m := q.track.midi[f]; m > 0 {
				u := f32(f - f0) / f32(max(f1 - f0, 1))
				y := m - f32(q.grade.octave + 12 * note.folded) - f32(q.do_midi)
				if abs(y - f32(b.semis) - note.cents / 100) < 0.9 {
					append(&trace, [2]f32{b.x + (u - 0.5) * b.wide * 0.8, y})
				}
			}
		}
		x.trace = trace[:]
		append(&out, x)
	}
	return out[:]
}

keys_sheet :: proc() {
	KEYS := [][2]string {
		{"Space", "Start, or finish singing early. In a song: play and pause"},
		{"Up  Down", "Choose a level or a song"},
		{"Left  Right", "Step before or after. In a review: round. In a song: phrase"},
		{"Enter", "Open what is chosen"},
		{"R", "Start the round again. In a song: record a take"},
		{"H", "Review: hear the melody"},
		{"Y", "Review: hear yourself"},
		{"B", "Review: hear both together"},
		{"1 to 9", "Name a note"},
		{"Backspace", "Take back a name"},
		{"N", "Move on, after three misses in a round"},
		{"L", "Song: stay on this phrase"},
		{"G", "Song: original singer off, quiet, full"},
		{"[  ]", "Song: slower, faster"},
		{"-  =", "Song: lower, higher"},
		{"Esc", "Go back"},
	}
	if ui.div("fixed inset-0 z-40 flex items-center justify-center bg-hedge/60 p-6") {
		if ui.clicked_self() {
			s.keys_open = false
		}
		if ui.div("flex max-h-full w-full max-w-2xl flex-col overflow-y-auto rounded-2xl bg-ground px-8 py-7") {
			if ui.div("mb-4 flex items-center") {
				ui.text("Keys", "flex-1 text-3xl font-black text-hedge")
				if ui.button("Close", QUIET) {
					s.keys_open = false
				}
			}
			for k in KEYS {
				ui.key(k[0])
				if ui.div("flex gap-5 border-b-2 border-seam py-2 last:border-0") {
					ui.text(k[0], "w-32 shrink-0 text-lg font-black text-hedge")
					ui.text(k[1], "text-lg text-hedge")
				}
			}
		}
	}
}
