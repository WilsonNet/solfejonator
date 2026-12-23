package solfejonator

import "core:math"
import "core:strings"
import ui "vinland:vui"

// ---------------------------------------------------------------------------
// Notes as birds on wires. Height is always semitones, fitted to the range in use; wires are the
// scale and the thick one is home. The same chart serves one note and a two-octave phrase with
// notes outside the scale: birds lose detail as they get smaller, then only their shape is left.
// ---------------------------------------------------------------------------

Bird :: struct {
	semis:   int,
	step:    int, // whose feathers it wears, 0 = Do … 6 = Ti
	x, wide: f32, // centre and width of its place, 0..1 of the chart
	name:    string,
	ghost:   bool, // where a note should have been
	singing: bool,
	cents:   f32,  // how far off its place it sits
	note:    string, // under the name
	beak:    f32, // open, 0..1, for birds in motion
	alpha:   f32, // 0 = not in motion, fully there
	over:    bool, // name above the bird, because the place it missed is right below
	trace:   [][2]f32, // the voice: x 0..1 of the chart, y semitones above Do
}

Chart :: struct {
	birds:   []Bird,
	home:    int, // where rest is, above Do
	lo, hi:  int, // range to show; birds widen it
	home_name: string,
	ladder:  bool, // every note once, low to high: neighbours may share width
	live:    ^Chart_Anim, // set: birds glide and fade instead of jumping
	ground:  ui.Color, // behind the names; the leaf ground when not set
}

BIRD_LARGE :: 42
BIRD_SMALL :: 13 // below this, no wing, beak or eye

chart :: proc(class: string, c: Chart, loc := #caller_location) {
	d := new(Chart, context.temp_allocator)
	d^ = c
	ui.canvas(class, chart_draw, d, loc = loc)
}

// A raised note wears the feathers of the step below it, a lowered one of the step above: Li is a
// kind of La, Te is a kind of Ti
bird_step :: proc(semis, going: int) -> int {
	return degree_step(is_diatonic(semis) || going >= 0 ? semis : semis + 1)
}

// Evenly spread birds for a pattern
birds_of :: proc(semis: []int, beats: []f32, n: Naming, allocator := context.temp_allocator) -> []Bird {
	out := make([]Bird, len(semis), allocator)
	total: f32
	for i in 0 ..< len(semis) {
		total += beats != nil ? max(beats[i], 0.75) : 1
	}
	at: f32
	for x, i in semis {
		w := (beats != nil ? max(beats[i], 0.75) : 1) / total
		going := 0
		if !is_diatonic(x) {
			next := i + 1 < len(semis) ? semis[i + 1] : i > 0 ? x + (x - semis[i - 1]) : x
			going = next > x ? 1 : next < x ? -1 : 0
		}
		sp := n.spelling == .Letters ? Spelling.Ti : n.spelling
		out[i] = {semis = x, step = bird_step(x, going), x = at + w / 2, wide = w, name = degree_name(x, sp, going)}
		at += w
	}
	return out
}

