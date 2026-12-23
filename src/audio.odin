package solfejonator

import "base:runtime"
import "core:c"
import "core:math"
import "core:os"
import "core:strings"
import "core:sync"
import sdl "vendor:sdl3"
import stbv "vendor:stb/vorbis"

// ---------------------------------------------------------------------------
// Everything the learner hears. Notes are put on a sample clock ahead of time and mixed in the
// audio thread, so an exercise keeps its rhythm whatever the screen is doing.
// ---------------------------------------------------------------------------

RATE :: 44100

Instrument :: enum u8 {
	Piano,
	Electric,
	Vibraphone,
	Organ,
	Voice, // synthesized "ah": people match a voice-like sound more easily than a pure tone
}

INSTRUMENT_NAMES := [Instrument]string {
	.Piano      = "Grand piano",
	.Electric   = "Electric piano",
	.Vibraphone = "Vibraphone",
	.Organ      = "Organ",
	.Voice      = "Soft voice",
}

@(private = "file")
PIANO_FILES := #load_directory("../assets/sounds/piano")
@(private = "file")
ELECTRIC_FILES := #load_directory("../assets/sounds/electric")
@(private = "file")
VIBRAPHONE_FILES := #load_directory("../assets/sounds/vibraphone")
@(private = "file")
ORGAN_FILES := #load_directory("../assets/sounds/organ")

Sound_Sample :: struct {
	midi: int,
	data: []f32,
}

Sound_Kind :: enum u8 {
	Off,
	Sample,
	Sung,  // the synthesized voice
	Pad,   // the home drone
	Click,
	Take,  // the learner's own recording
}

Sounding :: struct {
	kind:    Sound_Kind,
	start:   i64, // sample clock
	stop:    i64, // release begins
	release: f32, // seconds
	gain:    f32,
	freq:    f32,
	data:    []f32,
	pos:     f64,
	step:    f64,
	phase:   [3]f32,
	tag:     u32,
}

Audio :: struct {
	device:   bool, // false: no sound card (tests), the clock runs on its own
	stream:   ^sdl.AudioStream,
	mutex:    sync.Mutex,
	pos:      i64, // next sample to be mixed
	idle:     f64, // fraction of a sample, for the clock without a device
	sounds:   [160]Sounding,
	bank:     [Instrument][]Sound_Sample,
	loaded:   [Instrument]bool,
	volume:   f32,
	song:     Song_Player,
	mix:      [2048]f32, // stereo
	mic:      Mic,
}

audio_init :: proc(a: ^Audio) {
	a.volume = 0.8
	// Hidden runs are silent, unless a test asks for SDL's file-backed devices
	files := os.get_env("SDL_AUDIO_DRIVER", context.temp_allocator) == "disk"
	if !files && os.get_env("VUI_HIDDEN", context.temp_allocator) == "1" || !files && os.get_env("SDL_VIDEO_DRIVER", context.temp_allocator) == "offscreen" {
		return
	}
	if !sdl.InitSubSystem({.AUDIO}) {
		return
	}
	spec := sdl.AudioSpec{format = .F32, channels = 2, freq = RATE}
	a.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, audio_callback, a)
	if a.stream != nil {
		a.device = true
		_ = sdl.ResumeAudioStreamDevice(a.stream)
	}
}

audio_shutdown :: proc(a: ^Audio) {
	mic_close(&a.mic)
	if a.stream != nil {
		sdl.DestroyAudioStream(a.stream)
		a.stream = nil
	}
	a.device = false
	song_player_close(&a.song)
	for list in a.bank {
		for s in list {
			delete(s.data)
		}
		delete(list)
	}
}

@(private = "file")
audio_callback :: proc "c" (user: rawptr, stream: ^sdl.AudioStream, more, total: c.int) {
	context = runtime.default_context()
	a := cast(^Audio)user
	left := int(more) / (2 * size_of(f32))
	for left > 0 {
		n := min(left, len(a.mix) / 2)
		sync.lock(&a.mutex)
		audio_mix(a, a.mix[:n * 2])
		sync.unlock(&a.mutex)
		_ = sdl.PutAudioStreamData(stream, &a.mix[0], c.int(n * 2 * size_of(f32)))
		left -= n
	}
	free_all(context.temp_allocator)
}

