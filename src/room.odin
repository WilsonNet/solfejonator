package solfejonator

import "core:math"
import "core:strings"
import "core:sync"
import "core:thread"

// ---------------------------------------------------------------------------
// The song room: a recording without its singer, its melody in syllables, and takes that are
// reviewed phrase by phrase once the singing is over.
// ---------------------------------------------------------------------------

Phrase :: struct {
	first, last: int, // notes, last included
	start, end:  f64,
	text:        string,
}

Guide :: enum u8 {
	Off,   // only the band
	Quiet, // the singer far away
	Full,
}

Words_View :: enum u8 {
	Names,
	Lyrics,
	Both,
}

Room :: struct {
	open:      bool,
	song:      Song,
	phrases:   [dynamic]Phrase,
	guide:     Guide,
	words:     Words_View,
	loop:      bool, // stay on this phrase
	at:        int,
	taking:    bool,
	take_from: f64, // song second at which the take began
	saved_key: bool,
}

SONG_LEVEL := Level{id = "song", title = "Song", kind = .Tune}

room_open :: proc(s: ^State, path: string) -> bool {
	song, problem := song_open(path)
	if problem != "" {
		say(s, problem)
		return false
	}
	room_close(s)
	r := &s.room
	r.song = song
	r.open = true
	make_phrases(r)
	ids, data := song.stem_ids, song.stems
	if len(data) == 0 && song.full != nil {
		ids, data = {"full"}, {song.full}
	}
	sync.lock(&s.audio.mutex)
	ok := song_player_open(&s.audio.song, ids, data)
	sync.unlock(&s.audio.mutex)
	if !ok {
		say(s, "This pack has no sound in it")
		room_close(s)
		return false
	}
	r.guide = .Quiet
	room_guide(s, r.guide)
	room_go(s, 0)
	return true
}

room_close :: proc(s: ^State) {
	session_close(s)
	sync.lock(&s.audio.mutex)
	song_player_close(&s.audio.song)
	sync.unlock(&s.audio.mutex)
	chart_anim_free(&s.room_birds)
	delete(s.room.phrases)
	song_free(&s.room.song)
	s.room = {}
}

// Lyric lines, cut where they hold more than a page of birds
@(private = "file")
make_phrases :: proc(r: ^Room) {
	PAGE :: 16
	notes := r.song.melody.notes
	i := 0
	for i < len(notes) {
		j := i
		for j + 1 < len(notes) && notes[j + 1].line == notes[i].line {
			j += 1
		}
		line := notes[i].line
		text := line >= 0 && line < len(r.song.melody.lines) ? r.song.melody.lines[line].text : ""
		parts := (j - i) / PAGE + 1
		from := i
		for p in 0 ..< parts {
			to := p == parts - 1 ? j : i + (j - i + 1) * (p + 1) / parts - 1
			if p < parts - 1 {
				// Cut at the longest breath near the middle
				best := to
				for k in max(to - 3, from + 1) ..= min(to + 3, j - 1) {
					if notes[k + 1].t - notes[k].t - notes[k].d > notes[best + 1].t - notes[best].t - notes[best].d {
						best = k
					}
				}
				to = best
			}
			append(&r.phrases, Phrase{from, to, notes[from].t, notes[to].t + notes[to].d, text})
			from = to + 1
		}
		i = j + 1
	}
}

room_now :: proc(s: ^State) -> f64 {
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	return s.audio.song.heard
}

room_playing :: proc(s: ^State) -> bool {
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	return s.audio.song.playing
}

room_seek :: proc(s: ^State, sec: f64) {
	sync.lock(&s.audio.mutex)
	song_player_seek(&s.audio.song, sec)
	sync.unlock(&s.audio.mutex)
}

room_go :: proc(s: ^State, phrase: int) {
	r := &s.room
	if len(r.phrases) == 0 || r.taking {
		return
	}
	r.at = clamp(phrase, 0, len(r.phrases) - 1)
	room_loop(s)
	room_seek(s, r.phrases[r.at].start - 0.8)
}

