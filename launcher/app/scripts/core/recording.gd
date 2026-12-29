extends RefCounted
## One recording of the Cinematic camera add-on, read frame by frame on a worker. It is a folder with recording.avi (and
## recording_2.avi... past 1 GB each) or with numbered pictures. The add-on's avi_writer.gd says how an .avi is laid out:
## a head of 224 bytes, then every frame as a JPEG in a "00dc" piece, then an index. One that was cut off has no index and
## is gone through piece by piece. No number in a file is believed before the file is long enough for it.

const Picture := preload("res://scripts/core/picture.gd")

const PART := "(?i)^recording(?:_(\\d{1,4}))?\\.avi$"
const FRAME := "(?i)^frame_(\\d{1,9})\\.(?:png|jpg)$"
const MAX_FRAMES := 1 << 20  # five hours at 60 a second
const MAX_FRAME := 64 * 1024 * 1024  # bytes
const HEAD := 224
const MOVI := 220  # the index counts from here
const RATES := [10.0, 15.0, 24.0, 30.0, 60.0]  # the add-on's

var count := 0
var fps := 30.0
var files := PackedStringArray()  # the parts of the video, or the pictures, in order
var pixels := Vector2i.ZERO
var bytes := 0  # on the disk
var _at := PackedInt64Array()  # where each frame of a video begins in its part
var _first := PackedInt32Array()  # each part's first frame


## The recording's files in a folder, in order; those of a video when there are both. `names`: all that is in it.
static func files_of(names: PackedStringArray) -> PackedStringArray:
	for kind: String in [PART, FRAME]:
		var rule := RegEx.create_from_string(kind)
		var found: Array = []
		for n in names:
			var m := rule.search(n)
			if m != null:
				found.append([int(m.get_string(1)), n])
		if not found.is_empty():
			found.sort()
			return PackedStringArray(found.map(func(f: Array) -> String: return f[1]))
	return PackedStringArray()


static func is_video(names: PackedStringArray) -> bool:
	return not names.is_empty() and names[0].to_lower().ends_with(".avi")


## `names`: files_of() the folder. `count` is 0 when nothing in them can be shown.
static func open(dir: String, names: PackedStringArray) -> RefCounted:
	var r := new()
	for n in names:
		r.bytes += maxi(0, FileAccess.get_size(dir.path_join(n)))
	if is_video(names):
		for n in names:
			r._add_part(dir.path_join(n))
	else:
		for n in names.slice(0, MAX_FRAMES):
			r.files.append(dir.path_join(n))
		r.count = r.files.size()
		r.fps = r._rate()
	if r.count > 0:
		r.pixels = Picture.size_of(r.files[0]) if r._at.is_empty() else Picture.size_said(r._bytes(0))
	return r


func seconds() -> float:
	return count / fps


## Frame `n`, not larger than `room`; null for one that is damaged.
func frame(n: int, room: Vector2i) -> Image:
	if n < 0 or n >= count:
		return null
	return Picture.of_file(files[n], room) if _at.is_empty() else Picture.whole(_bytes(n), room)


## The file frame `n` is in.
func file_of(n: int) -> String:
	if count == 0:
		return ""
	return files[clampi(n, 0, count - 1)] if _at.is_empty() else files[_part(n)]


func _part(n: int) -> int:
	return maxi(0, _first.bsearch(n, false) - 1)


## Pictures don't say how fast they were taken, but the time between the first and the last does: about, as that is in
## whole seconds. Taken slowly, for a timelapse, they play at 30 a second.
func _rate() -> float:
	var took := FileAccess.get_modified_time(files[-1]) - FileAccess.get_modified_time(files[0])
	var rate := (count - 1) / float(took) if took > 0 else 30.0
	if rate < 8.0 or rate > 90.0:
		return 30.0
	var best: float = RATES[0]
	for r: float in RATES:
		if absf(r - rate) < absf(best - rate):
			best = r
	return best


# --- the video -----------------------------------------------------------------------------------------------------

static func _word(b: PackedByteArray, at: int) -> String:
	return b.slice(at, at + 4).get_string_from_ascii()


func _add_part(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < HEAD + 8 or count >= MAX_FRAMES:
		return
	var head := f.get_buffer(HEAD)
	if _word(head, 0) != "RIFF" or _word(head, 8) != "AVI " or _word(head, 100) != "strh" or _word(head, MOVI) != "movi":
		return
	var found := _indexed(f, head.decode_u32(MOVI - 4))
	if found.is_empty():
		found = _walked(f)
	if found.is_empty():
		return
	if files.is_empty():
		var rate := float(head.decode_u32(132)) / maxi(1, head.decode_u32(128))
		fps = rate if rate >= 1.0 and rate <= 240.0 else 30.0
	files.append(path)
	_first.append(count)
	_at.append_array(found.slice(0, MAX_FRAMES - count))
	count = _at.size()


## By the index behind the frames; none when it isn't there or doesn't lead to them.
func _indexed(f: FileAccess, movi_size: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var end := MOVI + movi_size
	if movi_size <= 4 or end + 8 > f.get_length():
		return out
	f.seek(end)
	var head := f.get_buffer(8)
	if _word(head, 0) != "idx1":
		return out
	var entries := mini(mini(head.decode_u32(4), f.get_length() - end - 8) / 16, MAX_FRAMES)
	var list := f.get_buffer(entries * 16)
	for i in list.size() / 16:
		var at := MOVI + list.decode_u32(i * 16 + 8)
		if at >= HEAD and at + 8 + list.decode_u32(i * 16 + 12) <= end:
			out.append(at)
	for i: int in [0, out.size() - 1]:
		if not out.is_empty() and _size_at(f, out[i]) == 0:
			return PackedInt64Array()
	return out


## From frame to frame, to where the file ends or something else begins.
func _walked(f: FileAccess) -> PackedInt64Array:
	var out := PackedInt64Array()
	var at := HEAD
	for _step in MAX_FRAMES:
		var size := _size_at(f, at)
		if size == 0:
			break
		out.append(at)
		at += 8 + size + (size & 1)
	return out


## How long the frame that begins at `at` is; 0 when there is none, or not all of it.
static func _size_at(f: FileAccess, at: int) -> int:
	if at + 8 > f.get_length():
		return 0
	f.seek(at)
	var head := f.get_buffer(8)
	if head.size() < 8 or _word(head, 0) != "00dc":
		return 0
	var size := head.decode_u32(4)
	return size if size <= MAX_FRAME and at + 8 + size <= f.get_length() else 0


func _bytes(n: int) -> PackedByteArray:
	var f := FileAccess.open(files[_part(n)], FileAccess.READ)
	var size := _size_at(f, _at[n]) if f != null else 0
	return f.get_buffer(size) if size >= 32 else PackedByteArray()
