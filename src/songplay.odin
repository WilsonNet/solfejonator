package solfejonator

import "core:c"
import "core:math"
import stbv "vendor:stb/vorbis"

// ---------------------------------------------------------------------------
// Song playback: stems mixed straight from their OGG data. Speed and key change independently.
// A learner needs a slower song at the same pitch, or the same tempo in a key that fits their
// voice, so the mix goes through a time stretch (WSOLA) and a resampler.
// ---------------------------------------------------------------------------

STEM_MAX :: 8

Stem :: struct {
	id:     string,
	vorbis: ^stbv.vorbis,
	gain:   f32, // wanted
	now:    f32, // reached: changes fade
	ended:  bool,
}

@(private = "file")
SEG :: 2048 // frames per overlap-add segment
@(private = "file")
HOP :: SEG / 2
@(private = "file")
SEEK :: 420 // how far a segment may move to line up with the one before
@(private = "file")
BUF :: 16384

Song_Player :: struct {
	stems:    [STEM_MAX]Stem,
	count:    int,
	rate:     int,
	length:   f64, // seconds
	playing:  bool,
	speed:    f64, // 0.5 .. 1.25
	shift:    int, // semitones
	loop_a:   f64,
	loop_b:   f64, // loop when b > a
	// Source frames waiting to be stretched
	src:      [BUF][2]f32,
	src_len:  int,
	src_at:   i64,  // song frame of src[0]
	read:     f64,  // ideal position of the next segment, in frames from src[0]
	// Stretched frames waiting to be resampled
	tail:     [HOP][2]f32, // second half of the last segment
	primed:   bool,
	out:      [HOP * 4][2]f32,
	out_len:  int,
	out_pos:  f64,
	heard:    f64, // song seconds at the end of the last mixed block
	finished: bool,
	fade:     f32, // 0..1 in after a seek, so jumps do not click
	tmp:      [2048]f32,
}

song_player_open :: proc(p: ^Song_Player, ids: []string, files: [][]u8) -> bool {
	song_player_close(p)
	for data, i in files {
		if p.count == STEM_MAX {
			break
		}
		err: stbv.Error
		v := stbv.open_memory(raw_data(data), c.int(len(data)), &err, nil)
		if v == nil {
			continue
		}
		info := stbv.get_info(v)
		if p.rate == 0 {
			p.rate = int(info.sample_rate)
		}
		if int(info.sample_rate) != p.rate {
			stbv.close(v)
			continue
		}
		p.stems[p.count] = Stem{id = ids[i], vorbis = v, gain = 1, now = 1}
		p.count += 1
		p.length = max(p.length, f64(stbv.stream_length_in_samples(v)) / f64(p.rate))
	}
	p.speed = 1
	return p.count > 0
}

song_player_close :: proc(p: ^Song_Player) {
	for &s in p.stems[:p.count] {
		stbv.close(s.vorbis)
	}
	p^ = {}
}

song_player_stem :: proc(p: ^Song_Player, id: string) -> ^Stem {
	for &s in p.stems[:p.count] {
		if s.id == id {
			return &s
		}
	}
	return nil
}

song_player_seek :: proc(p: ^Song_Player, sec: f64) {
	at := i64(clamp(sec, 0, max(p.length - 0.05, 0)) * f64(p.rate))
	for &s in p.stems[:p.count] {
		s.ended = i64(stbv.stream_length_in_samples(s.vorbis)) <= at
		if !s.ended {
			_ = stbv.seek(s.vorbis, c.uint(at))
		}
	}
	p.src_len = 0
	p.src_at = at
	p.read = 0
	p.primed = false
	p.out_len = 0
	p.out_pos = 0
	p.heard = f64(at) / f64(max(p.rate, 1))
	p.finished = false
	p.fade = 0
}

