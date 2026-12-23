package solfejonator

import "core:math"
import ui "vinland:vui"
import "vinland:vui/app"

// ---------------------------------------------------------------------------
// Calm motion. A level changes phase every few seconds, for minutes on end, so nothing may jump:
// grounds morph between close colours, words cross over in one fixed place, birds glide or fade.
// ---------------------------------------------------------------------------

GROUND_RATE :: 3.0 // per second; about a second from one ground to the next
GLIDE_RATE  :: 6.0
FADE_RATE   :: 5.0
WORD_TIME   :: 0.45 // one text out and the next one in

ease :: proc(from, to, rate: f32) -> f32 {
	v := from + (to - from) * (1 - math.exp(-rate * s.dt))
	if abs(v - to) < 0.0015 {
		return to
	}
	app.request_redraw(APP)
	return v
}

// The ground of the screens where singing happens
ground_to :: proc(want: ui.Color) -> ui.Color {
	want := s.settings.reduce_motion ? GROUND : want
	if s.ground.a == 0 {
		s.ground = GROUND
	}
	for i in 0 ..< 3 {
		s.ground[i] = ease(s.ground[i], want[i], GROUND_RATE)
	}
	s.ground.a = 1
	return s.ground
}

// ---------------------------------------------------------------------------
// A line of text that crosses over to the next one
// ---------------------------------------------------------------------------

Fader :: struct {
	was, now:     [160]u8,
	was_n, now_n: int,
	at:           f32, // 0..1, the change is over at 1
}

fader :: proc(f: ^Fader, text, class: string) {
	if text != string(f.now[:f.now_n]) {
		if f.at >= 0.5 || f.now_n == 0 && f.was_n == 0 {
			f.was = f.now
			f.was_n = f.now_n
			f.at = f.was_n == 0 ? 0.5 : 0
		}
		f.now_n = copy(f.now[:], text)
	}
	if f.at < 1 {
		f.at = min(f.at + s.dt / WORD_TIME, 1)
		app.request_redraw(APP)
	}
	shown, alpha := string(f.now[:f.now_n]), clamp(f.at * 2 - 1, 0, 1)
	if f.at < 0.5 {
		shown, alpha = string(f.was[:f.was_n]), 1 - f.at * 2
	}
	// An empty line keeps its height
	ui.text(shown == "" ? " " : shown, class)
	ui.last_style().opacity = alpha
}

// ---------------------------------------------------------------------------
// Birds that glide to a new place, or fade when they have none
// ---------------------------------------------------------------------------

Moving_Bird :: struct {
	bird:  Bird, // its strings point into `name`
	name:  [32]u8,
	alpha: f32,
	sing:  f32, // how far the beak is open
	stays: bool,
}

Chart_Anim :: struct {
	birds:  [dynamic]Moving_Bird,
	lo, hi: f32,
	most:   f32,
	ready:  bool,
	glide:  bool, // birds may cross the chart; else they only fade
}

chart_anim_free :: proc(a: ^Chart_Anim) {
	delete(a.birds)
	a^ = {}
}

// Brings the birds on screen one step closer to the ones asked for
chart_step :: proc(a: ^Chart_Anim, birds: []Bird, lo, hi, most: f32) {
	still := s.settings.reduce_motion
	if !a.ready {
		a.ready = true
		a.lo, a.hi, a.most = lo, hi, most
	}
	glide_rate: f32 = still ? 1000 : GLIDE_RATE
	a.lo = ease(a.lo, lo, glide_rate)
	a.hi = ease(a.hi, hi, glide_rate)
	a.most = ease(a.most, most, glide_rate)
	for &m in a.birds {
		m.stays = false
	}
	new_from := len(a.birds)
	for b in birds {
		best := -1
		for m, i in a.birds[:new_from] {
			if m.stays || m.bird.semis != b.semis || m.bird.step != b.step || m.bird.name != b.name || m.bird.note != b.note {
				continue
			}
			if (!a.glide || still) && abs(m.bird.x - b.x) > 0.01 {
				continue
			}
			if best < 0 || abs(m.bird.x - b.x) < abs(a.birds[best].bird.x - b.x) {
				best = i
			}
		}
		if best < 0 {
			append(&a.birds, Moving_Bird{bird = b})
			best = len(a.birds) - 1
		}
		m := &a.birds[best]
		m.stays = true
		m.bird.x = ease(m.bird.x, b.x, glide_rate)
		m.bird.wide = b.wide
		m.sing = ease(m.sing, b.singing ? 1 : 0, still ? 1000 : 12)
	}
	leaving := false
	for m in a.birds {
		leaving ||= !m.stays && m.alpha > 0.25
	}
	for i := len(a.birds) - 1; i >= 0; i -= 1 {
		m := &a.birds[i]
		if m.stays {
			// Newcomers wait until there is room for them
			if !leaving {
				m.alpha = ease(m.alpha, 1, FADE_RATE)
			}
		} else {
			m.alpha = ease(m.alpha, 0, FADE_RATE)
			m.sing = ease(m.sing, 0, 12)
			if m.alpha < 0.02 {
				ordered_remove(&a.birds, i)
			}
		}
	}
	for &m in a.birds {
		// The array may have moved, and the asked birds live for one frame only
		n := m.stays && len(m.bird.name) <= 16 ? copy(m.name[:16], m.bird.name) : len(m.bird.name)
		k := copy(m.name[16:], m.bird.note)
		m.bird.name = string(m.name[:min(n, 16)])
		m.bird.note = string(m.name[16:][:k])
	}
}
