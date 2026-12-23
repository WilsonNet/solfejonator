package solfejonator

import "core:fmt"
import "core:math"
import "core:strings"
import "core:math/rand"
import "core:sync"
import "core:thread"

// ---------------------------------------------------------------------------
// One visit to a level: listen, picture it, sing; round after round; then the review.
// Nothing about the learner's pitch is worked out before the last round is over, so there is
// nothing the screen could give away.
// ---------------------------------------------------------------------------

Phase :: enum u8 {
	Off,
	Ready,   // the level explains itself
	Listen,
	Think,   // silence to hear it inside
	Sing,
	Answer,  // Tell: pick the names
	Echo,    // the answer sounds, after the learner was done
	Working,
	Report,
}

Round :: struct {
	kind:    Level_Kind,
	semis:   []int, // what sounds, as distances above Do
	beats:   []f32,
	targets: []Target, // what the learner should sing
	want:    []int,    // the same as distances above Do
	do_midi: int,
	home:    int,
	beat:    f64,
	take:    []f32,
	track:   Pitch_Track,
	grade:   Grade,
	chosen:  [dynamic]int, // Tell: distances picked
}

Tone_Line :: struct {
	semis:   int,
	tries:   int,
	in_tune: int,
	lean:    f32, // median cents over the notes that were near
	errs:    [dynamic]f32,
}

Report :: struct {
	asked, in_tune, heard: int,
	share:    f32,
	lean:     f32,
	wobble:   f32,
	silent:   bool, // the microphone picked up nothing
	lines:    [dynamic]Tone_Line,
	headline: string,
	advice:   string,
	voice:    f32, // Comfort: the note found
	repeat:   string, // the level worth doing next, "" = go on
}

Session :: struct {
	level:     ^Level,
	phase:     Phase,
	rounds:    []Round,
	at:        int, // round being played
	ends:      f64, // audio clock at which the phase is over
	sing_from: f64,
	listen_at: f64,
	seen:      int, // round shown in the review
	report:    Report,
	worker:    ^thread.Thread,
	worked:    bool, // set by the worker
	mic_error: bool,
	fresh_best: bool,
}

session_open :: proc(s: ^State, level: ^Level) {
	session_close(s)
	s.run.level = level
	s.run.phase = .Ready
	s.run.rounds = make_rounds(s, level)
}

session_close :: proc(s: ^State) {
	r := &s.run
	if r.worker != nil {
		thread.join(r.worker)
		thread.destroy(r.worker)
	}
	audio_drop_takes(&s.audio)
	audio_hush(&s.audio)
	mic_close(&s.audio.mic)
	rounds_free(r.rounds)
	report_free(&r.report)
	r^ = {}
}

@(private = "file")
rounds_free :: proc(rounds: []Round) {
	for &q in rounds {
		delete(q.semis)
		delete(q.beats)
		delete(q.targets)
		delete(q.want)
		delete(q.take)
		delete(q.chosen)
		pitch_track_destroy(&q.track)
		grade_destroy(&q.grade)
	}
	delete(rounds)
}

@(private = "file")
report_free :: proc(p: ^Report) {
	for &l in p.lines {
		delete(l.errs)
	}
	delete(p.lines)
	delete(p.headline)
	delete(p.advice)
	p^ = {}
}

// Where Do goes so that the pattern sits around the learner's easy note
@(private = "file")
place_do :: proc(s: ^State, lo, hi: int) -> int {
	voice := s.settings.voice_note > 0 ? s.settings.voice_note : 55
	return clamp(int(math.round(voice - f32(lo + hi) / 2)), 36 - min(lo, 0), 84 - max(hi, 0))
}

@(private = "file")
bounds :: proc(v: []int) -> (lo, hi: int) {
	lo, hi = v[0], v[0]
	for x in v {
		lo = min(lo, x)
		hi = max(hi, x)
	}
	return
}

