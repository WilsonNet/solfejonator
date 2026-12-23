package solfejonator

import "core:fmt"
import "core:math"
import "core:testing"

@(test)
names_follow_the_system :: proc(t: ^testing.T) {
	mov := Naming{}
	d := Key{tonic = 2}
	testing.expect_value(t, note_name(62, d, mov), "Do")
	testing.expect_value(t, note_name(66, d, mov), "Mi")
	testing.expect_value(t, note_name(68, d, mov, 1), "Fi")
	testing.expect_value(t, note_name(72, d, mov, -1), "Te")
	testing.expect_value(t, note_name(66, d, {do_mode = .Fixed}), "Fa")
	testing.expect_value(t, note_name(66, d, {do_mode = .Fixed, spelling = .Romance}), "Fá")
	am := Key{tonic = 9, minor = true}
	testing.expect_value(t, note_name(69, am, mov), "La")
	testing.expect_value(t, note_name(68, am, mov), "Si")
	testing.expect_value(t, note_name(69, am, {minor = .Do_Based}), "Do")
	testing.expect_value(t, note_name(72, am, {minor = .Do_Based}), "Me")
	testing.expect_value(t, note_name(67, d, {spelling = .Letters}), "G")
	testing.expect_value(t, note_name(70, {tonic = 5}, {spelling = .Letters}), "B♭")
	testing.expect_value(t, note_name(69, d, {spelling = .So_Ti}), "So")
	testing.expect_value(t, note_name(73, d, {spelling = .Romance}), "Si")
	testing.expect_value(t, note_name(65, d, {spelling = .Numbers}), "♭3")
}

@(test)
voices_are_heard_within_a_few_cents :: proc(t: ^testing.T) {
	for midi in ([]int{41, 48, 55, 60, 67, 74, 79}) {
		x := fake_voice({{0.2, 1.2, midi}}, {13}, 48000, 1.7)
		defer delete(x)
		p := pitch_track(x, 48000)
		defer pitch_track_destroy(&p)
		m, ok := comfortable_note(&p)
		testing.expect(t, ok)
		testing.expectf(t, abs(m - f32(midi) - 0.13) < 0.10, "midi %d heard as %.2f", midi, m)
	}
	quiet := make([]f32, 48000)
	defer delete(quiet)
	p := pitch_track(quiet, 48000)
	defer pitch_track_destroy(&p)
	for m in p.midi {
		testing.expect_value(t, m, 0)
	}
}

@(test)
a_take_is_reviewed_note_by_note :: proc(t: ^testing.T) {
	asked := []Target{{0, 0.8, 60}, {0.8, 0.8, 62}, {1.6, 0.8, 64}, {2.4, 1.0, 60}}
	// Comes in a third of a second late, one octave down, Re 70 cents high, Fa instead of Mi
	sung := []Target{{0.33, 0.7, 60}, {1.13, 0.7, 62}, {1.93, 0.7, 65}, {2.73, 0.9, 60}}
	x := fake_voice(sung, {-10, 70, 0, 20}, 44100, 4.2, -12)
	defer delete(x)
	p := pitch_track(x, 44100)
	defer pitch_track_destroy(&p)
	g := grade_take(&p, asked)
	defer grade_destroy(&g)
	testing.expect_value(t, g.octave, -12)
	want := [4]Verdict{.In_Tune, .Near, .Other, .In_Tune}
	for w, i in want {
		testing.expectf(t, g.notes[i].verdict == w, "note %d: %v (%.0f cents), wanted %v", i, g.notes[i].verdict, g.notes[i].cents, w)
	}
	testing.expect_value(t, nearest_midi(g.notes[2]), 65)
	testing.expect(t, abs(g.notes[1].cents - 70) < 15)
	testing.expect_value(t, g.in_tune, 2)
}

@(test)
repeated_and_missing_notes :: proc(t: ^testing.T) {
	asked := []Target{{0, 0.6, 67}, {0.6, 0.6, 67}, {1.2, 0.6, 64}, {1.8, 0.6, 60}}
	x := fake_voice({{0.1, 0.5, 67}, {0.7, 0.5, 67}, {1.9, 0.6, 60}}, {}, 44100, 3)
	defer delete(x)
	p := pitch_track(x, 44100)
	defer pitch_track_destroy(&p)
	g := grade_take(&p, asked)
	defer grade_destroy(&g)
	want := [4]Verdict{.In_Tune, .In_Tune, .Missing, .In_Tune}
	for w, i in want {
		testing.expectf(t, g.notes[i].verdict == w, "note %d: %v %.0f, wanted %v", i, g.notes[i].verdict, g.notes[i].cents, w)
	}
	empty: Pitch_Track
	e := grade_take(&empty, asked)
	defer grade_destroy(&e)
	testing.expect_value(t, e.sung, 0)
	_ = fmt.tprint()
}

@(test)
instruments_sound_the_note_they_are_asked_for :: proc(t: ^testing.T) {
	a := new(Audio)
	defer free(a)
	a.volume = 0.6
	defer audio_shutdown(a)
	out := make([]f32, RATE * 2)
	defer delete(out)
	mono := make([]f32, RATE)
	defer delete(mono)
	for inst in Instrument {
		for midi in ([]int{50, 58, 65, 73}) {
			if inst == .Vibraphone && midi < 53 {
				continue // below the bars of the real thing its overtones drown the note
			}
			at := f64(a.pos) / RATE
			audio_note(a, inst, midi, at, 0.9)
			audio_mix(a, out)
			peak: f32
			for i in 0 ..< RATE {
				mono[i] = out[i * 2]
				peak = max(peak, abs(mono[i]))
			}
			p := pitch_track(mono, RATE)
			defer pitch_track_destroy(&p)
			m, ok := comfortable_note(&p)
			testing.expectf(t, ok && abs(m - f32(midi)) < 0.2, "%v %d heard as %.2f", inst, midi, m)
			testing.expectf(t, peak > 0.05 && peak < 1, "%v %d peak %.2f", inst, midi, peak)
			audio_hush(a, 0.001)
			audio_mix(a, out[:2000])
		}
	}
}