@(private = "file")
fill :: proc(p: ^Song_Player, want: int) {
	want := min(want, BUF)
	for p.src_len < want {
		n := min(BUF - p.src_len, len(p.tmp) / 2)
		block := p.src[p.src_len:][:n]
		for &f in block {
			f = {}
		}
		for &s in p.stems[:p.count] {
			if s.ended {
				continue
			}
			got := 0
			for got < n {
				k := int(stbv.get_samples_float_interleaved(s.vorbis, 2, raw_data(p.tmp[got * 2:]), c.int((n - got) * 2)))
				if k <= 0 {
					s.ended = true
					break
				}
				got += k
			}
			for i in 0 ..< got {
				s.now += clamp(s.gain - s.now, -1.0 / 2000, 1.0 / 2000)
				block[i] += {p.tmp[i * 2], p.tmp[i * 2 + 1]} * s.now
			}
		}
		p.src_len += n
	}
}

@(private = "file")
stretch :: proc(p: ^Song_Player, tempo: f64) {
	fill(p, int(p.read) + SEG + SEEK + 8)
	at := int(p.read)
	if p.primed {
		// Slide the segment to where its start matches the tail best
		best: f32 = -1e18
		pick := at
		for off := -SEEK; off <= SEEK; off += 4 {
			k := at + off
			if k < 0 {
				continue
			}
			dot, en: f32 = 0, 1e-6
			#no_bounds_check for i := 0; i < HOP; i += 8 {
				x := p.src[k + i][0] + p.src[k + i][1]
				dot += x * (p.tail[i][0] + p.tail[i][1])
				en += x * x
			}
			if v := dot / math.sqrt(en); v > best {
				best = v
				pick = k
			}
		}
		at = pick
	}
	for i in 0 ..< HOP {
		w := 0.5 - 0.5 * math.cos(math.PI * f32(i) / HOP)
		p.out[p.out_len + i] = p.primed ? p.tail[i] * (1 - w) + p.src[at + i] * w : p.src[at + i]
		p.tail[i] = p.src[at + HOP + i]
	}
	p.out_len += HOP
	p.primed = true
	p.read += HOP * tempo
	// Keep SEEK frames of history before the read position
	if drop := int(p.read) - SEEK - 8; drop > 0 {
		drop = min(drop, p.src_len)
		copy(p.src[:], p.src[drop:p.src_len])
		p.src_len -= drop
		p.src_at += i64(drop)
		p.read -= f64(drop)
	}
}

// Adds the song to `out` (stereo, RATE)
song_player_mix :: proc(p: ^Song_Player, out: []f32) {
	if p.count == 0 || p.rate == 0 {
		return
	}
	pitch := math.pow(2, f64(p.shift) / 12)
	step := pitch * f64(p.rate) / RATE // frames of stretched sound per output frame
	tempo := clamp(p.speed, 0.4, 1.5) / pitch
	n := len(out) / 2
	for i in 0 ..< n {
		for int(p.out_pos) + 1 >= p.out_len {
			used := min(int(p.out_pos), p.out_len)
			copy(p.out[:], p.out[used:p.out_len])
			p.out_len -= used
			p.out_pos -= f64(used)
			stretch(p, tempo)
		}
		k := int(p.out_pos)
		f := f32(p.out_pos - f64(k))
		v := p.out[k] * (1 - f) + p.out[k + 1] * f
		p.fade = min(p.fade + 1.0 / 900, 1)
		out[i * 2] += v[0] * p.fade * 0.8
		out[i * 2 + 1] += v[1] * p.fade * 0.8
		p.out_pos += step
	}
	// The unread rest of the stretched sound has not been heard yet
	waiting := (f64(p.out_len) - p.out_pos) * tempo
	p.heard = (f64(p.src_at) + p.read - waiting) / f64(p.rate)
	if p.loop_b > p.loop_a + 0.2 && p.heard >= p.loop_b {
		song_player_seek(p, p.loop_a)
	} else if p.heard >= p.length - 0.1 {
		p.playing = false
		p.finished = true
	}
}
