package solfejonator

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

// ---------------------------------------------------------------------------
// Song packs (.solpak): one ZIP with the recording, its stems and the sung melody.
// The format is described in docs/FORMAT.md.
// ---------------------------------------------------------------------------

SOLPAK_FORMAT  :: "solpak"
SOLPAK_VERSION :: 1

Pack_Stem :: struct {
	id:   string,
	file: string,
}

Pack_Manifest :: struct {
	format:   string,
	version:  int,
	title:    string,
	artist:   string,
	album:    string,
	year:     int,
	duration: f64,
	melody:   string,
	cover:    string,
	full:     string,
	stems:    []Pack_Stem,
}

Melody_Key :: struct {
	tonic:      int,
	mode:       string, // "major" or "minor"
	confidence: f32,
}

Melody_Note :: struct {
	t:     f64,
	d:     f64,
	midi:  int,
	lyric: string,
	line:  int,
}

Melody_Line :: struct {
	start: f64,
	end:   f64,
	text:  string,
}

Melody :: struct {
	version:      int,
	key:          Melody_Key,
	tuning_cents: f32, // how far the recording sits from A = 440
	notes:        []Melody_Note,
	lines:        []Melody_Line,
}

Song :: struct {
	path:     string,
	info:     Pack_Manifest,
	melody:   Melody,
	key:      Key,
	stem_ids: []string,
	stems:    [][]u8,
	full:     []u8,
	cover:    []u8,
	arena:    [dynamic][]u8, // owned blocks
}

Song_Entry :: struct {
	path:   string,
	title:  string,
	artist: string,
	length: f64,
}

song_free :: proc(s: ^Song) {
	for b in s.arena {
		delete(b)
	}
	delete(s.arena)
	delete(s.path)
	delete(s.stem_ids)
	delete(s.stems)
	json_free(&s.info)
	json_free(&s.melody)
	s^ = {}
}

@(private = "file")
json_free :: proc {
	manifest_free,
	melody_free,
}

@(private = "file")
manifest_free :: proc(m: ^Pack_Manifest) {
	for x in ([]string{m.format, m.title, m.artist, m.album, m.melody, m.cover, m.full}) {
		delete(x)
	}
	for st in m.stems {
		delete(st.id)
		delete(st.file)
	}
	delete(m.stems)
}

@(private = "file")
melody_free :: proc(m: ^Melody) {
	delete(m.key.mode)
	for n in m.notes {
		delete(n.lyric)
	}
	for l in m.lines {
		delete(l.text)
	}
	delete(m.notes)
	delete(m.lines)
}

song_open :: proc(path: string) -> (s: Song, problem: string) {
	name := filepath.base(path)
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		return {}, fmt.tprintf("Could not read %s", name)
	}
	append(&s.arena, data)
	z, ok := zip_open(data)
	defer zip_close(&z)
	if !ok {
		song_free(&s)
		return {}, fmt.tprintf("%s is not a song pack", name)
	}
	take :: proc(s: ^Song, z: ^Zip_Archive, name: string) -> []u8 {
		b, owned, ok := zip_read_name(z, name)
		if !ok {
			return nil
		}
		if owned {
			append(&s.arena, b)
		}
		return b
	}
	if json.unmarshal(take(&s, &z, "manifest.json"), &s.info) != nil || s.info.format != SOLPAK_FORMAT {
		song_free(&s)
		return {}, fmt.tprintf("%s is not a .solpak song pack", name)
	}
	if s.info.version > SOLPAK_VERSION {
		song_free(&s)
		return {}, fmt.tprintf("%s was made by a newer version of Solfejonator", name)
	}
	if json.unmarshal(take(&s, &z, s.info.melody != "" ? s.info.melody : "melody.json"), &s.melody) != nil {
		song_free(&s)
		return {}, fmt.tprintf("The melody in %s is damaged", name)
	}
	ids, stems := make([dynamic]string), make([dynamic][]u8)
	for st in s.info.stems {
		if b := take(&s, &z, st.file); b != nil {
			append(&ids, st.id)
			append(&stems, b)
		}
	}
	s.stem_ids = ids[:]
	s.stems = stems[:]
	s.full = s.info.full != "" ? take(&s, &z, s.info.full) : nil
	s.cover = s.info.cover != "" ? take(&s, &z, s.info.cover) : nil
	s.key = {mod12(s.melody.key.tonic), s.melody.key.mode == "minor"}
	s.path = strings.clone(path)
	slice.sort_by(s.melody.notes, proc(a, b: Melody_Note) -> bool {return a.t < b.t})
	return s, ""
}

