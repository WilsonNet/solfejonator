package solfejonator

import "base:intrinsics"
import "core:math"
import "core:simd"
import "core:slice"

// ---------------------------------------------------------------------------
// Hearing a voice: which note is sung, every 10 ms, from a finished recording.
//
// YIN (de Cheveigné & Kawahara 2002) proposes several periods per frame, and a Viterbi pass picks
// the path through them, as in pYIN (Mauch & Dixon 2014). Whole-path choice is what keeps octave
// slips out, and it needs the future: one more reason the review comes after the take.
// ---------------------------------------------------------------------------

PITCH_RATE   :: 16000
PITCH_HOP    :: 160 // 10 ms
PITCH_WINDOW :: 800 // 50 ms
PITCH_FPS    :: PITCH_RATE / PITCH_HOP
PITCH_MIN_HZ :: 65.0
PITCH_MAX_HZ :: 1100.0

@(private = "file")
TAU_MAX :: 247 // PITCH_RATE / PITCH_MIN_HZ
@(private = "file")
TAU_MIN :: 14
@(private = "file")
CANDS :: 5

Pitch_Track :: struct {
	midi:  []f32, // fractional MIDI note per frame, 0 = no voice
	level: []f32, // loudness per frame (RMS)
}

pitch_track_destroy :: proc(p: ^Pitch_Track) {
	delete(p.midi)
	delete(p.level)
	p^ = {}
}

hz_to_midi :: proc "contextless" (hz: f32) -> f32 {
	return 69 + 12 * math.log2(hz / 440)
}

midi_to_hz :: proc "contextless" (midi: f32) -> f32 {
	return 440 * math.pow(2, (midi - 69) / 12)
}

// Windowed-sinc conversion to PITCH_RATE
pitch_resample :: proc(x: []f32, rate: int, allocator := context.allocator) -> []f32 {
	if rate == PITCH_RATE {
		return slice.clone(x, allocator)
	}
	HALF :: 12
	ratio := f64(rate) / PITCH_RATE
	cut := min(1.0, 1.0 / ratio) * 0.92
	reach := int(math.ceil(HALF / cut))
	out := make([]f32, int(f64(len(x)) / ratio), allocator)
	PHASES :: 64
	taps := reach * 2
	table := make([]f32, PHASES * taps, context.temp_allocator)
	for p in 0 ..< PHASES {
		sum: f64
		for k in 0 ..< taps {
			d := f64(k - reach + 1) - f64(p) / PHASES
			w := 0.5 + 0.5 * math.cos(math.PI * clamp(d / f64(reach), -1, 1))
			s := d == 0 ? 1 : math.sin(math.PI * d * cut) / (math.PI * d * cut)
			table[p * taps + k] = f32(s * w)
			sum += s * w
		}
		for k in 0 ..< taps {
			table[p * taps + k] /= f32(sum)
		}
	}
	for i in 0 ..< len(out) {
		at := f64(i) * ratio
		base := int(at)
		row := table[int((at - f64(base)) * PHASES) * taps:][:taps]
		first := base - reach + 1
		acc: f32
		if first >= 0 && first + taps <= len(x) {
			for c, k in row {
				acc += c * x[first + k]
			}
		} else {
			for c, k in row {
				if j := first + k; j >= 0 && j < len(x) {
					acc += c * x[j]
				}
			}
		}
		out[i] = acc
	}
	return out
}

@(private = "file")
Cand :: struct {
	midi: f32,
	cost: f32,
}