@(private = "file")
chart_draw :: proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
	c := cast(^Chart)data
	lo, hi := f32(c.lo), f32(c.hi)
	most: f32 = 1
	for b in c.birds {
		y := f32(b.semis) + clamp(b.cents / 100, -14, 14)
		lo = min(lo, f32(b.semis), y)
		hi = max(hi, f32(b.semis), y)
		most = max(most, 1 / max(b.wide, 0.01))
	}
	if hi - lo < 7 {
		mid := (hi + lo) / 2
		lo, hi = mid - 3.5, mid + 3.5
	}
	PAD :: 26
	left := r.x + PAD + 26
	wide := r.w - 2 * PAD - 26
	if c.live != nil {
		chart_step(c.live, c.birds, lo, hi, most)
		lo, hi, most = c.live.lo, c.live.hi, c.live.most
		moving := make([]Bird, len(c.live.birds), context.temp_allocator)
		for m, i in c.live.birds {
			moving[i] = m.bird
			moving[i].beak = m.sing
			moving[i].alpha = max(m.alpha, 0.001)
		}
		c.birds = moving
	}
	back := c.ground.a > 0 ? c.ground : GROUND
	size := clamp(min(wide / most * (c.ladder ? 0.44 : 0.27), r.h / (hi - lo + 4) * 1.15), 7, BIRD_LARGE)
	text := clamp(size * 0.8, 13, 30)
	over := false
	for b in c.birds {
		over ||= b.over && f32(b.semis) + b.cents / 100 > hi - 3
	}
	top := r.y + size * 2.4 + 8 + (over ? text + 26 : 0)
	bottom := r.y + r.h - size * 0.6 - text * 2.5 - 8
	per := (bottom - top) / (hi - lo)
	sag := min(r.h * 0.018, 12)
	height :: proc(semi, lo, per, bottom, sag, u: f32) -> f32 {
		return bottom - (semi - lo) * per + sag * 4 * u * (1 - u)
	}

	// Wires
	for k in int(math.floor(lo)) - 2 ..= int(math.ceil(hi)) + 2 {
		if !is_diatonic(k) {
			continue
		}
		y0 := height(f32(k), lo, per, bottom, sag, 0)
		if y0 < r.y + 4 || y0 > r.y + r.h - 6 {
			continue
		}
		home := mod12(k - c.home) == 0
		pts: [25][2]f32
		for &p, i in pts {
			u := f32(i) / 24
			p = {r.x + r.w * u, height(f32(k), lo, per, bottom, sag, u)}
		}
		col := HEDGE
		// Wires that slide out of the chart do not vanish at once
		col.a = (home ? 1 : 0.42) * clamp(min(y0 - r.y - 4, r.y + r.h - 6 - y0) / 14, 0, 1)
		ui.draw_polyline(ctx, pts[:], col, home ? 3.5 : 1.6)
		if home && c.home_name != "" {
			ui.draw_text(ctx, {r.x + PAD, y0 - 7}, c.home_name, 15, HEDGE, "Nunito Sans", 800)
		}
	}

	place :: proc(b: Bird, left, wide: f32) -> f32 {
		return left + wide * b.x
	}
	for b in c.birds {
		if len(b.trace) > 1 {
			pts := make([][2]f32, len(b.trace), context.temp_allocator)
			for p, i in b.trace {
				u := (left + wide * p.x - r.x) / r.w
				pts[i] = {left + wide * p.x, height(clamp(p.y, lo - 1.5, hi + 1.5), lo, per, bottom, sag, u)}
			}
			col := PLUMAGE[b.step].wing
			col.a = 0.55
			ui.draw_polyline(ctx, pts, col, 3)
		}
	}
	for b in c.birds {
		x := place(b, left, wide)
		u := (x - r.x) / r.w
		y := height(f32(b.semis) + clamp(b.cents / 100, -14, 14), lo, per, bottom, sag, u)
		p := PLUMAGE[b.step]
		there := b.alpha > 0 ? b.alpha : 1
		if !is_diatonic(b.semis) && b.cents == 0 {
			// A twig between two wires for a note outside the scale
			ui.draw_line(ctx, {x - size * 1.3, y + 1}, {x + size * 1.3, y - 2}, toward(back, hex(0x6b4a2b), there), max(size * 0.16, 2.5))
		}
		if b.ghost {
			// Mixed with the ground, not see-through: its parts overlap
			p.body = back + (p.body - back) * 0.3
			p.body.a = 1
			p.wing = p.body
		}
		draw_bird(ctx, {x, y}, size, p, b.alpha > 0 ? b.beak : b.singing ? 1 : 0, b.ghost, there, back)
		if b.name != "" && (!b.ghost || b.note != "") {
			// Clear of the feet and of the voice drawn around them
			ty := y + max(size * 0.35, min(per * 0.45, 16)) + text * 1.05
			if b.over {
				// All of it above the crown: the note, and the dot of a low octave
				dot := b.semis < 0 ? text * 0.2 : 0
				ty = y - size * 2.05 - 4 - (b.note != "" ? 22 + dot : text * 0.12 + dot)
			}
			ink := HEDGE
			ink.a = there
			w := f32(len(b.name)) * text * 0.32
			if c.ladder && size * 2.6 > wide * b.wide {
				// No room below: the name goes in front of its own bird, where nothing else is
				x -= size * 1.75 + w
				ty = y - size * 0.35
			}
			plate := back
			plate.a = 0.82 * there
			ui.draw_rect(ctx, {x - w - 3, ty - text * 0.82, w * 2 + 6, text * 1.05}, plate, 5)
			ui.draw_text(ctx, {x, ty}, b.name, text, ink, "Nunito Sans", 900)
			// Octaves: a dot under the name for the one below, over it for the one above, as in number notation
			low: f32
			if o := int(math.floor(f32(b.semis) / 12)); o != 0 {
				ui.draw_circle(ctx, {x, o < 0 ? ty + text * 0.27 : ty - text * 0.95}, max(text * 0.1, 2), ink)
				low = o < 0 ? text * 0.2 : 0
			}
			if b.note != "" && text >= 13 {
				note := b.note
				if f32(len(note)) * clamp(text * 0.62, 12, 15) * 0.5 > wide * b.wide {
					// Crowded: "sounds like Di" becomes "like Di", "a bit low, fine" becomes "a bit low"
					note = strings.trim_suffix(strings.trim_prefix(note, "sounds "), ", fine")
				}
				nw := f32(len(note)) * clamp(text * 0.62, 12, 15) * 0.25
				ui.draw_rect(ctx, {x - nw - 3, ty + 7 + low, nw * 2 + 6, 15}, plate, 4)
				ui.draw_text(ctx, {x, ty + 18 + low}, note, clamp(text * 0.62, 12, 15), ink, "Nunito Sans", 700)
			}
		}
	}
}

