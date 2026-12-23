package solfejonator

import "base:runtime"
import "core:c"
import "core:math"
import "core:slice"
import "core:strings"
import "core:sync"
import sdl "vendor:sdl3"

// ---------------------------------------------------------------------------
// The microphone. Open only while a level or a song take needs it. Recordings stay in memory,
// are never written to disk and never leave the computer.
// ---------------------------------------------------------------------------

Mic_State :: enum u8 {
	Closed,
	Open,
	Failed,
}

Mic :: struct {
	state:   Mic_State,
	stream:  ^sdl.AudioStream,
	mutex:   sync.Mutex,
	taking:  bool,
	take:    [dynamic]f32,
	level:   f32,  // loudness just now: only ever shown as "the microphone hears you"
	peak:    f32,  // loudest since it was opened
	fake:    bool, // tests sing through mic_fake
}

mic_open :: proc(m: ^Mic, headless: bool, wanted := "") -> bool {
	if m.state == .Open {
		return true
	}
	m.peak = 0
	if headless {
		m.fake = true
		m.state = .Open
		return true
	}
	id := sdl.AUDIO_DEVICE_DEFAULT_RECORDING
	if wanted != "" {
		n: c.int
		ids := sdl.GetAudioRecordingDevices(&n)
		for i in 0 ..< int(n) {
			if string(sdl.GetAudioDeviceName(ids[i])) == wanted {
				id = ids[i]
			}
		}
		sdl.free(ids)
	}
	spec := sdl.AudioSpec{format = .F32, channels = 1, freq = RATE}
	m.stream = sdl.OpenAudioDeviceStream(id, &spec, mic_callback, m)
	if m.stream == nil {
		m.state = .Failed
		return false
	}
	m.state = .Open
	_ = sdl.ResumeAudioStreamDevice(m.stream)
	return true
}

mic_close :: proc(m: ^Mic) {
	if m.stream != nil {
		sdl.DestroyAudioStream(m.stream)
		m.stream = nil
	}
	m.state = .Closed
	m.taking = false
	m.level = 0
	delete(m.take)
	m.take = nil
}

@(private = "file")
mic_callback :: proc "c" (user: rawptr, stream: ^sdl.AudioStream, more, total: c.int) {
	context = runtime.default_context()
	m := cast(^Mic)user
	buf: [1024]f32
	for {
		got := int(sdl.GetAudioStreamData(stream, &buf[0], size_of(buf))) / size_of(f32)
		if got <= 0 {
			return
		}
		sum: f32
		for v in buf[:got] {
			sum += v * v
		}
		rms := math.sqrt(sum / f32(got))
		sync.lock(&m.mutex)
		m.level = max(rms, m.level * 0.85)
		m.peak = max(m.peak, rms)
		if m.taking {
			append(&m.take, ..buf[:got])
		}
		sync.unlock(&m.mutex)
	}
}

mic_begin :: proc(m: ^Mic) {
	sync.lock(&m.mutex)
	clear(&m.take)
	m.taking = true
	sync.unlock(&m.mutex)
}

// Ends the take and hands it over; the caller deletes it
mic_end :: proc(m: ^Mic) -> []f32 {
	sync.lock(&m.mutex)
	defer sync.unlock(&m.mutex)
	m.taking = false
	return slice.clone(m.take[:])
}

// Tests: the "voice" of a headless run
mic_fake :: proc(m: ^Mic, sound: []f32) {
	sync.lock(&m.mutex)
	clear(&m.take)
	append(&m.take, ..sound)
	m.level = 0.1
	m.peak = 0.1
	sync.unlock(&m.mutex)
}

mic_hears :: proc(m: ^Mic) -> bool {
	sync.lock(&m.mutex)
	defer sync.unlock(&m.mutex)
	return m.level > 0.012
}

mic_names :: proc(allocator := context.temp_allocator) -> []string {
	n: c.int
	ids := sdl.GetAudioRecordingDevices(&n)
	if ids == nil {
		return nil
	}
	defer sdl.free(ids)
	out := make([]string, int(n), allocator)
	for i in 0 ..< int(n) {
		out[i] = strings.clone(string(sdl.GetAudioDeviceName(ids[i])), allocator)
	}
	return out
}
