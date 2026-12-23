package solfejonator

import "core:math"

// ---------------------------------------------------------------------------
// The review: what was sung, next to what was asked. Runs after a take, never during one.
// ---------------------------------------------------------------------------

IN_TUNE_CENTS :: 50 // where listeners start to hear a sung note as wrong (docs/RESEARCH.md)
NEAR_CENTS    :: 80 // beyond this the next note is closer

Target :: struct {
	t:    f32, // seconds from the start of the take
	d:    f32,
	midi: int,
}

Verdict :: enum u8 {
	In_Tune,
	Near,    // the right note, leaning
	Other,   // another note
	Missing, // nothing sung there
}

Sung :: struct {
	verdict: Verdict,
	cents:   f32, // error, + = high. The octave of the voice is already taken out
	midi:    f32, // where it landed, in the octave of the target
	wobble:  f32, // cents: how far the held note moves around its middle
	t0, t1:  f32, // seconds in the take
	folded:  int, // octaves taken out of this note alone
}

Grade :: struct {
	notes:   []Sung,
	octave:  int, // semitones the voice sits away from the targets (…, -12, 0, 12, …)
	lean:    f32, // cents: how high or low the whole take sits
	in_tune: int,
	sung:    int,
}

grade_destroy :: proc(g: ^Grade) {
	delete(g.notes)
	g^ = {}
}