// Loops the phrase with a breath before and after
room_loop :: proc(s: ^State) {
	r := &s.room
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	p := &s.audio.song
	p.loop_a, p.loop_b = 0, 0
	if r.loop && !r.taking && len(r.phrases) > 0 {
		ph := r.phrases[r.at]
		p.loop_a = max(ph.start - 0.8, 0)
		p.loop_b = ph.end + 0.5
	}
}

room_play :: proc(s: ^State, on: bool) {
	audio_hush(&s.audio)
	sync.lock(&s.audio.mutex)
	p := &s.audio.song
	if on && p.finished {
		song_player_seek(p, 0)
	}
	p.playing = on
	sync.unlock(&s.audio.mutex)
}

room_guide :: proc(s: ^State, g: Guide) {
	s.room.guide = g
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	if v := song_player_stem(&s.audio.song, "vocals"); v != nil {
		v.gain = g == .Off ? 0 : g == .Quiet ? 0.3 : 1
	}
}

room_speed :: proc(s: ^State, by: f64) {
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	s.audio.song.speed = clamp(math.round((s.audio.song.speed + by) * 20) / 20, 0.5, 1.25)
}

room_shift :: proc(s: ^State, by: int) {
	sync.lock(&s.audio.mutex)
	defer sync.unlock(&s.audio.mutex)
	s.audio.song.shift = clamp(s.audio.song.shift + by, -7, 7)
}

room_take :: proc(s: ^State) {
	r := &s.room
	if r.taking {
		room_take_done(s)
		return
	}
	session_close(s)
	if !mic_open(&s.audio.mic, !s.audio.device, s.settings.microphone) {
		s.run.mic_error = true
		say(s, "The microphone could not be opened. Choose another one in Options")
		return
	}
	r.taking = true
	room_loop(s)
	r.take_from = room_now(s)
	room_play(s, true)
	mic_begin(&s.audio.mic)
}

room_take_drop :: proc(s: ^State) {
	if s.room.taking {
		s.room.taking = false
		room_play(s, false)
		mic_close(&s.audio.mic)
	}
}

// Turns the take into rounds, one per phrase, and lets the review do its work
room_take_done :: proc(s: ^State) {
	r := &s.room
	if !r.taking {
		return
	}
	r.taking = false
	to := room_now(s)
	room_play(s, false)
	take := mic_end(&s.audio.mic)
	defer delete(take)
	mic_close(&s.audio.mic)
	sync.lock(&s.audio.mutex)
	speed, shift := s.audio.song.speed, s.audio.song.shift
	sync.unlock(&s.audio.mutex)
	do_midi := 60 + do_pitch_class(r.song.key, {minor = .La_Based})
	rounds := make([dynamic]Round)
	for ph in r.phrases {
		if ph.start < r.take_from - 0.3 || ph.end > to + 0.5 {
			continue
		}
		q: Round
		q.kind = .Tune
		q.beat = 0 // timed by its targets
		q.do_midi = do_midi + shift
		q.home = r.song.key.minor ? -3 : 0
		n := ph.last - ph.first + 1
		q.semis = make([]int, n)
		q.want = make([]int, n)
		q.beats = make([]f32, n)
		q.targets = make([]Target, n)
		LEAD :: 0.4
		for note, i in r.song.melody.notes[ph.first:ph.last + 1] {
			q.semis[i] = note.midi - do_midi
			q.want[i] = q.semis[i]
			q.beats[i] = f32(clamp(note.d * 2.5, 0.7, 2))
			q.targets[i] = {f32((note.t - ph.start) / speed) + LEAD, f32(note.d / speed), note.midi + shift}
		}
		a := int(((ph.start - r.take_from) / speed - LEAD + f64(s.settings.mic_lag_ms) / 1000) * RATE)
		b := int(((ph.end - r.take_from) / speed + 0.5) * RATE)
		q.take = make([]f32, max(b - a, 1))
		for &v, i in q.take {
			if k := a + i; k >= 0 && k < len(take) {
				v = take[k]
			}
		}
		append(&rounds, q)
	}
	if len(rounds) == 0 {
		delete(rounds)
		say(s, "Sing at least one whole phrase, then press Stop")
		return
	}
	s.run.level = &SONG_LEVEL
	s.run.rounds = rounds[:]
	s.run.at = len(rounds) - 1
	session_finish(s)
}