make_rounds :: proc(s: ^State, level: ^Level) -> []Round {
	weights := progress_weights(&s.progress)
	slower := f64(s.settings.slower)
	if level.kind == .Tune {
		return tune_rounds(s, level)
	}
	out := make([]Round, level.rounds)
	keys := [3]int{0, 2, -2}
	rand.shuffle(keys[:])
	for &q, i in out {
		l := level
		if level.kind == .Mix {
			l = mix_source(s, i)
		}
		q.kind = l.kind
		q.beat = l.beat * slower
		q.home = l.home
		if l.kind == .Comfort {
			q.targets = make([]Target, 0)
			continue
		}
		lo, hi := bounds(l.tones)
		// Another key every other round: the names belong to the scale, not to a pitch
		q.do_midi = place_do(s, lo, hi) + (level.apart ? 0 : keys[(i / 2) % 3])
		n := l.shortest + (l.longest > l.shortest ? int(rand.int31_max(i32(l.longest - l.shortest + 1))) : 0)
		if level.kind != .Mix && level.rounds > 1 && l.longest > l.shortest {
			// Short ones first
			n = l.shortest + (l.longest - l.shortest + 1) * i / level.rounds
		}
		#partial switch l.kind {
		case .Match, .Hold:
			q.semis = make([]int, 1)
			for {
				q.semis[0] = rand.choice(l.tones)
				if i == 0 || len(l.tones) < 2 || q.semis[0] + q.do_midi != out[i - 1].semis[0] + out[i - 1].do_midi {
					break
				}
			}
		case .Home:
			q.semis = make_pattern(l.tones, n, l.leap, l.home, nil, false)
			// It has to stop short of home, on a note that asks for it
			if mod12(q.semis[n - 1] - l.home) == 0 {
				for t in l.tones {
					if mod12(t - l.home) == 2 || mod12(t - l.home) == 7 {
						q.semis[n - 1] = t
						break
					}
				}
			}
		case:
			for try in 0 ..< 12 {
				delete(q.semis)
				q.semis = make_pattern(l.tones, n, l.leap, l.home, &weights, l.kind == .Echo && n > 2 && i % 2 == 0)
				if i == 0 || !same(q.semis, out[i - 1].semis) || try == 11 {
					break
				}
			}
		}
		round_targets(&q)
	}
	return out
}

@(private = "file")
same :: proc(a, b: []int) -> bool {
	if len(a) != len(b) {
		return false
	}
	for x, i in a {
		if x != b[i] {
			return false
		}
	}
	return true
}

// Daily mix: a level already visited, old and shaky ones more often
@(private = "file")
mix_source :: proc(s: ^State, i: int) -> ^Level {
	pool := make([dynamic]^Level, context.temp_allocator)
	odds := make([dynamic]f32, context.temp_allocator)
	total: f32
	for &st in STEPS {
		for &l in st.levels {
			#partial switch l.kind {
			case .Echo, .Names, .Home, .Tell:
			case:
				continue
			}
			r := progress_of(&s.progress, l.id)
			if r == nil {
				continue
			}
			w := 0.3 + (1 - r.last) + min(f32(today() - r.day) * 0.15, 1.5)
			if len(pool) > 0 && s.run.level != nil && i > 0 && pool[len(pool) - 1].kind == l.kind {
				w *= 0.9
			}
			append(&pool, &l)
			append(&odds, w)
			total += w
		}
	}
	if len(pool) == 0 {
		return &STEPS[1].levels[i % 2 == 0 ? 1 : 2]
	}
	x := rand.float32() * total
	for l, k in pool {
		x -= odds[k]
		if x <= 0 {
			return l
		}
	}
	return pool[len(pool) - 1]
}

@(private = "file")
round_targets :: proc(q: ^Round) {
	if q.beats == nil {
		q.beats = make([]f32, len(q.semis))
		for &b in q.beats {
			b = 1
		}
	}
	if q.kind == .Home {
		last := q.semis[len(q.semis) - 1]
		near := q.home
		for o in ([]int{-12, 12}) {
			if abs(q.home + o - last) < abs(near - last) {
				near = q.home + o
			}
		}
		q.want = make([]int, 1)
		q.want[0] = near
		q.targets = make([]Target, 1)
		q.targets[0] = {0, f32(q.beat) * 2, q.do_midi + near}
		return
	}
	q.want = make([]int, len(q.semis))
	copy(q.want, q.semis)
	q.targets = make([]Target, len(q.semis))
	t: f32
	for semi, i in q.semis {
		d := q.beats[i] * f32(q.beat)
		q.targets[i] = {t, d, q.do_midi + semi}
		t += d
	}
}