// Tracks the voice in `x` (mono, `rate` Hz)
pitch_track :: proc(x: []f32, rate: int, allocator := context.allocator) -> Pitch_Track {
	y := pitch_resample(x, rate, context.allocator)
	defer delete(y)
	// Rumble and hum sit below every voice
	{
		a := math.exp(f32(-math.TAU * 60.0 / PITCH_RATE))
		for _ in 0 ..< 2 {
			px, py: f32
			for &v in y {
				o := a * (py + v - px)
				px = v
				py = o
				v = o
			}
		}
	}
	span :: PITCH_WINDOW + TAU_MAX + 1
	n := max((len(y) - span) / PITCH_HOP + 1, 0)
	out := Pitch_Track{midi = make([]f32, n, allocator), level = make([]f32, n, allocator)}
	if n == 0 {
		return out
	}
	cands := make([][CANDS]Cand, n)
	counts := make([]int, n)
	defer delete(cands)
	defer delete(counts)

	loudest: f32
	for i in 0 ..< n {
		seg := y[i * PITCH_HOP:][:span]
		e: f32
		for v in seg[:PITCH_WINDOW] {
			e += v * v
		}
		out.level[i] = math.sqrt(e / PITCH_WINDOW)
		loudest = max(loudest, out.level[i])
	}
	gate := max(loudest * 0.03, 0.0008)

	d: [TAU_MAX + 1]f32
	for i in 0 ..< n {
		if out.level[i] < gate {
			continue
		}
		seg := y[i * PITCH_HOP:][:span]
		run: f32
		d[0] = 1
		#no_bounds_check for tau in 1 ..= TAU_MAX {
			s: #simd[8]f32
			for k := 0; k < PITCH_WINDOW; k += 8 {
				a := intrinsics.unaligned_load(cast(^#simd[8]f32)&seg[k])
				b := intrinsics.unaligned_load(cast(^#simd[8]f32)&seg[k + tau])
				df := a - b
				s += df * df
			}
			sum := simd.reduce_add_ordered(s)
			run += sum
			d[tau] = run > 0 ? sum * f32(tau) / run : 1
		}
		m := 0
		for tau in TAU_MIN ..< TAU_MAX {
			if d[tau] < 0.6 && d[tau] <= d[tau - 1] && d[tau] < d[tau + 1] {
				l, c, r := d[tau - 1], d[tau], d[tau + 1]
				q := l - 2 * c + r
				off := abs(q) > 1e-9 ? clamp(0.5 * (l - r) / q, -0.5, 0.5) : 0
				hz := PITCH_RATE / (f32(tau) + off)
				if hz < PITCH_MIN_HZ || hz > PITCH_MAX_HZ {
					continue
				}
				// Twice the period fits a voice as well as the period: prefer the shorter one
				cost := max(c - 0.25 * (l - r) * off, 0) + 0.0006 * f32(tau)
				cand := Cand{hz_to_midi(hz), cost}
				if m < CANDS {
					cands[i][m] = cand
					m += 1
				} else {
					worst := 0
					for k in 1 ..< CANDS {
						if cands[i][k].cost > cands[i][worst].cost {
							worst = k
						}
					}
					if cand.cost < cands[i][worst].cost {
						cands[i][worst] = cand
					}
				}
			}
		}
		counts[i] = m
	}

	// Viterbi: state CANDS = silence
	// Chosen on separated voices of rock songs, against a neural tracker: stricter values lose
	// breathy and rough singing, looser ones let wrong pitches in
	SILENCE  :: f32(0.40)
	SWITCH   :: f32(0.35)
	PER_SEMI :: f32(0.055)
	cost: [CANDS + 1]f32
	back := make([][CANDS + 1]i8, n)
	defer delete(back)
	for i in 0 ..< n {
		next: [CANDS + 1]f32
		for s in 0 ..= CANDS {
			if s < CANDS && s >= counts[i] {
				next[s] = 1e9
				continue
			}
			here := s == CANDS ? (counts[i] == 0 ? 0 : SILENCE) : cands[i][s].cost
			best: f32 = 1e9
			arg := CANDS
			if i == 0 {
				best = 0
			} else {
				for p in 0 ..= CANDS {
					if p < CANDS && p >= counts[i - 1] {
						continue
					}
					move: f32
					if (p == CANDS) != (s == CANDS) {
						move = SWITCH
					} else if s != CANDS {
						move = min(abs(cands[i][s].midi - cands[i - 1][p].midi) * PER_SEMI, 0.8)
					}
					if v := cost[p] + move; v < best {
						best = v
						arg = p
					}
				}
			}
			next[s] = best + here
			back[i][s] = i8(arg)
		}
		cost = next
	}
	s := 0
	for k in 1 ..= CANDS {
		if cost[k] < cost[s] {
			s = k
		}
	}
	for i := n - 1; i >= 0; i -= 1 {
		if s < CANDS && s < counts[i] {
			out.midi[i] = cands[i][s].midi
		}
		s = int(back[i][s])
	}
	// Coughs and consonants: a voice holds a pitch for at least 60 ms
	start := -1
	for i in 0 ..= n {
		on := i < n && out.midi[i] > 0
		if on && start < 0 {
			start = i
		}
		if !on && start >= 0 {
			if i - start < 6 {
				for k in start ..< i {
					out.midi[k] = 0
				}
			}
			start = -1
		}
	}
	return out
}

median :: proc(v: []f32) -> f32 {
	if len(v) == 0 {
		return 0
	}
	t := slice.clone(v, context.temp_allocator)
	slice.sort(t)
	return len(t) % 2 == 1 ? t[len(t) / 2] : (t[len(t) / 2 - 1] + t[len(t) / 2]) / 2
}
