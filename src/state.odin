package solfejonator

import "vinland:vui/app"

Screen :: enum u8 {
	Levels,
	Songs,
	Free,
	Options,
}

State :: struct {
	settings:  Settings,
	progress:  Progress,
	audio:     Audio,
	run:       Session, // a level, or the review of a song take
	room:      Room,
	free:      Free,
	screen:    Screen,
	step:      int, // shown on the levels screen
	pick:      int, // level chosen there
	songs:     [dynamic]Song_Entry,
	song_pick: int,
	adding:    bool,
	build:     Build_Job,
	in_source, in_title, in_artist, in_lyrics: [dynamic]u8,
	in_fast:   bool,
	typing:    bool, // a text field has the keyboard
	notice:    string,
	notice_at: f64,
	keys_open: bool,
	last_time: f64,
}

s:   ^State
APP: ^app.App

wake_app :: proc() {
	app.wake(APP)
}