// Phrase by phrase, then the whole tune
@(private = "file")
tune_rounds :: proc(s: ^State, l: ^Level) -> []Round {
	cuts := make([dynamic]int, context.temp_allocator)
	from := 0
	for n, i in l.tune {
		size := i + 1 - from
		if size >= 4 && n.beats >= 1.5 && len(l.tune) - i - 1 >= 3 || size == 9 && len(l.tune) - i - 1 >= 3 {
			append(&cuts, i + 1)
			from = i + 1
		}
	}
	append(&cuts, len(l.tune))
	whole := len(cuts) > 1 ? 1 : 0
	out := make([]Round, len(cuts) + whole)
	lo, hi := l.tune[0].semis, l.tune[0].semis
	for n in l.tune {
		lo = min(lo, n.semis)
		hi = max(hi, n.semis)
	}
	do_midi := place_do(s, lo, hi)
	from = 0
	for &q, i in out {
		notes := l.tune
		if i < len(cuts) {
			notes = l.tune[from:cuts[i]]
			from = cuts[i]
		}
		q.kind = .Tune
		q.do_midi = do_midi
		q.home = l.home
		q.beat = l.beat * f64(s.settings.slower)
		q.semis = make([]int, len(notes))
		q.beats = make([]f32, len(notes))
		for n, k in notes {
			q.semis[k] = n.semis
			q.beats[k] = n.beats
		}
		round_targets(&q)
	}
	return out
}

session_round :: proc(r: ^Session) -> ^Round {
	return len(r.rounds) > 0 ? &r.rounds[clamp(r.at, 0, len(r.rounds) - 1)] : nil
}

session_sings :: proc(l: ^Level) -> bool {
	return l.kind != .Tell
}

session_start :: proc(s: ^State) {
	r := &s.run
	if session_sings(r.level) {
		r.mic_error = !mic_open(&s.audio.mic, !s.audio.device, s.settings.microphone)
		if r.mic_error {
			return
		}
	}
	r.at = 0
	round_play(s)
}

// Plays (or repeats) the current round from its beginning
round_play :: proc(s: ^State) {
	r := &s.run
	q := session_round(r)
	audio_hush(&s.audio)
	sync.lock(&s.audio.mic.mutex)
	s.audio.mic.taking = false
	sync.unlock(&s.audio.mic.mutex)
	clear(&q.chosen)
	inst := s.settings.instrument
	t := audio_now(&s.audio) + 0.35
	r.listen_at = t
	r.phase = .Listen
	mine := r.level.kind == .Mix ? q.kind : r.level.kind
	#partial switch mine {
	case .Comfort:
		r.ends = t
		return
	case .Match, .Hold:
	case:
		fresh := r.at == 0 || r.rounds[r.at - 1].do_midi != q.do_midi || r.rounds[r.at - 1].home != q.home
		if fresh {
			t = play_cadence(s, q.do_midi, q.home, t)
		}
		if fresh || !r.level.apart {
			audio_note(&s.audio, inst, q.do_midi + q.home, t, 0.9)
			t += 1.25
		}
	}
	if mine != .Names {
		t = play_pattern(s, q, t)
	}
	if mine == .Tell {
		r.ends = t - 0.2
	} else {
		r.ends = t
	}
}

// I IV V I, or i iv V i when La is home: enough for an ear to know where rest is
play_cadence :: proc(s: ^State, do_midi, home: int, at: f64) -> f64 {
	major := [4][3]int{{0, 4, 7}, {0, 5, 9}, {-1, 2, 7}, {0, 4, 7}}
	minor := [4][3]int{{0, 3, 7}, {0, 5, 8}, {-1, 2, 7}, {0, 3, 7}}
	chords := home == 0 ? major : minor
	bass := [4]int{-12, -7, -5, -12}
	t := at
	inst := s.settings.instrument == .Voice ? Instrument.Piano : s.settings.instrument
	for ch, i in chords {
		d := i == 3 ? 0.95 : 0.5
		for n in ch {
			audio_note(&s.audio, inst, do_midi + home + n, t, d, 0.42)
		}
		audio_note(&s.audio, inst, do_midi + home + bass[i], t, d, 0.4)
		t += d
	}
	return t + 0.35
}

