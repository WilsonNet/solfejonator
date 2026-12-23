package solfejonator

import "core:math/rand"

// ---------------------------------------------------------------------------
// Training levels. The order and its reasons are in docs/CURRICULUM.md.
// Every number here is a distance above Do in semitones: 0 = Do, 7 = Sol, -5 = low Sol, 12 = high Do.
// ---------------------------------------------------------------------------

Level_Kind :: enum u8 {
	Comfort, // sing any note that feels easy: finds the learner's range
	Match,   // hear one note, sing it
	Hold,    // one long note over the drone
	Echo,    // hear a pattern, sing it back with its names
	Home,    // hear a pattern that stops short, sing Do
	Tell,    // hear a pattern, say which names it had (no singing)
	Names,   // hear only home, sing the names; the pattern sounds afterwards
	Tune,    // a real melody, phrase by phrase
	Mix,     // rounds drawn from everything met so far, weak notes first
}

Tune_Note :: struct {
	semis: int,
	beats: f32,
}

Level :: struct {
	id:      string, // kept in the progress file: never reuse one
	title:   string,
	how:     string, // one sentence before it starts
	kind:    Level_Kind,
	tones:   []int,
	shortest, longest: int, // notes per pattern
	leap:    int, // widest jump, in semitones
	rounds:  int,
	beat:    f64, // seconds per note
	tune:    []Tune_Note,
	home:    int, // where rest is: 0 = Do, -3 = La (minor)
	apart:   bool, // home is given once, not before every round
}

Step :: struct {
	title:  string,
	about:  string,
	levels: []Level,
}

@(private = "file") DO_SOL := []int{0, 7}
@(private = "file") TRIAD := []int{0, 4, 7}
@(private = "file") DRM := []int{0, 2, 4}
@(private = "file") CALL := []int{4, 7}
@(private = "file") CALL_LA := []int{4, 7, 9}
@(private = "file") PENTA := []int{0, 2, 4, 7, 9}
@(private = "file") PENTA_WIDE := []int{-5, -3, 0, 2, 4, 7, 9, 12}
@(private = "file") FIVE := []int{0, 2, 4, 5, 7}
@(private = "file") SIX := []int{0, 2, 4, 5, 7, 9}
@(private = "file") TOP := []int{7, 9, 11, 12}
@(private = "file") SCALE := []int{0, 2, 4, 5, 7, 9, 11, 12}
@(private = "file") SCALE_WIDE := []int{-5, -3, -1, 0, 2, 4, 5, 7, 9, 11, 12}
@(private = "file") LA_FIVE := []int{-3, -1, 0, 2, 4}
@(private = "file") LA_SCALE := []int{-5, -3, -1, 0, 2, 4, 5, 7, 9}
@(private = "file") LA_SHARP := []int{-4, -3, -1, 0, 2, 4, 5, 8, 9}
@(private = "file") WITH_FI := []int{0, 2, 4, 5, 6, 7, 9}
@(private = "file") WITH_TE := []int{4, 5, 7, 9, 10, 11, 12}
@(private = "file") CHROMA := []int{-5, -3, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12}

