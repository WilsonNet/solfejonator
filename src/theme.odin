package solfejonator

import ui "vinland:vui"
import "vinland:vui/fonts"
import "vinland:vui/icons"

hex :: proc "contextless" (v: u32) -> ui.Color {
	return {f32(v >> 16 & 255) / 255, f32(v >> 8 & 255) / 255, f32(v & 255) / 255, 1}
}

GROUND  := hex(0xe4f0d3) // pale leaf
SEAM    := hex(0xbfd6a8)
HEDGE   := hex(0x1f4033) // rail, wires and ink
MUTED   := hex(0x486353)
YELLOW  := hex(0xf4c430) // the one thing to press
BLUE    := hex(0x0b6c98) // where you are
PAPER   := hex(0xf8fcf0)
DUSK    := hex(0xd3e4ea) // the pause to hear it inside
SUN     := hex(0xf1f8cc) // your turn
BRICK   := hex(0xa5341a)

Plumage :: struct {
	body, wing: ui.Color,
}

// One bird per scale step, the same on every screen. The name stands with it, unless the learner turned names off.
PLUMAGE := [7]Plumage {
	{hex(0xe8622a), hex(0xad3f13)}, // Do  robin
	{hex(0x5d7180), hex(0x3b4b57)}, // Re  wagtail
	{hex(0xf0b90b), hex(0xb3830a)}, // Mi  goldfinch
	{hex(0x6d9a1f), hex(0x466810)}, // Fa  greenfinch
	{hex(0x0b77a8), hex(0x07506f)}, // Sol kingfisher
	{hex(0x7450a8), hex(0x4d3178)}, // La  starling
	{hex(0xd1497c), hex(0x962a53)}, // Ti  rosefinch
}

IC: icons.Icons

theme_apply :: proc(ctx: ^ui.Context) {
	f := &ctx.fonts
	fonts.register(ctx)
	ui.font_register(f, "Nunito Sans", #load("../assets/fonts/NunitoSans-500.ttf"), 500)
	ui.font_register(f, "Nunito Sans", #load("../assets/fonts/NunitoSans-500.ttf"), 400)
	ui.font_register(f, "Nunito Sans", #load("../assets/fonts/NunitoSans-700.ttf"), 700)
	ui.font_register(f, "Nunito Sans", #load("../assets/fonts/NunitoSans-800.ttf"), 800)
	ui.font_register(f, "Nunito Sans", #load("../assets/fonts/NunitoSans-900.ttf"), 900)
	ui.font_register_fallback(f, "Accidentals", #load("../assets/fonts/NotoMusic-Accidentals.ttf"))
	fonts.register_system_fallbacks(ctx)
	IC = icons.register(ctx)
	t := &ctx.theme
	t.fonts["sans"] = "Nunito Sans"
	set :: proc(t: ^ui.Theme, name: string, c: ui.Color) {
		ui.theme_set_color(t, name, c, c)
	}
	set(t, "ground", GROUND)
	set(t, "seam", SEAM)
	set(t, "hedge", HEDGE)
	set(t, "hedge-soft", hex(0x2d5545))
	set(t, "muted", MUTED)
	set(t, "action", YELLOW)
	set(t, "action-hi", hex(0xffd65a))
	set(t, "here", BLUE)
	set(t, "paper", PAPER)
	set(t, "leaf", hex(0xd4e6bd))
	set(t, "brick", BRICK)
	set(t, "canvas", GROUND)
	set(t, "ink", HEDGE)
	set(t, "accent", HEDGE)
	set(t, "surface-hi", hex(0x9dba86))
	set(t, "ink-muted", MUTED)
	ui.set_dark(false)
	ui.theme_changed()
}