// Matches a pitch track with the notes asked for. Beginners come in late and rush, so frames go
// to notes by order and pitch, with time only as a hint. `slack` is how many seconds a note may
// be away from its place for free.
grade_take :: proc(track: ^Pitch_Track, targets: []Target, slack: f32 = 0.35, any_octave := false, allocator := context.allocator) -> Grade {
	g := Grade{notes = make([]Sung, len(targets), allocator)}
	for &s in g.notes {
		s.verdict = .Missing
	}
	idx := make([dynamic]int, context.temp_allocator)
	for m, i in track.midi {
		if m > 0 {
			append(&idx, i)
		}
	}
	n := len(targets)
	if len(idx) < 8 || n == 0 {
		return g
	}

	// The octave of the voice: the one in which the take lies closest to the targets
	mids := make([]f32, len(idx), context.temp_allocator)
	for f, k in idx {
		mids[k] = track.midi[f]
	}
	goal := make([]f32, n, context.temp_allocator)
	for t, i in targets {
		goal[i] = f32(t.midi)
	}
	first_guess := int(math.round((median(mids) - median(goal)) / 12)) * 12
	best_cost: f32 = 1e18
	owner: []int
	for oct in ([]int{first_guess, first_guess - 12, first_guess + 12}) {
		if own, cost := align(track, idx[:], targets, oct, slack); cost < best_cost - 0.001 {
			best_cost = cost
			owner = own
			g.octave = oct
		}
	}

	errs := make([dynamic]f32, context.temp_allocator)
	for i in 0 ..< n {
		a, b := -1, -1
		for o, k in owner {
			if o == i {
				a = a < 0 ? k : a
				b = k
			}
		}
		if a < 0 || b - a + 1 < 8 {
			continue
		}
		// Slides into and out of a note are how voices move: judge the middle
		len_f := b - a + 1
		lo := a + min(len_f / 4, 15)
		hi := b + 1 - min(len_f / 6, 10)
		body := mids[lo:hi]
		mid := median(body)
		dev := make([]f32, len(body), context.temp_allocator)
		for v, k in body {
			dev[k] = abs(v - mid) * 100
		}
		s := &g.notes[i]
		s.midi = mid - f32(g.octave)
		s.cents = (s.midi - f32(targets[i].midi)) * 100
		s.wobble = median(dev) * 1.4826
		s.t0 = f32(idx[a]) / PITCH_FPS
		s.t1 = f32(idx[b] + 1) / PITCH_FPS
		s.verdict = judge(s.cents)
		g.sung += 1
		if s.verdict == .In_Tune {
			g.in_tune += 1
		}
		if s.verdict != .Other {
			append(&errs, s.cents)
		}
	}
	if n == 1 && g.sung == 1 {
		// One note: what counts is where the voice settled, not how it looked for it
		if at, ok := settled(track); ok {
			s := &g.notes[0]
			g.octave = int(math.round((at.pitch - f32(targets[0].midi)) / 12)) * 12
			s.midi = at.pitch - f32(g.octave)
			s.cents = (s.midi - f32(targets[0].midi)) * 100
			s.verdict = judge(s.cents)
			g.in_tune = s.verdict == .In_Tune ? 1 : 0
			clear(&errs)
			if s.verdict != .Other {
				append(&errs, s.cents)
			}
		}
	}
	// Two notes sung as one sound: the alignment gives it all to one of them. The other is judged
	// on the part of the sound that fell in its time, so a legato repeat counts and a wrong note
	// that ran into its neighbour is called wrong instead of missing.
	fill :: proc(g: ^Grade, track: ^Pitch_Track, targets: []Target, i, from: int) {
		s, o := &g.notes[i], &g.notes[from]
		t := targets[i]
		if s.verdict != .Missing || o.verdict == .Missing {
			return
		}
		a, b := max(o.t0, t.t), min(o.t1, t.t + t.d)
		gap := abs(from < i ? t.t - (targets[from].t + targets[from].d) : targets[from].t - (t.t + t.d))
		if gap > 0.12 || b - a < 0.6 * t.d {
			return
		}
		body := make([dynamic]f32, context.temp_allocator)
		for f in int(a * PITCH_FPS) ..< min(int(b * PITCH_FPS), len(track.midi)) {
			if track.midi[f] > 0 {
				append(&body, track.midi[f])
			}
		}
		if len(body) < 6 {
			return
		}
		s.midi = median(body[:]) - f32(g.octave)
		s.cents = (s.midi - f32(t.midi)) * 100
		s.wobble = o.wobble
		s.t0, s.t1 = a, b
		s.verdict = judge(s.cents)
		if from < i {
			o.t1 = max(a, o.t0 + 0.05)
		} else {
			o.t0 = min(b, o.t1 - 0.05)
		}
		g.sung += 1
		g.in_tune += s.verdict == .In_Tune ? 1 : 0
	}
	for i in 1 ..< n {
		fill(&g, track, targets, i, i - 1)
	}
	for i := n - 2; i >= 0; i -= 1 {
		fill(&g, track, targets, i, i + 1)
	}
	if any_octave {
		// In a song, a singer may take a high line down an octave
		for &s in g.notes {
			if folds := math.round(s.cents / 1200); s.verdict == .Other && folds != 0 {
				s.cents -= folds * 1200
				s.midi -= folds * 12
				s.folded = int(folds)
				s.verdict = judge(s.cents)
				g.in_tune += s.verdict == .In_Tune ? 1 : 0
			}
		}
	}
	g.lean = median(errs[:])
	return g
}

@(private = "file")
judge :: proc(cents: f32) -> Verdict {
	return abs(cents) <= IN_TUNE_CENTS ? .In_Tune : abs(cents) <= NEAR_CENTS ? .Near : .Other
}