// Traditional melodies, all long out of copyright
@(private = "file") HOT_CROSS := []Tune_Note{{4, 1}, {2, 1}, {0, 2}, {4, 1}, {2, 1}, {0, 2}, {0, .5}, {0, .5}, {0, .5}, {0, .5}, {2, .5}, {2, .5}, {2, .5}, {2, .5}, {4, 1}, {2, 1}, {0, 2}}
@(private = "file") AU_CLAIR := []Tune_Note{{0, 1}, {0, 1}, {0, 1}, {2, 1}, {4, 2}, {2, 2}, {0, 1}, {4, 1}, {2, 1}, {2, 1}, {0, 4}}
@(private = "file") RAIN := []Tune_Note{{7, 1}, {4, 1}, {7, .5}, {7, .5}, {4, 1}, {7, .5}, {7, .5}, {4, .5}, {9, .5}, {7, 1}, {4, 1}}
@(private = "file") MARY := []Tune_Note{{4, 1}, {2, 1}, {0, 1}, {2, 1}, {4, 1}, {4, 1}, {4, 2}, {2, 1}, {2, 1}, {2, 2}, {4, 1}, {7, 1}, {7, 2}}
@(private = "file") GRACE := []Tune_Note{{-5, 1}, {0, 2}, {4, .5}, {0, .5}, {4, 2}, {2, 1}, {0, 2}, {-3, 1}, {-5, 2}, {-5, 1}, {0, 2}, {4, .5}, {0, .5}, {4, 2}, {2, 1}, {7, 3}}
@(private = "file") ODE := []Tune_Note{{4, 1}, {4, 1}, {5, 1}, {7, 1}, {7, 1}, {5, 1}, {4, 1}, {2, 1}, {0, 1}, {0, 1}, {2, 1}, {4, 1}, {4, 1.5}, {2, .5}, {2, 2}}
@(private = "file") FRERE := []Tune_Note{{0, 1}, {2, 1}, {4, 1}, {0, 1}, {4, 1}, {5, 1}, {7, 2}, {7, .5}, {9, .5}, {7, .5}, {5, .5}, {4, 1}, {0, 1}, {0, 1}, {-5, 1}, {0, 2}}
@(private = "file") TWINKLE := []Tune_Note{{0, 1}, {0, 1}, {7, 1}, {7, 1}, {9, 1}, {9, 1}, {7, 2}, {5, 1}, {5, 1}, {4, 1}, {4, 1}, {2, 1}, {2, 1}, {0, 2}}
@(private = "file") JOY_WORLD := []Tune_Note{{12, 1.5}, {11, .75}, {9, .5}, {7, 2}, {5, .75}, {4, 1.25}, {2, 1.25}, {0, 2}}
@(private = "file") FIRST_NOEL := []Tune_Note{{4, .5}, {2, .5}, {0, 1.5}, {2, .5}, {4, .5}, {5, .5}, {7, 2}, {9, .5}, {11, .5}, {12, 1}, {11, 1}, {9, 1}, {7, 2}}
@(private = "file") SCARBOROUGH := []Tune_Note{{-3, 2}, {-3, 1}, {4, 2}, {4, 1}, {-1, 1.5}, {0, .5}, {-1, 1}, {-3, 3}, {4, 1}, {7, 1}, {9, 2}, {7, 1}, {4, 1}, {6, 1}, {2, 1}, {4, 3}}
@(private = "file") GREENSLEEVES := []Tune_Note{{-3, 1}, {0, 2}, {2, 1}, {4, 1.5}, {5, .5}, {4, 1}, {2, 2}, {-1, 1}, {-5, 1.5}, {-3, .5}, {-1, 1}, {0, 2}, {-3, 1}, {-3, 1.5}, {-4, .5}, {-3, 1}, {-1, 2}, {-4, 1}, {-8, 2}}