play_pattern :: proc(s: ^State, q: ^Round, at: f64) -> f64 {
	t := at
	if q.beat == 0 {
		// A phrase of a song: played in the time it was sung
		for n, i in q.targets {
			audio_note(&s.audio, s.settings.instrument, n.midi, at + f64(n.t), max(f64(n.d), 0.12))
			t = at + f64(n.t + n.d)
			_ = i
		}
		return t
	}
	for semi, i in q.semis {
		d := f64(q.beats[i]) * q.beat
		audio_note(&s.audio, s.settings.instrument, q.do_midi + semi, t, d * 0.94)
		t += d
	}
	return t
}

@(private = "file")
sing_length :: proc(q: ^Round) -> f64 {
	if q.kind == .Comfort {
		return 4.5
	}
	total: f64
	for t in q.targets {
		total += f64(t.d)
	}
	return total + 1.6 // room to come in late
}

// Moves the session along. Called every frame; returns true while frames are needed.
session_update :: proc(s: ^State) -> bool {
	r := &s.run
	now := audio_now(&s.audio)
	q := session_round(r)
	switch r.phase {
	case .Off, .Ready, .Report, .Answer:
		return audio_busy(&s.audio)
	case .Listen:
		if now >= r.ends {
			if q.kind == .Tell {
				r.phase = .Answer
			} else {
				r.phase = .Think
				r.ends = now + (q.kind == .Names ? 2.2 : q.kind == .Comfort ? 0.6 : 0.9)
			}
		}
	case .Think:
		if now >= r.ends {
			r.phase = .Sing
			r.sing_from = now
			r.ends = now + sing_length(q)
			if q.kind != .Comfort && (s.settings.drone || q.kind == .Hold) {
				home := q.kind == .Hold ? q.do_midi + q.semis[0] : q.do_midi + q.home
				audio_drone(&s.audio, home - 12, now, r.ends - now, q.kind == .Hold ? 0.6 : 0.8)
			}
			if s.settings.pulse && q.kind != .Comfort && q.kind != .Hold {
				for t := now; t < r.ends - 1.2; t += q.beat {
					audio_click(&s.audio, t, 0.7)
				}
			}
			mic_begin(&s.audio.mic)
		}
	case .Sing:
		if now >= r.ends {
			sing_done(s)
		}
	case .Echo:
		if now >= r.ends {
			round_next(s)
		}
	case .Working:
		if sync.atomic_load(&r.worked) {
			thread.join(r.worker)
			thread.destroy(r.worker)
			r.worker = nil
			report_make(s)
			r.phase = .Report
			r.at = 0
			r.seen = report_first(r)
		}
	}
	return true
}

sing_done :: proc(s: ^State) {
	r := &s.run
	q := session_round(r)
	delete(q.take)
	q.take = mic_end(&s.audio.mic)
	audio_hush(&s.audio, 0.3)
	if q.kind == .Names || q.kind == .Home {
		// The answer comes to the ear, not to the eye
		t := audio_now(&s.audio) + 0.5
		if q.kind == .Home {
			audio_note(&s.audio, s.settings.instrument, q.do_midi + q.want[0], t, 1.1)
			r.ends = t + 1.5
		} else {
			r.ends = play_pattern(s, q, t) + 0.5
		}
		r.phase = .Echo
		return
	}
	round_next(s)
}

// Tell: one more name. Goes on by itself when every note has one.
session_answer :: proc(s: ^State, semis: int) {
	r := &s.run
	q := session_round(r)
	if r.phase != .Answer || len(q.chosen) >= len(q.want) {
		return
	}
	append(&q.chosen, semis)
	if len(q.chosen) == len(q.want) {
		r.phase = .Echo
		audio_hush(&s.audio)
		t := play_pattern(s, q, audio_now(&s.audio) + 0.35)
		if mod12(q.semis[len(q.semis) - 1]) != mod12(q.home) {
			audio_note(&s.audio, s.settings.instrument, q.do_midi + q.home, t, 0.9)
			t += 0.9
		}
		r.ends = t + 0.5
	}
}

session_unanswer :: proc(s: ^State) {
	if q := session_round(&s.run); s.run.phase == .Answer && len(q.chosen) > 0 {
		pop(&q.chosen)
	}
}

@(private = "file")
round_next :: proc(s: ^State) {
	r := &s.run
	if r.at + 1 < len(r.rounds) {
		r.at += 1
		round_play(s)
		return
	}
	session_finish(s)
}

