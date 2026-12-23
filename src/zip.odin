package solfejonator

import "core:compress/deflate"
import "core:hash"
import "core:os"
import "core:strings"

// ---------------------------------------------------------------------------
// Minimal ZIP container support for song packs (.solpak).
// Reader walks the central directory (stored + deflate entries). Writer emits
// stored entries only: song packs are dominated by already-compressed OGG
// stems, so deflate would buy nothing but load time.
// ---------------------------------------------------------------------------

Zip_Entry :: struct {
	name:         string, // slice into the archive bytes
	method:       u16,
	comp_size:    int,
	uncomp_size:  int,
	data_offset:  int,
}

Zip_Archive :: struct {
	data:    []u8,
	entries: [dynamic]Zip_Entry,
}

@(private)
rd_u16 :: proc "contextless" (d: []u8, o: int) -> int {
	return int(d[o]) | int(d[o + 1]) << 8
}

@(private)
rd_u32 :: proc "contextless" (d: []u8, o: int) -> int {
	return int(d[o]) | int(d[o + 1]) << 8 | int(d[o + 2]) << 16 | int(d[o + 3]) << 24
}

zip_open :: proc(data: []u8) -> (z: Zip_Archive, ok: bool) {
	z.data = data
	if len(data) < 22 {
		return z, false
	}
	// End of central directory record: scan back over a possible comment (max 64 KiB)
	eocd := -1
	lo := max(0, len(data) - 22 - 65535)
	for i := len(data) - 22; i >= lo; i -= 1 {
		if data[i] == 0x50 && data[i + 1] == 0x4b && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
			eocd = i
			break
		}
	}
	if eocd < 0 {
		return z, false
	}
	count := rd_u16(data, eocd + 10)
	cd_off := rd_u32(data, eocd + 16)
	z.entries = make([dynamic]Zip_Entry, 0, count)
	pos := cd_off
	for _ in 0 ..< count {
		if pos + 46 > len(data) || rd_u32(data, pos) != 0x02014b50 {
			break
		}
		method := u16(rd_u16(data, pos + 10))
		comp := rd_u32(data, pos + 20)
		uncomp := rd_u32(data, pos + 24)
		name_len := rd_u16(data, pos + 28)
		extra_len := rd_u16(data, pos + 30)
		comment_len := rd_u16(data, pos + 32)
		local := rd_u32(data, pos + 42)
		if pos + 46 + name_len > len(data) || local + 30 > len(data) {
			break
		}
		name := string(data[pos + 46:pos + 46 + name_len])
		l_name := rd_u16(data, local + 26)
		l_extra := rd_u16(data, local + 28)
		start := local + 30 + l_name + l_extra
		if start + comp <= len(data) {
			append(&z.entries, Zip_Entry{name = name, method = method, comp_size = comp, uncomp_size = uncomp, data_offset = start})
		}
		pos += 46 + name_len + extra_len + comment_len
	}
	return z, len(z.entries) > 0
}

zip_close :: proc(z: ^Zip_Archive) {
	delete(z.entries)
	z^ = {}
}

zip_find :: proc(z: ^Zip_Archive, name: string) -> (^Zip_Entry, bool) {
	for &e in z.entries {
		if e.name == name {
			return &e, true
		}
	}
	// Case-insensitive retry (packs authored on case-insensitive filesystems)
	for &e in z.entries {
		if strings.equal_fold(e.name, name) {
			return &e, true
		}
	}
	return nil, false
}

// Returns entry bytes. Stored entries alias the archive (owned = false); deflated entries
// are inflated into `allocator` (owned = true).
zip_read :: proc(z: ^Zip_Archive, e: ^Zip_Entry, allocator := context.allocator) -> (out: []u8, owned: bool, ok: bool) {
	payload := z.data[e.data_offset:e.data_offset + e.comp_size]
	switch e.method {
	case 0:
		return payload, false, true
	case 8:
		buf := make([dynamic]u8, 0, max(e.uncomp_size, 16), allocator)
		if err := deflate.inflate_raw(&buf, payload, e.uncomp_size > 0 ? e.uncomp_size : -1, allocator = allocator); err != nil {
			delete(buf)
			return nil, false, false
		}
		return buf[:], true, true
	}
	return nil, false, false
}

zip_read_name :: proc(z: ^Zip_Archive, name: string, allocator := context.allocator) -> (out: []u8, owned: bool, ok: bool) {
	e, found := zip_find(z, name)
	if !found {
		return nil, false, false
	}
	return zip_read(z, e, allocator)
}

// --- Writer -----------------------------------------------------------------

Zip_Writer :: struct {
	buf:     [dynamic]u8,
	central: [dynamic]u8,
	count:   int,
}

@(private)
wr_u16 :: proc(b: ^[dynamic]u8, v: int) {
	append(b, u8(v), u8(v >> 8))
}

@(private)
wr_u32 :: proc(b: ^[dynamic]u8, v: int) {
	append(b, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))
}

zip_writer_add :: proc(w: ^Zip_Writer, name: string, data: []u8) {
	crc := int(hash.crc32(data))
	off := len(w.buf)
	// Local file header (stored, UTF-8 names)
	wr_u32(&w.buf, 0x04034b50)
	wr_u16(&w.buf, 20)
	wr_u16(&w.buf, 1 << 11)
	wr_u16(&w.buf, 0)
	wr_u16(&w.buf, 0)
	wr_u16(&w.buf, 0x21)
	wr_u32(&w.buf, crc)
	wr_u32(&w.buf, len(data))
	wr_u32(&w.buf, len(data))
	wr_u16(&w.buf, len(name))
	wr_u16(&w.buf, 0)
	append(&w.buf, ..transmute([]u8)name)
	append(&w.buf, ..data)

	c := &w.central
	wr_u32(c, 0x02014b50)
	wr_u16(c, 20)
	wr_u16(c, 20)
	wr_u16(c, 1 << 11)
	wr_u16(c, 0)
	wr_u16(c, 0)
	wr_u16(c, 0x21)
	wr_u32(c, crc)
	wr_u32(c, len(data))
	wr_u32(c, len(data))
	wr_u16(c, len(name))
	wr_u16(c, 0)
	wr_u16(c, 0)
	wr_u16(c, 0)
	wr_u16(c, 0)
	wr_u32(c, 0)
	wr_u32(c, off)
	append(c, ..transmute([]u8)name)
	w.count += 1
}

zip_writer_finish :: proc(w: ^Zip_Writer, path: string) -> bool {
	cd_off := len(w.buf)
	append(&w.buf, ..w.central[:])
	wr_u32(&w.buf, 0x06054b50)
	wr_u16(&w.buf, 0)
	wr_u16(&w.buf, 0)
	wr_u16(&w.buf, w.count)
	wr_u16(&w.buf, w.count)
	wr_u32(&w.buf, len(w.central))
	wr_u32(&w.buf, cd_off)
	wr_u16(&w.buf, 0)
	err := os.write_entire_file(path, w.buf[:])
	delete(w.buf)
	delete(w.central)
	return err == nil
}