// Without a sound card the clock follows the frames instead
audio_tick :: proc(a: ^Audio, dt: f64) {
	if a.device {
		return
	}
	a.idle += dt * RATE
	for a.idle >= 1 {
		n := min(int(a.idle), len(a.mix) / 2)
		sync.lock(&a.mutex)
		audio_mix(a, a.mix[:n * 2])
		sync.unlock(&a.mutex)
		a.idle -= f64(n)
	}
}

// Seconds on the clock of what comes out of the speakers right now
audio_now :: proc(a: ^Audio) -> f64 {
	sync.lock(&a.mutex)
	pos := a.pos
	sync.unlock(&a.mutex)
	queued := 0
	if a.stream != nil {
		queued = int(sdl.GetAudioStreamQueued(a.stream)) / (2 * size_of(f32))
	}
	return f64(pos - i64(queued)) / RATE
}

@(private = "file")
load_bank :: proc(a: ^Audio, inst: Instrument) {
	if a.loaded[inst] {
		return
	}
	a.loaded[inst] = true
	files: []runtime.Load_Directory_File
	switch inst {
	case .Piano:      files = PIANO_FILES
	case .Electric:   files = ELECTRIC_FILES
	case .Vibraphone: files = VIBRAPHONE_FILES
	case .Organ:      files = ORGAN_FILES
	case .Voice:      return
	}
	list := make([dynamic]Sound_Sample)
	for f in files {
		if !strings.has_suffix(f.name, ".ogg") {
			continue
		}
		midi := 0
		for ch in f.name {
			if ch < '0' || ch > '9' {
				break
			}
			midi = midi * 10 + int(ch - '0')
		}
		channels, rate: c.int
		pcm: [^]c.short
		n := stbv.decode_memory(raw_data(f.data), c.int(len(f.data)), &channels, &rate, &pcm)
		if n <= 0 || channels != 1 || rate != RATE {
			continue
		}
		data := make([]f32, n)
		for i in 0 ..< int(n) {
			data[i] = f32(pcm[i]) / 32768
		}
		c_free(pcm)
		append(&list, Sound_Sample{midi, data})
	}
	sync.lock(&a.mutex)
	a.bank[inst] = list[:]
	sync.unlock(&a.mutex)
}

foreign import libc "system:c"
foreign libc {
	@(link_name = "free")
	c_free :: proc(p: rawptr) ---
}

@(private = "file")
put :: proc(a: ^Audio, s: Sounding) {
	sync.lock(&a.mutex)
	defer sync.unlock(&a.mutex)
	slot := 0
	for v, i in a.sounds {
		if v.kind == .Off {
			slot = i
			break
		}
		if v.stop < a.sounds[slot].stop {
			slot = i
		}
	}
	a.sounds[slot] = s
}

// One note at clock second `at`, held for `dur`
audio_note :: proc(a: ^Audio, inst: Instrument, midi: int, at, dur: f64, gain: f32 = 1, tag: u32 = 0) {
	load_bank(a, inst)
	s := Sounding {
		start   = i64(at * RATE),
		stop    = i64((at + dur) * RATE),
		release = inst == .Organ ? 0.12 : 0.28,
		gain    = gain,
		freq    = midi_to_hz(f32(midi)),
		tag     = tag,
	}
	if inst == .Voice {
		s.kind = .Sung
		s.gain *= 0.5
		s.release = 0.14
		put(a, s)
		return
	}
	best: ^Sound_Sample
	for &smp in a.bank[inst] {
		if best == nil || abs(smp.midi - midi) < abs(best.midi - midi) {
			best = &smp
		}
	}
	if best == nil {
		return
	}
	s.kind = .Sample
	s.data = best.data
	s.step = math.pow(2, f64(midi - best.midi) / 12)
	put(a, s)
}

// A soft bed under an exercise that keeps home in the ear
audio_drone :: proc(a: ^Audio, midi: int, at, dur: f64, gain: f32 = 1, tag: u32 = 0) {
	put(a, Sounding{kind = .Pad, start = i64(at * RATE), stop = i64((at + dur) * RATE), release = 0.8, gain = gain, freq = midi_to_hz(f32(midi)), tag = tag})
}

audio_click :: proc(a: ^Audio, at: f64, gain: f32 = 1, tag: u32 = 0) {
	put(a, Sounding{kind = .Click, start = i64(at * RATE), stop = i64((at + 0.06) * RATE), release = 0.02, gain = gain, freq = 1250, tag = tag})
}

