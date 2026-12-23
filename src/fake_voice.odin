package solfejonator

import "core:math"

// A sung-like sound: twelve harmonics through two formants, vibrato, breath noise
fake_voice :: proc(notes: []Target, cents: []f32, rate: int, total: f32, octave := 0) -> []f32 {
	out := make([]f32, int(total * f32(rate)))
	seed: u32 = 77
	for t, i in notes {
		phase: f64
		n := int(t.d * f32(rate))
		for k in 0 ..< n {
			at := int(t.t * f32(rate)) + k
			if at >= len(out) {
				break
			}
			sec := f64(k) / f64(rate)
			c := i < len(cents) ? f64(cents[i]) : 0
			vib := sec > 0.25 ? 20 * math.sin(math.TAU * 5.5 * sec) : 0
			scoop := -80 * math.exp(-sec * 25)
			f := 440 * math.pow(2, (f64(t.midi + octave - 69) + (c + vib + scoop) / 100) / 12)
			phase += f / f64(rate)
			s: f64
			for h in 1 ..= 12 {
				fh := f * f64(h)
				formant := 1 / (1 + math.pow((fh - 600) / 250, 2)) + 0.5 / (1 + math.pow((fh - 1200) / 300, 2)) + 0.04
				s += formant * math.sin(math.TAU * phase * f64(h))
			}
			seed = seed * 1664525 + 1013904223
			env := min(f64(k) / (0.03 * f64(rate)), f64(n - k) / (0.05 * f64(rate)), 1)
			out[at] += f32((s * 0.12 + (f64(seed >> 16) / 65536 - 0.5) * 0.01) * env)
		}
	}
	return out
}