STEPS := []Step {
	{"Your voice", "Find where your voice is comfortable, and land on a note you hear.", {
		{id = "voice-comfort", title = "Your easy note", how = "Sing one long “ah” on any note that feels easy. Everything after this will sit around it.", kind = .Comfort, rounds = 1, beat = 4},
		{id = "voice-match", title = "Match one note", how = "Hear a note, picture it for a moment, then sing it on “ah”.", kind = .Match, tones = {-2, 0, 2, 4, 5}, shortest = 1, longest = 1, rounds = 6, beat = 2},
		{id = "voice-hold", title = "Hold it steady", how = "Hear a note, then hold it for four seconds. A soft, easy sound is steadier than a loud one.", kind = .Hold, tones = {-2, 0, 2, 4}, shortest = 1, longest = 1, rounds = 4, beat = 4},
	}},
	{"Home: Do", "Do is where a melody comes to rest. Sol is the note that points back to it.", {
		{id = "home-do", title = "Find Do", how = "A short pattern stops before it is finished. Sing the note it wants to end on: Do.", kind = .Home, tones = {0, 2, 4, 7}, shortest = 3, longest = 4, leap = 7, rounds = 6, beat = 0.7},
		{id = "home-do-sol", title = "Do and Sol", how = "Do is firm, Sol is bright and open. Listen, then sing the names back.", kind = .Echo, tones = DO_SOL, shortest = 2, longest = 3, leap = 7, rounds = 6, beat = 0.9},
		{id = "home-triad", title = "Add Mi", how = "Mi sits calmly between Do and Sol. Listen, then sing the names back.", kind = .Echo, tones = TRIAD, shortest = 3, longest = 3, leap = 7, rounds = 6, beat = 0.85},
		{id = "home-tell", title = "Name what you hear", how = "No singing. Hear Do, then a pattern, and pick its names.", kind = .Tell, tones = TRIAD, shortest = 1, longest = 2, leap = 7, rounds = 8, beat = 0.8},
		{id = "home-names", title = "Sing from the name", how = "You only hear Do. Hear the rest inside first, then sing it. The pattern sounds after you.", kind = .Names, tones = TRIAD, shortest = 2, longest = 3, leap = 7, rounds = 6, beat = 0.9},
	}},
	{"First steps: Do Re Mi", "Walking up and down from home, one step at a time.", {
		{id = "drm-echo", title = "Walk up, walk down", how = "Re is a step away from home and wants to move on. Listen, then sing back.", kind = .Echo, tones = DRM, shortest = 3, longest = 4, leap = 2, rounds = 6, beat = 0.75},
		{id = "drm-tell", title = "Do, Re or Mi?", how = "No singing. Hear Do, then a pattern, and pick its names.", kind = .Tell, tones = DRM, shortest = 1, longest = 3, leap = 4, rounds = 8, beat = 0.75},
		{id = "drm-names", title = "Do Re Mi from the name", how = "You only hear Do. Hear the rest inside first, then sing it.", kind = .Names, tones = DRM, shortest = 3, longest = 4, leap = 4, rounds = 6, beat = 0.75},
		{id = "drm-hot", title = "Hot Cross Buns", how = "Your first tune: three notes. Hear a phrase, then sing it in names.", kind = .Tune, tune = HOT_CROSS, beat = 0.65},
		{id = "drm-clair", title = "Au clair de la lune", how = "Same three notes, longer breath.", kind = .Tune, tune = AU_CLAIR, beat = 0.6},
	}},
	{"Five friendly notes", "Do Re Mi Sol La. No two of them are close neighbours, so they are easy to tell apart. Many folk songs use only these.", {
		{id = "penta-call", title = "The calling notes", how = "Sol–Mi is how children call each other everywhere. La sits just above.", kind = .Echo, tones = CALL_LA, shortest = 3, longest = 4, leap = 5, rounds = 6, beat = 0.7},
		{id = "penta-rain", title = "Rain, rain, go away", how = "The calling notes as a rhyme.", kind = .Tune, tune = RAIN, beat = 0.6},
		{id = "penta-echo", title = "All five", how = "Listen to the whole pattern before you sing. No hurry.", kind = .Echo, tones = PENTA, shortest = 3, longest = 5, leap = 5, rounds = 7, beat = 0.7},
		{id = "penta-tell", title = "Which of the five?", how = "No singing. Hear Do, then a pattern, and pick its names.", kind = .Tell, tones = PENTA, shortest = 1, longest = 3, leap = 7, rounds = 8, beat = 0.7},
		{id = "penta-names", title = "Five from the name", how = "You only hear Do. Lean on Do and Sol to find the others.", kind = .Names, tones = PENTA, shortest = 3, longest = 4, leap = 5, rounds = 6, beat = 0.75},
		{id = "penta-mary", title = "Mary had a little lamb", how = "Hear a phrase, then sing it in names.", kind = .Tune, tune = MARY, beat = 0.55},
	}},
	{"Below and above", "The same names again, one octave lower or higher. A dot under or over the name shows which.", {
		{id = "wide-home", title = "Home from anywhere", how = "The pattern may stop above or below Do. Sing the nearest Do.", kind = .Home, tones = PENTA_WIDE, shortest = 4, longest = 5, leap = 7, rounds = 6, beat = 0.6},
		{id = "wide-low", title = "Low Sol, low La", how = "Go under home and come back.", kind = .Echo, tones = {-5, -3, 0, 2, 4}, shortest = 3, longest = 5, leap = 5, rounds = 7, beat = 0.7},
		{id = "wide-high", title = "High Do", how = "The octave: the same name, one floor up.", kind = .Echo, tones = {0, 4, 7, 9, 12}, shortest = 3, longest = 5, leap = 12, rounds = 7, beat = 0.7},
		{id = "wide-grace", title = "Amazing Grace", how = "Five notes and a low Sol to begin with. Take a breath before each phrase.", kind = .Tune, tune = GRACE, beat = 0.7},
	}},
	{"Fa", "Fa sits right on top of Mi and leans down to it. That small step is what makes it different.", {
		{id = "fa-lean", title = "Fa leans on Mi", how = "Notice how close Fa and Mi are. Do not let Fa sag.", kind = .Echo, tones = FIVE, shortest = 3, longest = 5, leap = 3, rounds = 7, beat = 0.7},
		{id = "fa-tell", title = "Mi or Fa?", how = "No singing. Hear Do, then a pattern, and pick its names.", kind = .Tell, tones = FIVE, shortest = 1, longest = 3, leap = 7, rounds = 8, beat = 0.7},
		{id = "fa-names", title = "Fa from the name", how = "You only hear Do.", kind = .Names, tones = FIVE, shortest = 3, longest = 4, leap = 5, rounds = 6, beat = 0.7},
		{id = "fa-ode", title = "Ode to Joy", how = "All steps, no jumps. Beethoven trusted five notes.", kind = .Tune, tune = ODE, beat = 0.55},
		{id = "fa-twinkle", title = "Twinkle, twinkle", how = "It opens with the jump you know best: Do to Sol.", kind = .Tune, tune = TWINKLE, beat = 0.55},
		{id = "fa-frere", title = "Frère Jacques", how = "Fa on the way up, and a low Sol at the end.", kind = .Tune, tune = FRERE, beat = 0.55},
	}},
	{"Ti and the whole scale", "Ti hangs right under Do and pulls up to it. With Ti the scale is complete.", {
		{id = "ti-pull", title = "Ti pulls to Do", how = "Sing Ti high: it is almost Do.", kind = .Echo, tones = TOP, shortest = 3, longest = 4, leap = 4, rounds = 7, beat = 0.7},
		{id = "ti-scale", title = "Up and down the scale", how = "Step by step, from any starting note.", kind = .Echo, tones = SCALE, shortest = 4, longest = 6, leap = 2, rounds = 7, beat = 0.6},
		{id = "ti-tell", title = "Any of the seven", how = "No singing. Hear Do, then a pattern, and pick its names.", kind = .Tell, tones = SCALE, shortest = 1, longest = 3, leap = 7, rounds = 10, beat = 0.7},
		{id = "ti-names", title = "Seven from the name", how = "You only hear Do.", kind = .Names, tones = SCALE, shortest = 3, longest = 5, leap = 4, rounds = 7, beat = 0.7},
		{id = "ti-joy", title = "Joy to the World", how = "It starts with the whole scale, going down.", kind = .Tune, tune = JOY_WORLD, beat = 0.65},
		{id = "ti-noel", title = "The First Noel", how = "Up to high Do through Ti.", kind = .Tune, tune = FIRST_NOEL, beat = 0.75},
	}},
	{"Leaps and long memory", "Longer patterns, wider jumps, and home kept in your head.", {
		{id = "leap-chords", title = "Jumps you can lean on", how = "Aim for the note before you leave the last one.", kind = .Echo, tones = SCALE, shortest = 4, longest = 5, leap = 9, rounds = 7, beat = 0.7},
		{id = "leap-apart", title = "Carry home with you", how = "Do sounds only once, at the start. Keep it in your ear through every round.", kind = .Names, tones = SCALE_WIDE, shortest = 3, longest = 4, leap = 7, rounds = 6, beat = 0.75, apart = true},
		{id = "leap-long", title = "Seven notes at once", how = "Hear it as two small shapes instead of seven notes.", kind = .Echo, tones = SCALE_WIDE, shortest = 6, longest = 7, leap = 5, rounds = 6, beat = 0.55},
		{id = "leap-tell", title = "Write it down", how = "No singing. Four or five notes to name.", kind = .Tell, tones = SCALE_WIDE, shortest = 4, longest = 5, leap = 7, rounds = 6, beat = 0.65},
	}},
	{"La as home", "Rest on La instead of Do and the same names turn minor. Many quiet folk songs live here.", {
		{id = "la-home", title = "Find La", how = "The pattern stops short. This time the resting note is La.", kind = .Home, tones = LA_FIVE, shortest = 4, longest = 5, leap = 4, rounds = 6, beat = 0.7, home = -3},
		{id = "la-echo", title = "Around La", how = "Same names, darker light.", kind = .Echo, tones = LA_SCALE, shortest = 4, longest = 5, leap = 4, rounds = 7, beat = 0.7, home = -3},
		{id = "la-names", title = "La from the name", how = "You only hear La.", kind = .Names, tones = LA_SCALE, shortest = 3, longest = 5, leap = 4, rounds = 6, beat = 0.7, home = -3},
		{id = "la-si", title = "Si, the raised Sol", how = "Si pulls up to La just as Ti pulls up to Do.", kind = .Echo, tones = LA_SHARP, shortest = 4, longest = 5, leap = 4, rounds = 7, beat = 0.7, home = -3},
		{id = "la-scarborough", title = "Scarborough Fair", how = "The old English tune. One raised note, Fi, gives it its colour.", kind = .Tune, tune = SCARBOROUGH, beat = 0.55, home = -3},
		{id = "la-greensleeves", title = "Greensleeves", how = "A long line with Si near the end.", kind = .Tune, tune = GREENSLEEVES, beat = 0.55, home = -3},
	}},
	{"Between the wires", "Notes outside the scale. On the way up they are called Di Ri Fi Si Li, on the way down Te Le Se Me Ra.", {
		{id = "chroma-fi", title = "Fi, just under Sol", how = "Sing Sol, dip to Fi, return.", kind = .Echo, tones = WITH_FI, shortest = 4, longest = 5, leap = 4, rounds = 7, beat = 0.7},
		{id = "chroma-te", title = "Te, the soft one", how = "Te falls to La where Ti would climb to Do.", kind = .Echo, tones = WITH_TE, shortest = 4, longest = 5, leap = 4, rounds = 7, beat = 0.7},
		{id = "chroma-tell", title = "Spot the stranger", how = "No singing. Some notes are outside the scale.", kind = .Tell, tones = CHROMA, shortest = 3, longest = 4, leap = 5, rounds = 8, beat = 0.7},
		{id = "chroma-echo", title = "All twelve", how = "Home stays home, whatever happens around it.", kind = .Echo, tones = CHROMA, shortest = 5, longest = 7, leap = 5, rounds = 7, beat = 0.6},
		{id = "chroma-names", title = "All twelve from the name", how = "You only hear Do. This is as hard as it gets here.", kind = .Names, tones = CHROMA, shortest = 4, longest = 6, leap = 4, rounds = 7, beat = 0.7},
	}},
}

