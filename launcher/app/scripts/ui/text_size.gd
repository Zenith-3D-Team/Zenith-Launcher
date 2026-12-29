extends RefCounted
## How large the launcher's text is, and everything with it: a percentage of what fits the screen (main.gd scale_for()).
## Plus and minus change it on every page, and so does Settings.

const STEPS: Array[int] = [80, 90, 100, 110, 120, 130, 140, 150]
const NORMAL := 100

enum { NOTHING, SMALLER, BIGGER, RESET }


## What a key asks for. What it types counts first, so "+" is plus wherever a keyboard has it; "=" too, as plus needs Shift
## on many. With Ctrl a key types nothing: then what is printed on it counts. Alt Gr is Ctrl and Alt, and types other signs.
static func asked(e: InputEventKey) -> int:
	var ctrl := e.is_command_or_control_pressed()
	if e.alt_pressed or e.meta_pressed and not ctrl:
		return NOTHING
	if e.unicode > 32:
		var sign := char(e.unicode)
		if sign in ["+", "="]:
			return BIGGER
		if sign in ["-", "−"]:
			return SMALLER
		if not ctrl:
			return NOTHING
	for key: Key in [e.key_label, e.keycode]:
		if key in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD]:
			return BIGGER
		if key in [KEY_MINUS, KEY_KP_SUBTRACT]:
			return SMALLER
		if ctrl and key in [KEY_0, KEY_KP_0]:
			return RESET
	return NOTHING


## Whether a field takes what is typed: plain plus and minus are its own then.
static func is_typing(focus: Control) -> bool:
	return focus is LineEdit and (focus as LineEdit).editable or focus is TextEdit and (focus as TextEdit).editable


## The step after `now` in the direction asked for, or `now` where there is none.
static func next(now: int, asked_for: int, all: Array[int]) -> int:
	if asked_for == RESET:
		return NORMAL
	return all[clampi(all.find(now) + (1 if asked_for == BIGGER else -1), 0, all.size() - 1)]


## A saved size as one of `all`: the next smaller one when it isn't there.
static func nearest(saved: int, all: Array[int]) -> int:
	var out := all[0]
	for p in all:
		if p <= saved:
			out = p
	return out