// The answers of a naming round: one bird per note on one wire, so nothing gives the height away
Queue :: struct {
	names: []string,
	semis: []int,
	count: int,
}

queue :: proc(class: string, q: Queue, loc := #caller_location) {
	d := new(Queue, context.temp_allocator)
	d^ = q
	ui.canvas(class, proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
		q := cast(^Queue)data
		y := r.y + r.h - 46
		ui.draw_line(ctx, {r.x, y}, {r.x + r.w, y}, HEDGE, 2)
		step := min(r.w / f32(q.count + 1), 150)
		x := r.x + r.w / 2 - step * f32(q.count - 1) / 2
		for i in 0 ..< q.count {
			answered := i < len(q.semis)
			p := answered ? PLUMAGE[degree_step(q.semis[i])] : Plumage{SEAM, SEAM}
			draw_bird(ctx, {x, y}, 24, p, 0, !answered)
			ui.draw_text(ctx, {x, y + 32}, answered ? q.names[i] : "?", 23, HEDGE, "Nunito Sans", 900)
			x += step
		}
	}, d, loc = loc)
}

// `c` seen through `there` of itself, as a mixed colour and not see-through: the parts of a bird overlap
toward :: proc(back, c: ui.Color, there: f32) -> ui.Color {
	m := back + (c - back) * there
	// Nearly gone, it lets the wires behind it through, or it would cut holes in them
	m.a = clamp(there * 3, 0, 1)
	return m
}