// Splits the voiced frames into one run per target. A target may stay empty, at a price.
@(private = "file")
align :: proc(track: ^Pitch_Track, idx: []int, targets: []Target, octave: int, slack: f32) -> (owner: []int, total: f32) {
	n, m := len(targets), len(idx)
	SKIP :: f32(14)   // leaving a note out
	TURN :: f32(2.5)  // changing note where the voice does not move
	INF  :: f32(1e18)
	cost := make([]f32, n)
	defer delete(cost)
	back := make([]i16, n * m) // note of the frame before
	defer delete(back)
	frame_cost :: proc(track: ^Pitch_Track, f: int, t: Target, octave: int, slack: f32) -> f32 {
		e := abs(track.midi[f] - f32(octave) - f32(t.midi))
		now := f32(f) / PITCH_FPS
		late := max(t.t - slack - now, now - (t.t + t.d + slack), 0)
		return min(e, 2.5) + min(late * 2, 8)
	}
	for i in 0 ..< n {
		cost[i] = f32(i) * SKIP + frame_cost(track, idx[0], targets[i], octave, slack)
	}
	for k in 1 ..< m {
		f, p := idx[k], idx[k - 1]
		gap := f - p > 4
		// How much the voice moved over the last 60 ms: note changes belong there
		was := idx[max(k - 6, 0)]
		moved := gap || abs(track.midi[f] - track.midi[was]) > 0.6
		turn := moved ? 0 : TURN
		best := INF
		arg := 0
		prev := INF // cost of note i-1 before this frame
		for i in 0 ..< n {
			old := cost[i]
			if i > 0 {
				best += SKIP
				if prev + turn < best {
					best = prev + turn
					arg = i - 1
				}
			}
			c, from := old, i
			if i > 0 && best < c {
				c = best
				from = arg
			}
			cost[i] = c + frame_cost(track, f, targets[i], octave, slack)
			back[k * n + i] = i16(from)
			prev = old
		}
	}
	total = INF
	at := 0
	for i in 0 ..< n {
		if c := cost[i] + f32(n - 1 - i) * SKIP; c < total {
			total = c
			at = i
		}
	}
	owner = make([]int, m, context.temp_allocator)
	for k := m - 1; k >= 0; k -= 1 {
		owner[k] = at
		at = int(back[k * n + at])
	}
	return
}

// The note a wrong pitch was closest to, for "you sang Fa"
nearest_midi :: proc "contextless" (s: Sung) -> int {
	return int(math.round(s.midi))
}

// A comfortable note from a take on "ah": the middle of what was held
comfortable_note :: proc(track: ^Pitch_Track) -> (midi: f32, ok: bool) {
	v := make([dynamic]f32, context.temp_allocator)
	for m in track.midi {
		if m > 0 {
			append(&v, m)
		}
	}
	if len(v) < PITCH_FPS / 2 {
		return 0, false
	}
	return median(v[:]), true
}

// The last long stretch on one pitch. A short sag at the end is not where the voice settled.
@(private = "file")
settled :: proc(track: ^Pitch_Track) -> (at: Found, ok: bool) {
	LEAST :: 0.4 // seconds
	found := notes_in(track, context.temp_allocator)
	longest: f32
	for f in found {
		longest = max(longest, f.t1 - f.t0)
	}
	#reverse for f in found {
		if long := f.t1 - f.t0; long >= LEAST && long >= longest * 0.5 {
			return f, true
		}
	}
	return
}

// The notes a voice sang on its own, for singing freely: where it stayed, not where it slid
Found :: struct {
	t0, t1: f32, // seconds
	pitch:  f32, // MIDI
}

notes_in :: proc(track: ^Pitch_Track, allocator := context.allocator) -> [dynamic]Found {
	out := make([dynamic]Found, allocator)
	i := 0
	n := len(track.midi)
	for i < n {
		if track.midi[i] <= 0 {
			i += 1
			continue
		}
		// Grow while the voice stays within reach of the middle of what it has sung so far
		from := i
		mid := track.midi[i]
		away := 0
		silent := 0
		j := i + 1
		for ; j < n; j += 1 {
			m := track.midi[j]
			if m <= 0 {
				silent += 1
				if silent > 5 {
					break
				}
				continue
			}
			silent = 0
			if abs(m - mid) > 0.62 {
				away += 1
				if away > 7 {
					break
				}
				continue
			}
			away = 0
			if j - from < 12 {
				// Scoops: the first moments follow the voice quickly
				mid += (m - mid) * 0.35
			} else {
				mid += (m - mid) * 0.06
			}
		}
		end := j - away - silent
		if end - from >= 10 {
			lo := from + (end - from) / 4
			body := make([dynamic]f32, context.temp_allocator)
			for m in track.midi[lo:end] {
				if m > 0 {
					append(&body, m)
				}
			}
			f := Found{f32(from) / PITCH_FPS, f32(end) / PITCH_FPS, median(body[:])}
			if k := len(out) - 1; k >= 0 && f.t0 - out[k].t1 < 0.05 && abs(f.pitch - out[k].pitch) < 0.4 {
				out[k].t1 = f.t1
			} else {
				append(&out, f)
			}
		}
		i = max(end, i + 1)
	}
	return out
}