// Plays a stretch of the learner's recording. `take` must stay alive until it ends or is stopped.
audio_take :: proc(a: ^Audio, take: []f32, at: f64, gain: f32 = 1) {
	put(a, Sounding{kind = .Take, start = i64(at * RATE), stop = i64(at * RATE) + i64(len(take)), release = 0.03, gain = gain, data = take, step = 1})
}

// Fades out everything that sounds and forgets what was planned
audio_hush :: proc(a: ^Audio, fade: f32 = 0.08) {
	sync.lock(&a.mutex)
	defer sync.unlock(&a.mutex)
	for &s in a.sounds {
		if s.kind == .Off {
			continue
		}
		if s.start > a.pos {
			s.kind = .Off
		} else if s.stop > a.pos || s.release > fade {
			s.stop = min(s.stop, a.pos)
			s.release = fade
		}
	}
}

// Cuts recordings at once: called before their memory goes away
audio_drop_takes :: proc(a: ^Audio) {
	sync.lock(&a.mutex)
	defer sync.unlock(&a.mutex)
	for &s in a.sounds {
		if s.kind == .Take {
			s.kind = .Off
		}
	}
}

audio_busy :: proc(a: ^Audio) -> bool {
	sync.lock(&a.mutex)
	defer sync.unlock(&a.mutex)
	for s in a.sounds {
		if s.kind != .Off {
			return true
		}
	}
	return false
}

// Fills `out` (stereo). Runs with the mutex held.
audio_mix :: proc(a: ^Audio, out: []f32) {
	n := len(out) / 2
	for &v in out {
		v = 0
	}
	if a.song.playing {
		song_player_mix(&a.song, out)
	}
	for &s in a.sounds {
		if s.kind == .Off || s.start >= a.pos + i64(n) {
			continue
		}
		rel := max(i64(s.release * RATE), 1)
		for i in 0 ..< n {
			now := a.pos + i64(i)
			if now < s.start {
				continue
			}
			env: f32 = 1
			if now >= s.stop {
				left := 1 - f32(now - s.stop) / f32(rel)
				if left <= 0 {
					s.kind = .Off
					break
				}
				env = left * left
			}
			age := f32(now - s.start) / RATE
			v: f32
			switch s.kind {
			case .Off:
			case .Sample, .Take:
				k := int(s.pos)
				if k + 1 >= len(s.data) {
					s.kind = .Off
					break
				}
				f := f32(s.pos - f64(k))
				v = s.data[k] * (1 - f) + s.data[k + 1] * f
				s.pos += s.step
			case .Sung:
				// Ten partials through the formants of an open "ah"
				vib := age > 0.35 ? 0.0035 * min((age - 0.35) * 3, 1) * math.sin(math.TAU * 5.2 * age) : 0
				s.phase[0] += s.freq * (1 + vib) / RATE
				s.phase[0] -= math.floor(s.phase[0])
				for h in 1 ..= 10 {
					fh := s.freq * f32(h)
					if fh > 6000 {
						break
					}
					x1, x2, x3 := (fh - 720) / 300, (fh - 1150) / 320, (fh - 2700) / 500
					amp := 1 / (1 + x1 * x1) + 0.6 / (1 + x2 * x2) + 0.18 / (1 + x3 * x3) + 0.25 / f32(h * h)
					v += amp * math.sin(math.TAU * s.phase[0] * f32(h))
				}
				v *= 0.17 * min(age / 0.05, 1)
			case .Pad:
				// Home, its fifth and its octave, each slightly out of step so the bed breathes
				RATIOS := [3]f32{1, 1.5, 2}
				GAINS := [3]f32{0.10, 0.035, 0.04}
				for r, k in RATIOS {
					s.phase[k] += s.freq * r / RATE
					s.phase[k] -= math.floor(s.phase[k])
					p := s.phase[k] * math.TAU
					swell := 0.8 + 0.2 * math.sin(age * (0.7 + 0.31 * f32(k)))
					v += GAINS[k] * swell * (math.sin(p) + 0.35 * math.sin(2 * p) + 0.12 * math.sin(3 * p))
				}
				v *= min(age / 0.6, 1)
			case .Click:
				v = 0.22 * math.sin(math.TAU * s.freq * age) * math.exp(-age * 90)
			}
			v *= env * s.gain
			out[i * 2] += v
			out[i * 2 + 1] += v
		}
	}
	for &v in out {
		x := v * a.volume * 1.5
		v = x / math.sqrt(1 + 0.35 * x * x) // keeps chords from clipping
	}
	a.pos += i64(n)
}