// A bird of size `u` whose feet touch `at`
draw_bird :: proc(ctx: ^ui.Context, at: [2]f32, u: f32, p: Plumage, beak_open: f32 = 0, ghost := false, there: f32 = 1, ground := ui.Color{}) {
	back := ground.a > 0 ? ground : GROUND
	body, wing := toward(back, p.body, there), toward(back, p.wing, there)
	hedge := toward(back, HEDGE, there)
	o := [2]f32{at.x, at.y - u * (0.86 + 0.12 * beak_open)}
	pt :: proc(o: [2]f32, u, x, y: f32) -> [2]f32 {
		return {o.x + x * u, o.y + y * u}
	}
	leg := ghost ? body : hedge
	ui.draw_line(ctx, pt(o, u, -0.12, 0.4), {o.x - u * 0.12, at.y}, leg, max(u * 0.09, 1.2))
	ui.draw_line(ctx, pt(o, u, 0.16, 0.4), {o.x + u * 0.16, at.y}, leg, max(u * 0.09, 1.2))
	if u < BIRD_SMALL {
		ui.draw_triangle(ctx, pt(o, u, -0.5, -0.15), pt(o, u, -1.5, 0.45), pt(o, u, -0.4, 0.45), wing)
		ui.draw_line(ctx, pt(o, u, -0.35, 0.05), pt(o, u, 0.3, -0.1), body, u * 1.05)
		ui.draw_circle(ctx, pt(o, u, 0.6, -0.5), u * 0.46, body)
		ui.draw_triangle(ctx, pt(o, u, 0.95, -0.72), pt(o, u, 1.4, -0.5), pt(o, u, 0.95, -0.34), ghost ? body : hedge)
		return
	}
	// Tail
	ui.draw_quad(ctx, {pt(o, u, -0.5, -0.12), pt(o, u, -1.62, 0.24), pt(o, u, -1.5, 0.52), pt(o, u, -0.4, 0.46)}, wing)
	// Body and head
	ui.draw_line(ctx, pt(o, u, -0.42, 0.08), pt(o, u, 0.34, -0.1), body, u * 1.12)
	ui.draw_line(ctx, pt(o, u, 0.3, -0.12), pt(o, u, 0.62, -0.62), body, u * 0.86)
	ui.draw_circle(ctx, pt(o, u, 0.66, -0.66), u * 0.49, body)
	if ghost {
		return
	}
	// Breast
	light := ui.Color{1, 1, 1, 0.28 * there}
	ui.draw_line(ctx, pt(o, u, 0.12, 0.2), pt(o, u, 0.52, -0.06), light, u * 0.42)
	// Wing: a drop, round at the shoulder, its tip inside the body
	{
		R :: 0.27
		c := [2]f32{0.06, -0.12}
		tip := [2]f32{-0.86, 0.26}
		d := [2]f32{c.x - tip.x, c.y - tip.y}
		far := math.sqrt(d.x * d.x + d.y * d.y)
		dir := math.atan2(d.y, d.x)
		half := math.asin(f32(R) / far)
		reach := math.sqrt(far * far - R * R)
		a := [2]f32{tip.x + reach * math.cos(dir + half), tip.y + reach * math.sin(dir + half)}
		b := [2]f32{tip.x + reach * math.cos(dir - half), tip.y + reach * math.sin(dir - half)}
		ui.draw_circle(ctx, pt(o, u, c.x, c.y), u * R, wing)
		ui.draw_triangle(ctx, pt(o, u, tip.x, tip.y), pt(o, u, a.x, a.y), pt(o, u, b.x, b.y), wing)
	}
	// Beak: open while it sings
	beak := toward(back, hex(0x3a2a14), there)
	k := beak_open
	ui.draw_triangle(ctx, pt(o, u, 1.06, -0.86), pt(o, u, 1.6 + 0.02 * k, -0.64 - 0.38 * k), pt(o, u, 1.1, -0.64 - 0.02 * k), beak)
	ui.draw_triangle(ctx, pt(o, u, 1.09, -0.66 + 0.04 * k), pt(o, u, 1.6 - 0.1 * k, -0.62 + 0.2 * k), pt(o, u, 1.02, -0.47), beak)
	ui.draw_circle(ctx, pt(o, u, 0.78, -0.76), u * 0.15, toward(back, PAPER, there))
	ui.draw_circle(ctx, pt(o, u, 0.8, -0.76), u * 0.09, toward(back, hex(0x14231c), there))
}