// Writes a corrected key back into the pack
song_save_key :: proc(s: ^Song) -> bool {
	if len(s.arena) == 0 {
		return false
	}
	z, ok := zip_open(s.arena[0])
	defer zip_close(&z)
	if !ok {
		return false
	}
	delete(s.melody.key.mode)
	s.melody.key = {s.key.tonic, strings.clone(s.key.minor ? "minor" : "major"), 1}
	text, err := json.marshal(s.melody, {}, context.temp_allocator)
	if err != nil {
		return false
	}
	w: Zip_Writer
	melody := s.info.melody != "" ? s.info.melody : "melody.json"
	for &e in z.entries {
		if e.name == melody {
			zip_writer_add(&w, e.name, text)
		} else if b, _, bok := zip_read(&z, &e, context.temp_allocator); bok {
			zip_writer_add(&w, e.name, b)
		}
	}
	tmp := fmt.tprintf("%s.new", s.path)
	return zip_writer_finish(&w, tmp) && os.rename(tmp, s.path) == nil
}

songs_folder :: proc() -> string {
	if v := os.get_env("SOLFEJONATOR_SONGS", context.temp_allocator); v != "" {
		return v
	}
	return fmt.tprintf("%s/Music/Solfejonator", os.get_env("HOME", context.temp_allocator))
}

songs_scan :: proc(list: ^[dynamic]Song_Entry, extra: []string) {
	for e in list {
		delete(e.path)
		delete(e.title)
		delete(e.artist)
	}
	clear(list)
	folders := make([dynamic]string, context.temp_allocator)
	append(&folders, songs_folder())
	append(&folders, ..extra)
	for f in folders {
		infos, err := os.read_all_directory_by_path(f, context.temp_allocator)
		if err != nil {
			continue
		}
		for i in infos {
			if !strings.has_suffix(strings.to_lower(i.name, context.temp_allocator), ".solpak") {
				continue
			}
			if m, ok := peek(i.fullpath); ok {
				append(list, Song_Entry{strings.clone(i.fullpath), strings.clone(m.title), strings.clone(m.artist), m.duration})
			}
		}
	}
	slice.sort_by(list[:], proc(a, b: Song_Entry) -> bool {
		return a.artist == b.artist ? a.title < b.title : a.artist < b.artist
	})
}

// The manifest comes first in every pack we write: a few KiB are enough to list it
@(private = "file")
peek :: proc(path: string) -> (m: Pack_Manifest, ok: bool) {
	f, err := os.open(path)
	if err != nil {
		return
	}
	defer os.close(f)
	head: [16384]u8
	n, _ := os.read_at(f, head[:], 0)
	if n > 30 && rd_u32(head[:], 0) == 0x04034b50 && rd_u16(head[:], 8) == 0 {
		size, nl, xl := rd_u32(head[:], 18), rd_u16(head[:], 26), rd_u16(head[:], 28)
		if at := 30 + nl + xl; size > 0 && at + size <= n && string(head[30:30 + nl]) == "manifest.json" {
			if json.unmarshal(head[at:at + size], &m, allocator = context.temp_allocator) == nil && m.format == SOLPAK_FORMAT {
				return m, true
			}
			return
		}
	}
	// Packs made by other tools may order things differently
	data, rerr := os.read_entire_file(path, context.temp_allocator)
	if rerr != nil {
		return
	}
	z, zok := zip_open(data)
	defer zip_close(&z)
	if !zok {
		return
	}
	text, _, tok := zip_read_name(&z, "manifest.json", context.temp_allocator)
	if !tok || json.unmarshal(text, &m, allocator = context.temp_allocator) != nil || m.format != SOLPAK_FORMAT {
		return
	}
	return m, true
}
