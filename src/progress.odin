package solfejonator

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"

// ---------------------------------------------------------------------------
// What is remembered between sessions: options and progress, two small JSON files in
// $XDG_CONFIG_HOME/solfejonator. No recordings.
// ---------------------------------------------------------------------------

Show_Names :: enum u8 {
	All,   // every name while singing
	First, // only the first name
	None,  // only how many notes
}

Settings :: struct {
	do_mode:       Do_Mode,
	minor:         Minor_Mode,
	spelling:      Spelling,
	show_names:    Show_Names,
	instrument:    Instrument,
	volume:        f32,
	drone:         bool, // keep home sounding softly under the exercises
	pulse:         bool, // soft ticks while singing
	slower:        f32,  // 1 = as written, 1.5 = half as fast again
	reduce_motion: bool,
	microphone:    string,
	voice_note:    f32, // comfortable note (MIDI), 0 = not found yet
	mic_lag_ms:    f32,
	review_only:   bool, // do not stop for mistakes, show them in the review
	library_dirs:  [dynamic]string,
}

Level_Record :: struct {
	id:    string,
	best:  f32, // share of notes in tune, 0..1
	last:  f32,
	times: int,
	day:   int, // days since 1970 of the last visit
	cleared: bool, // every round was right in the end
}

Tone_Record :: struct {
	tries:   f32, // old results fade, so these are not whole numbers
	in_tune: f32,
	lean:    f32, // cents, running mean of the error
}

Progress :: struct {
	levels: [dynamic]Level_Record,
	tones:  [12]Tone_Record, // by distance above Do
}

PASS :: 0.7 // share of notes in tune that counts as done

settings_defaults :: proc() -> Settings {
	return {volume = 0.8, slower = 1, drone = false, pulse = false}
}

naming :: proc(s: ^Settings) -> Naming {
	return {s.do_mode, s.minor, s.spelling}
}

@(private = "file")
config_file :: proc(name: string) -> string {
	// Tests point this at a scratch folder; other headless runs keep nothing
	base := os.get_env("SOLFEJONATOR_DATA", context.temp_allocator)
	if base != "" {
		return fmt.tprintf("%s/%s", base, name)
	}
	if os.get_env("VUI_HIDDEN", context.temp_allocator) == "1" {
		return ""
	}
	base = os.get_env("XDG_CONFIG_HOME", context.temp_allocator)
	if base == "" {
		base = fmt.tprintf("%s/.config", os.get_env("HOME", context.temp_allocator))
	}
	return fmt.tprintf("%s/solfejonator/%s", base, name)
}

@(private = "file")
load :: proc(name: string, v: ^$T) {
	p := config_file(name)
	if p == "" {
		return
	}
	data, err := os.read_entire_file(p, context.temp_allocator)
	if err != nil {
		return
	}
	_ = json.unmarshal(data, v)
}

@(private = "file")
save :: proc(name: string, v: $T) {
	p := config_file(name)
	if p == "" {
		return
	}
	_ = os.make_directory_all(filepath.dir(p))
	data, err := json.marshal(v, {pretty = true, use_enum_names = true}, context.temp_allocator)
	if err != nil {
		return
	}
	// Written next to the old file first: a crash cannot leave half a file
	tmp := fmt.tprintf("%s.new", p)
	if os.write_entire_file(tmp, data) == nil {
		_ = os.rename(tmp, p)
	}
}

settings_load :: proc() -> Settings {
	s := settings_defaults()
	load("settings.json", &s)
	s.volume = clamp(s.volume, 0, 1)
	s.slower = clamp(s.slower, 0.75, 2)
	if s.voice_note != 0 {
		s.voice_note = clamp(s.voice_note, 38, 76)
	}
	return s
}

settings_save :: proc(s: ^Settings) {
	save("settings.json", s^)
}

progress_load :: proc() -> Progress {
	p: Progress
	load("progress.json", &p)
	return p
}

progress_save :: proc(p: ^Progress) {
	save("progress.json", p^)
}

today :: proc() -> int {
	return int(time.to_unix_seconds(time.now()) / 86400)
}

progress_of :: proc(p: ^Progress, id: string) -> ^Level_Record {
	for &r in p.levels {
		if r.id == id {
			return &r
		}
	}
	return nil
}

progress_done :: proc(p: ^Progress, id: string) -> bool {
	r := progress_of(p, id)
	return r != nil && (r.cleared || r.best >= PASS)
}

progress_note :: proc(p: ^Progress, id: string, share: f32, cleared := false) {
	r := progress_of(p, id)
	if r == nil {
		append(&p.levels, Level_Record{id = strings.clone(id)})
		r = &p.levels[len(p.levels) - 1]
	}
	r.last = share
	r.best = max(r.best, share)
	r.times += 1
	r.cleared ||= cleared
	r.day = today()
}

progress_tone :: proc(p: ^Progress, semis: int, in_tune: bool, cents: f32, heard: bool) {
	t := &p.tones[mod12(semis)]
	t.tries = t.tries * 0.96 + 1
	t.in_tune = t.in_tune * 0.96 + (in_tune ? 1 : 0)
	if heard && abs(cents) <= 100 {
		t.lean += (cents - t.lean) * 0.15
	}
}

// How much more often each note should come up, 0 (solid) .. 2 (shaky)
progress_weights :: proc(p: ^Progress) -> (w: [12]f32) {
	for t, i in p.tones {
		if t.tries >= 3 {
			w[i] = 2 * clamp(1 - t.in_tune / t.tries, 0, 1)
		}
	}
	return
}

// The level to offer: the first one not done yet, in order
progress_next :: proc(p: ^Progress) -> (step, level: int) {
	for st, si in STEPS {
		for l, li in st.levels {
			if !progress_done(p, l.id) {
				return si, li
			}
		}
	}
	return len(STEPS) - 1, len(STEPS[len(STEPS) - 1].levels) - 1
}