// Every take is in: work out the review
session_finish :: proc(s: ^State) {
	r := &s.run
	mic_close(&s.audio.mic)
	r.phase = .Working
	r.worked = false
	r.worker = thread.create_and_start_with_poly_data(r, proc(r: ^Session) {
		for &q in r.rounds {
			if len(q.take) == 0 {
				continue
			}
			q.track = pitch_track(q.take, RATE)
			q.grade = grade_take(&q.track, q.targets, 0.7, q.beat == 0)
			free_all(context.temp_allocator)
		}
		sync.atomic_store(&r.worked, true)
	})
}

@(private = "file")
report_first :: proc(r: ^Session) -> int {
	// Open the review on the round with the most to learn from
	worst, at := f32(2), 0
	for &q, i in r.rounds {
		n := len(q.want)
		if n == 0 {
			continue
		}
		if v := f32(round_right(&q)) / f32(n); v < worst {
			worst = v
			at = i
		}
	}
	return at
}

round_right :: proc(q: ^Round) -> (n: int) {
	if q.kind == .Tell {
		for w, i in q.want {
			if i < len(q.chosen) && q.chosen[i] == w {
				n += 1
			}
		}
		return
	}
	return q.grade.in_tune
}

@(private = "file")
report_make :: proc(s: ^State) {
	r := &s.run
	p := &r.report
	report_free(p)
	naming := naming(&s.settings)
	name_of :: proc(semis: int, n: Naming) -> string {
		return degree_name(semis, n.spelling == .Letters ? .Ti : n.spelling)
	}
	if r.level.kind == .Comfort {
		midi, ok := comfortable_note(&r.rounds[0].track)
		p.silent = !ok
		if ok {
			p.voice = midi
			s.settings.voice_note = clamp(math.round(midi), 38, 76)
			settings_save(&s.settings)
			p.share = 1
			p.headline = fmt.aprint("That is your easy note")
			p.advice = fmt.aprint("Every level now starts around it. If things feel too high or too low later, come back and sing it again.")
			progress_note(&s.progress, r.level.id, 1)
			progress_save(&s.progress)
		} else {
			silent_words(p)
		}
		return
	}

	leans, wobbles := make([dynamic]f32, context.temp_allocator), make([dynamic]f32, context.temp_allocator)
	any_sound, sang := false, false
	mixed := [64][64]int{} // asked -> sung instead, by octave, as in the list; Do is at 32
	for &q in r.rounds {
		sang ||= q.kind != .Tell
		for w, i in q.want {
			line := report_line(p, w)
			p.asked += 1
			line.tries += 1
			right, heard := false, true
			cents: f32
			if q.kind == .Tell {
				right = i < len(q.chosen) && q.chosen[i] == w
				if !right && i < len(q.chosen) {
					mixed[clamp(w + 32, 0, 63)][clamp(q.chosen[i] + 32, 0, 63)] += 1
				}
			} else {
				n := q.grade.notes[i] if i < len(q.grade.notes) else Sung{verdict = .Missing}
				right = n.verdict == .In_Tune
				heard = n.verdict != .Missing
				cents = n.cents
				if heard {
					any_sound = true
					if n.verdict == .Other {
						mixed[clamp(w + 32, 0, 63)][clamp(nearest_midi(n) - q.do_midi + 32, 0, 63)] += 1
					} else {
						append(&line.errs, cents)
						append(&leans, cents)
					}
					append(&wobbles, n.wobble)
				}
			}
			if right {
				p.in_tune += 1
				line.in_tune += 1
			}
			if heard {
				p.heard += 1
			}
			if q.kind != .Match && q.kind != .Hold && heard {
				progress_tone(&s.progress, w, right, cents, q.kind != .Tell)
			}
		}
	}
	for &l in p.lines {
		l.lean = median(l.errs[:])
	}
	// Low to high, as the birds sit
	for i in 1 ..< len(p.lines) {
		for k := i; k > 0 && p.lines[k].semis < p.lines[k - 1].semis; k -= 1 {
			p.lines[k], p.lines[k - 1] = p.lines[k - 1], p.lines[k]
		}
	}
	p.share = p.asked > 0 ? f32(p.in_tune) / f32(p.asked) : 0
	p.lean = median(leans[:])
	p.wobble = median(wobbles[:])
	if sang && !any_sound {
		silent_words(p)
		return
	}
	if r.level != &SONG_LEVEL {
		old := progress_of(&s.progress, r.level.id)
		r.fresh_best = old != nil && p.share > old.best
		progress_note(&s.progress, r.level.id, p.share)
	}
	progress_save(&s.progress)

	verb := sang ? "in tune" : "right"
	p.headline = p.in_tune == p.asked ? fmt.aprintf("All %d %s", p.asked, verb) : fmt.aprintf("%d of %d %s", p.in_tune, p.asked, verb)

	// One thing to work on, the most useful first
	weak := -1
	for l, i in p.lines {
		if l.tries >= 2 && f32(l.in_tune) / f32(l.tries) < 0.67 && (weak < 0 || f32(l.in_tune) / f32(l.tries) < f32(p.lines[weak].in_tune) / f32(p.lines[weak].tries)) {
			weak = i
		}
	}
	names := r.level.kind != .Match && r.level.kind != .Hold
	from, to, most := 0, 0, 0
	for row, a in mixed {
		for n, b in row {
			if n > most {
				from, to, most = a - 32, b - 32, n
			}
		}
	}
	switch {
	case p.heard * 3 < p.asked * 2:
		p.advice = fmt.aprint("Several notes were missing. Sing every note, even when you are not sure of it. A wrong note teaches more than a skipped one.")
	case sang && abs(p.lean) > 25 && p.share < 0.95:
		p.advice = fmt.aprintf("Everything sat a little too %s, about %.0f hundredths of a piano step. So your steps were better than they look. %s", p.lean < 0 ? "low" : "high", abs(p.lean), p.lean < 0 ? "Try a lighter sound and a little more breath." : "Try singing softer and let the note settle.")
	case names && most >= 2 && from != to:
		p.advice = fmt.aprintf("%s came out as %s %s. Play a round and compare how each one wants to move.", capital(tone_label(from, name_of(from, naming))), tone_label(to, name_of(to, naming)), most == 2 ? "twice" : fmt.tprintf("%d times", most))
	case names && weak >= 0 && sang && len(p.lines[weak].errs) >= 2 && abs(p.lines[weak].lean) > 25:
		l := p.lines[weak]
		p.advice = fmt.aprintf("%s is the one to work on: it leans %s. It will come up more often from now on.", name_of(l.semis, naming), l.lean < 0 ? "low" : "high")
	case names && weak >= 0:
		p.advice = fmt.aprintf("%s is the one to work on. It will come up more often from now on.", name_of(p.lines[weak].semis, naming))
	case sang && p.wobble > 45:
		p.advice = fmt.aprint("The notes are right but they shake. Sing them softer and longer, on one breath.")
	case p.share >= PASS:
		p.advice = fmt.aprint("You can go on. Coming back to this one in a few days will make it stick.")
	case:
		p.advice = fmt.aprint("Take it once more, slowly. Listen to the whole pattern before you start to sing.")
	}
}

