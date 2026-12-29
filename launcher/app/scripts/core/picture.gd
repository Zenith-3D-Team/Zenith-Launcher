extends RefCounted
## Pictures that somebody else made: their size is read first, so none is opened that is damaged in its head or would take
## gigabytes. On a worker, since a large one takes a while.

const MAX_SIDE := 8192  # pixels
const MAX_BYTES := 256 * 1024 * 1024  # of the file
const HEAD := 65536
const TAIL := 1024


## By what the bytes are, not the file's name: Godot's loaders print an error for a wrong one.
static func from(bytes: PackedByteArray) -> Image:
	if not _sane(size_said(bytes)):
		return null
	var img := Image.new()
	var err := FAILED
	if bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.slice(0, 4).get_string_from_ascii() == "RIFF":
		err = img.load_webp_from_buffer(bytes)
	return img if err == OK and not img.is_empty() else null


static func _sane(size: Vector2i) -> bool:
	return size.x > 0 and size.y > 0 and size.x <= MAX_SIDE and size.y <= MAX_SIDE


## The size a PNG, JPG or WebP says it has, without unpacking it; none when it doesn't.
static func size_said(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 32:
		return Vector2i.ZERO
	if bytes[0] == 0x89:
		return Vector2i((bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19], (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23])
	if bytes[0] == 0xFF:
		var at := 2
		for _part in 4096:
			if at + 9 > bytes.size() or bytes[at] != 0xFF:
				break
			var kind := bytes[at + 1]
			if kind >= 0xC0 and kind <= 0xCF and not kind in [0xC4, 0xC8, 0xCC]:
				return Vector2i((bytes[at + 7] << 8) | bytes[at + 8], (bytes[at + 5] << 8) | bytes[at + 6])
			if kind <= 0x01 or (kind >= 0xD0 and kind <= 0xD9):  # these have no length, and no place before the size
				break
			at += 1 if kind == 0xFF else 2 + ((bytes[at + 2] << 8) | bytes[at + 3])
		return Vector2i.ZERO
	match bytes.slice(12, 16).get_string_from_ascii():
		"VP8 ":
			return Vector2i(bytes.decode_u16(26) & 0x3FFF, bytes.decode_u16(28) & 0x3FFF)
		"VP8L":
			return Vector2i((bytes.decode_u32(21) & 0x3FFF) + 1, ((bytes.decode_u32(21) >> 14) & 0x3FFF) + 1)
		"VP8X":
			return Vector2i((bytes.decode_u32(24) & 0xFFFFFF) + 1, (bytes.decode_u32(27) & 0xFFFFFF) + 1)
	return Vector2i.ZERO


## The size a file's picture says it has; none for one that from() wouldn't open.
static func size_of(path: String) -> Vector2i:
	var f := FileAccess.open(path, FileAccess.READ)
	var head := f.get_buffer(mini(f.get_length(), HEAD)) if f != null else PackedByteArray()
	var size := size_said(head)
	return size if _sane(size) else Vector2i.ZERO


## A PNG or JPG file, not larger than `room`. null for one that can't be shown, or isn't written to its end yet.
static func of_file(path: String, room: Vector2i) -> Image:
	if size_of(path) == Vector2i.ZERO or FileAccess.get_size(path) > MAX_BYTES:
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	return whole(f.get_buffer(f.get_length()), room) if f != null else null


## As of_file(), of a file's bytes.
static func whole(bytes: PackedByteArray, room: Vector2i) -> Image:
	if bytes.size() < 32 or not _has_end(bytes):
		return null
	var img := from(bytes)
	return within(img, room) if img != null else null


## A picture without its end is one that is being written, or was cut off: Godot would print an error for it.
static func _has_end(bytes: PackedByteArray) -> bool:
	var tail := bytes.slice(maxi(0, bytes.size() - TAIL))
	if bytes[0] == 0x89:
		for i in range(tail.size() - 4, -1, -1):
			if tail[i] == 0x49 and tail[i + 1] == 0x45 and tail[i + 2] == 0x4E and tail[i + 3] == 0x44:  # IEND
				return true
		return false
	for i in range(tail.size() - 2, -1, -1):
		if tail[i] == 0xFF and tail[i + 1] == 0xD9:
			return bytes[0] == 0xFF
	return false


## Not larger than `room`, its shape kept. By halves first, which is far quicker for a large one than one good step.
static func within(img: Image, room: Vector2i) -> Image:
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	var k := minf(1.0, minf(float(maxi(room.x, 1)) / img.get_width(), float(maxi(room.y, 1)) / img.get_height()))
	var to := Vector2i(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)))
	while img.get_width() >= to.x * 2 and img.get_height() >= to.y * 2:
		img.shrink_x2()
	if img.get_size() != to:
		img.resize(to.x, to.y, Image.INTERPOLATE_CUBIC)
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	return img