@(test)
songs_change_speed_and_key_apart :: proc(t: ^testing.T) {
	// The organ's A3 (four seconds of it) stands in for a song
	p := new(Song_Player)
	defer free(p)
	defer song_player_close(p)
	data := #load("../assets/sounds/organ/57.ogg")
	testing.expect(t, song_player_open(p, {"full"}, {data}))
	out := make([]f32, RATE * 2)
	defer delete(out)
	mono := make([]f32, RATE)
	defer delete(mono)
	for c in ([][2]int{{100, 0}, {60, 0}, {100, 3}, {75, -4}}) {
		song_player_seek(p, 0.5)
		p.playing = true
		p.speed = f64(c[0]) / 100
		p.shift = c[1]
		for &v in out {
			v = 0
		}
		song_player_mix(p, out)
		for i in 0 ..< RATE {
			mono[i] = out[i * 2]
		}
		tr := pitch_track(mono, RATE)
		defer pitch_track_destroy(&tr)
		m, ok := comfortable_note(&tr)
		testing.expectf(t, ok && abs(m - f32(57 + c[1])) < 0.2, "speed %d shift %d: heard %.2f", c[0], c[1], m)
		testing.expectf(t, abs(p.heard - 0.5 - f64(c[0]) / 100) < 0.06, "speed %d shift %d: at %.2f s", c[0], c[1], p.heard)
	}
}

@(test)
free_singing_becomes_notes :: proc(t: ^testing.T) {
	asked := []Target{{0.1, 0.5, 55}, {0.6, 0.4, 57}, {1.0, 0.6, 59}, {1.8, 0.35, 60}, {2.15, 0.9, 55}}
	x := fake_voice(asked, {}, 44100, 3.3)
	defer delete(x)
	p := pitch_track(x, 44100)
	defer pitch_track_destroy(&p)
	got := notes_in(&p)
	defer delete(got)
	testing.expect_value(t, len(got), len(asked))
	for f, i in got {
		testing.expectf(t, i < len(asked) && abs(f.pitch - f32(asked[i].midi)) < 0.25, "note %d heard as %.2f", i, f.pitch)
	}
}

@(test)
patterns_keep_the_rules_of_their_level :: proc(t: ^testing.T) {
	seen: map[string]bool
	defer delete(seen)
	for st in STEPS {
		for l in st.levels {
			testing.expectf(t, !(l.id in seen), "level id used twice: %s", l.id)
			seen[l.id] = true
			if l.kind == .Tune || l.kind == .Comfort {
				continue
			}
			for _ in 0 ..< 40 {
				n := max(l.longest, 1)
				p := make_pattern(l.tones, n, max(l.leap, 1), l.home, nil, n > 2)
				defer delete(p)
				for x, i in p {
					ok := false
					for tone in l.tones {
						ok ||= tone == x
					}
					testing.expectf(t, ok, "%s: %d is not in the level", l.id, x)
					if i > 0 {
						testing.expectf(t, x != p[i - 1], "%s repeats a note: %v", l.id, p)
						testing.expectf(t, abs(x - p[i - 1]) <= max(l.leap, 5), "%s jumps too far: %v", l.id, p)
					}
				}
			}
		}
	}
}

@(test)
legato_repeats_count_for_both_notes :: proc(t: ^testing.T) {
	asked := []Target{{0.2, 0.5, 60}, {0.7, 0.5, 60}, {1.2, 0.5, 62}, {1.7, 0.6, 60}}
	sung := []Target{{0.2, 1.0, 60}, {1.2, 0.5, 62}, {1.7, 0.6, 60}}
	x := fake_voice(sung, {}, 44100, 2.6)
	defer delete(x)
	p := pitch_track(x, 44100)
	defer pitch_track_destroy(&p)
	g := grade_take(&p, asked)
	defer delete(g.notes)
	testing.expect_value(t, g.in_tune, 4)
}

// Looks for the note first, as beginners do, then lands on it and stays
@(test)
finding_the_note_counts :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, name: string, sung: []Target, cents: []f32, want: Verdict) {
		x := fake_voice(sung, cents, 44100, 3.6)
		defer delete(x)
		p := pitch_track(x, 44100)
		defer pitch_track_destroy(&p)
		g := grade_take(&p, {{0, 2, 48}}, 0.7)
		defer grade_destroy(&g)
		testing.expectf(t, g.notes[0].verdict == want, "%s: %v, %.0f cents", name, g.notes[0].verdict, g.notes[0].cents)
	}
	check(t, "low, then there", {{0.3, 1.5, 45}, {1.8, 1.0, 48}}, {}, .In_Tune)
	check(t, "climbs in steps", {{0.2, 0.5, 44}, {0.7, 0.6, 46}, {1.3, 0.5, 47}, {1.8, 0.9, 48}}, {}, .In_Tune)
	check(t, "there, sags at the end", {{0.2, 2.0, 48}, {2.2, 0.35, 46}}, {}, .In_Tune)
	check(t, "there, then leaves for good", {{0.2, 0.9, 48}, {1.1, 1.6, 50}}, {}, .Other)
	check(t, "steady and wrong", {{0.2, 2.2, 50}}, {}, .Other)
	check(t, "steady and 65 low", {{0.2, 2.2, 48}}, {-65}, .Near)
}