room_update :: proc(s: ^State) -> bool {
	r := &s.room
	if !r.open {
		return false
	}
	now := room_now(s)
	if r.taking {
		sync.lock(&s.audio.mutex)
		over := s.audio.song.finished
		sync.unlock(&s.audio.mutex)
		if over {
			room_take_done(s)
			return true
		}
	}
	if !r.loop || r.taking {
		for p, i in r.phrases {
			if now >= p.start - 0.9 {
				r.at = i
			}
		}
	}
	return room_playing(s)
}

room_set_key :: proc(s: ^State, tonic: int, minor: bool) {
	r := &s.room
	r.song.key = {mod12(tonic), minor}
	if !song_save_key(&r.song) {
		say(s, "The new home could not be saved in the pack")
	}
}

// Names of a phrase, chromatic notes named by where they go
room_name :: proc(s: ^State, i: int) -> string {
	notes := s.room.song.melody.notes
	return note_name(notes[i].midi, s.room.song.key, naming(&s.settings), room_going(s, i))
}

// Where the melody goes after note i: 1 up, -1 down
room_going :: proc(s: ^State, i: int) -> int {
	notes := s.room.song.melody.notes
	return i + 1 < len(notes) ? math.sign(notes[i + 1].midi - notes[i].midi) : 0
}

// ---------------------------------------------------------------------------
// Singing freely: record, then read back what was sung
// ---------------------------------------------------------------------------

Free :: struct {
	taking:  bool,
	working: bool,
	worked:  bool,
	do_midi: int,
	take:    []f32,
	track:   Pitch_Track,
	found:   [dynamic]Found,
	worker:  ^thread.Thread,
	page:    int,
	since:   f64,
	tried:   bool,
}

free_clear :: proc(s: ^State) {
	f := &s.free
	if f.worker != nil {
		thread.join(f.worker)
		thread.destroy(f.worker)
	}
	audio_drop_takes(&s.audio)
	delete(f.take)
	delete(f.found)
	pitch_track_destroy(&f.track)
	f^ = {do_midi = f.do_midi}
}

free_take :: proc(s: ^State) {
	f := &s.free
	if f.taking {
		f.taking = false
		f.take = mic_end(&s.audio.mic)
		mic_close(&s.audio.mic)
		f.working = true
		f.tried = true
		f.worker = thread.create_and_start_with_poly_data(f, proc(f: ^Free) {
			f.track = pitch_track(f.take, RATE)
			f.found = notes_in(&f.track)
			free_all(context.temp_allocator)
			sync.atomic_store(&f.worked, true)
		})
		return
	}
	audio_hush(&s.audio)
	free_clear(s)
	if !mic_open(&s.audio.mic, !s.audio.device, s.settings.microphone) {
		say(s, "The microphone could not be opened. Choose another one in Options")
		return
	}
	f.taking = true
	f.since = audio_now(&s.audio)
	mic_begin(&s.audio.mic)
}

free_update :: proc(s: ^State) -> bool {
	f := &s.free
	if f.working && sync.atomic_load(&f.worked) {
		thread.join(f.worker)
		thread.destroy(f.worker)
		f.worker = nil
		f.working = false
	}
	return f.taking || f.working || audio_busy(&s.audio)
}

say :: proc(s: ^State, text: string) {
	delete(s.notice)
	s.notice = strings.clone(text)
	s.notice_at = 0
}