MIX_LEVEL := Level{id = "mix", title = "Daily mix", how = "A few rounds of everything you have met, with your weak notes coming up more often.", kind = .Mix, rounds = 8, beat = 0.7}

level_by_id :: proc(id: string) -> (^Level, int, int) {
	for &st, si in STEPS {
		for &l, li in st.levels {
			if l.id == id {
				return &l, si, li
			}
		}
	}
	if id == MIX_LEVEL.id {
		return &MIX_LEVEL, -1, 0
	}
	return nil, -1, -1
}

level_minutes :: proc(l: ^Level) -> int {
	if l.kind == .Tune {
		return 2
	}
	per := f64(l.shortest + l.longest) * l.beat + 5
	return max(int(per * f64(l.rounds) / 60 + 0.6), 1)
}

// A pattern a voice can follow: starts near rest, moves by at most `leap`, does not sit still,
// and notes with a higher weight come up more often. `home_end` finishes on home.
make_pattern :: proc(tones: []int, count, leap, home: int, weight: ^[12]f32, home_end: bool, allocator := context.allocator) -> []int {
	allowed :: proc(from, to, leap: int) -> bool {
		d := abs(to - from)
		// A note outside the scale is reached and left by a step
		return d > 0 && d <= (is_diatonic(from) && is_diatonic(to) ? leap : 2)
	}
	out := make([]int, count, allocator)
	n := len(tones)
	// fits[k*n + i]: from tone i, k more notes can follow and the last one is a good ending
	fits := make([]bool, count * n, context.temp_allocator)
	fill :: proc(fits: []bool, tones: []int, count, leap, home: int, home_end: bool) -> bool {
		n := len(tones)
		for t, i in tones {
			fits[i] = !home_end || mod12(t - home) == 0
		}
		for k in 1 ..< count {
			for t, i in tones {
				fits[k * n + i] = false
				for u, j in tones {
					fits[k * n + i] ||= fits[(k - 1) * n + j] && allowed(t, u, leap)
				}
			}
		}
		for f in fits[(count - 1) * n:] {
			if f {
				return true
			}
		}
		return false
	}
	// A level without home in it (Sol Mi La) ends where it likes
	ends_home := false
	for t in tones {
		ends_home ||= home_end && mod12(t - home) == 0
	}
	reach := leap
	for !fill(fits, tones, count, reach, home, ends_home) && reach < 24 {
		reach += 1
	}
	w := make([]f32, n, context.temp_allocator)
	for i in 0 ..< count {
		total: f32
		left := count - 1 - i
		for t, k in tones {
			v: f32 = weight != nil ? 1 + weight[mod12(t)] : 1
			if !fits[left * n + k] || i > 0 && !allowed(out[i - 1], t, reach) {
				v = 0
			} else if i == 0 {
				v *= t == home ? 4 : abs(t - home) <= 7 ? 1 : 0.1
			} else if i > 1 && t == out[i - 2] {
				v *= 0.45 // no trills
			}
			w[k] = v
			total += v
		}
		r := rand.float32() * total
		for v, k in w {
			if v <= 0 {
				continue
			}
			out[i] = tones[k]
			r -= v
			if r <= 0 {
				break
			}
		}
	}
	return out
}