@(private = "file")
silent_words :: proc(p: ^Report) {
	p.silent = true
	p.headline = fmt.aprint("The microphone heard no singing")
	p.advice = fmt.aprint("Check that the right microphone is chosen in Options and that it is not muted, then sing a little louder or closer to it.")
}

@(private = "file")
report_line :: proc(p: ^Report, semis: int) -> ^Tone_Line {
	for &l in p.lines {
		if l.semis == semis {
			return &l
		}
	}
	append(&p.lines, Tone_Line{semis = semis})
	return &p.lines[len(p.lines) - 1]
}

// Review: hear a round again as it was asked, or as it was sung
report_play :: proc(s: ^State, q: ^Round, mine: bool) {
	audio_hush(&s.audio)
	t := audio_now(&s.audio) + 0.2
	if mine {
		peak: f32 = 0.05
		for v in q.take {
			peak = max(peak, abs(v))
		}
		audio_take(&s.audio, q.take, t, min(0.7 / peak, 8))
		return
	}
	if q.kind == .Home {
		t = play_pattern(s, q, t)
		audio_note(&s.audio, s.settings.instrument, q.do_midi + q.want[0], t, 1.2)
		return
	}
	play_pattern(s, q, t)
}

@(private = "file")
capital :: proc(text: string) -> string {
	out := transmute([]u8)strings.clone(text, context.temp_allocator)
	if len(out) > 0 && out[0] >= 'a' && out[0] <= 'z' {
		out[0] -= 32
	}
	return string(out)
}
