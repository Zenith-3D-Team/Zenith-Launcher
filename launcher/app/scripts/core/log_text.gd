extends RefCounted
## A log to look through: its lines, which of them are errors and warnings, and which only repeat what was
## there before: a line, a block of lines, or a few of them that take turns.
## Reading, rows() and find() are for another thread: a log can have a hundred thousand lines.

enum { PLAIN, WARNING, ERROR }

const MANY := 3  # so many alike are shown as one
const BLOCK := 32  # lines: a longer one that repeats isn't looked for
const FEW := 8  # entries: so many may take turns, in any order; two or three blocks of lines
const REACH := 2000  # entries: who takes turns is there three times within so many
const WORK := 16  # steps per entry at most in looking for repeats; a log made to need more stays longer
const SPREAD := 12  # an error's own text can go over several lines before Godot's "   at: ..."
const LONGEST_CRASH := 200
## Godot's own (Zenith and this launcher), and Factorio's after the seconds.
const HEAD := "^(?:(?:USER )?(?:(?:SCRIPT |SHADER )?(ERROR)|(WARNING)):|\\s*\\d+\\.\\d{3} (?:(Error)|(Warning)) |(CrashHandlerException|handle_crash|Factorio crashed))"
const TIMED := "^\\s*\\d+\\.\\d{3} "  # every line of Factorio's; one without it goes on with the line before
## What may differ in two that are the same: numbers (and the spaces that line them up), times, addresses. Not the line of a program's file: another is another error.
## It begins with what any of them can begin with, or it takes ten times as long.
const NUMBERS := "(?=[-. 0-9])(?:\\.(?:gd|gdshader|cpp|cc|c|hpp|h|inc|mm|lua):[0-9]+(*SKIP)(*FAIL)|0x[0-9a-fA-F]+|(?:(?m:^)|(?<= )) *-?[0-9][0-9.]*(?:e[-+]?[0-9]+)?|-?[0-9][0-9.]*(?:e[-+]?[0-9]+)?)"
const CLOCK := "^\\s*(\\d+\\.\\d{3}) |^\\W{0,2}(?:\\d{4}-\\d\\d-\\d\\d[ T])?(\\d\\d:\\d\\d:\\d\\d)"

var text := ""
var lines: PackedStringArray = []
var level: PackedByteArray = []  # of every line; where an error was, and its stack, have its level too
var heads: PackedInt32Array = []  # the first line of every entry, and one past the last line
var errors: PackedInt32Array = []  # the first line of each
var warnings: PackedInt32Array = []
var widest := 0  # characters
var _whole := 0  # lines; a last one without its end is still being written
var _shapes: PackedInt32Array = []  # of every entry: the same for two that differ in NUMBERS only
var _repeats := {}  # problems -> what _look_for_repeats() found
var looked := 0  # steps it took
var _one := Mutex.new()  # for it: two filters can be looked through at a time
var _clock := RegEx.create_from_string(CLOCK)
var timed := false  # its lines say when they came


func read(all: String) -> void:
	text = all
	var plain := all.replace("\r\n", "\n")
	lines = plain.split("\n")
	if lines[-1] == "":
		lines.remove_at(lines.size() - 1)
	_whole = lines.size() - int(not lines.is_empty() and not plain.ends_with("\n"))
	level.resize(lines.size())
	var head := RegEx.create_from_string(HEAD)
	var with_time := RegEx.create_from_string(TIMED)
	var factorio := not lines.is_empty() and with_time.search(lines[0]) != null
	for n in mini(SPREAD, _whole):
		timed = timed or _clock.search(lines[n]) != null
	var i := 0
	while i < _whole:
		var end := i + 1
		var found := head.search(lines[i])
		var kind := PLAIN
		if found != null:
			kind = WARNING if found.get_string(2) != "" or found.get_string(4) != "" else ERROR
			if found.get_string(5) != "" and not factorio:
				end = _crash_end(i)
			elif not factorio:
				end = _godot_end(i, head)
			(errors if kind == ERROR else warnings).append(i)
		while factorio and end < _whole and with_time.search(lines[end]) == null and head.search(lines[end]) == null:
			end += 1
		heads.append(i)
		for n in range(i, end):
			level[n] = kind
			widest = maxi(widest, lines[n].length() + lines[n].count("\t") * 3)  # drawn as four spaces
		i = end
	if _whole < lines.size():
		heads.append(_whole)
		widest = maxi(widest, lines[-1].length() + lines[-1].count("\t") * 3)
	heads.append(lines.size())
	var known := {}
	var shapes := RegEx.create_from_string(NUMBERS).sub(plain, "#", true).split("\n")
	for e in heads.size() - 1:
		var from := heads[e]
		var shape := shapes[from] if heads[e + 1] == from + 1 else "\n".join(shapes.slice(from, heads[e + 1]))
		if from == _whole:
			shape = "\n"  # like no other
		if not known.has(shape):
			known[shape] = known.size()
		_shapes.append(known[shape])


## The first and the last line of what `line` is a part of: an error with its stack.
func entry(line: int) -> Vector2i:
	var e := heads.bsearch(line, false) - 1
	return Vector2i(heads[e], heads[e + 1] - 1)


## Where Godot's error in line `at` ends: past "   at: ..." and the stack under it.
func _godot_end(at: int, head: RegEx) -> int:
	var end := at + 1
	for n in range(at + 1, mini(at + SPREAD, _whole)):
		if head.search(lines[n]) != null:
			break
		if lines[n].begins_with("   at: "):
			end = n
			break
	while end < _whole and lines[end].begins_with("   "):
		end += 1
	return end


func _crash_end(at: int) -> int:
	for n in range(at + 1, mini(at + LONGEST_CRASH, _whole)):
		if lines[n].begins_with("-- END OF"):
			return n + 1
	return at + 1


## When the entry in line `first` came and, much later, the one in line `last`: "from 12.904 to 88.120", "" without times.
func between(first: int, last: int) -> String:
	if not timed:
		return ""
	var a := _clock.search(lines[first])
	var b := _clock.search(lines[last])
	return "" if a == null or b == null else "from %s to %s" % [a.get_string(1) + a.get_string(2), b.get_string(1) + b.get_string(2)]


## What is shown: [the line of every row, how often it came, the fold it is in, where it came last; and of every closed fold
## its first line, its last]. A fold has the number of its first line, -1 is none. How often is 1 for most rows, and stands on
## the first row of what repeats; below 0 in a fold that `opened` (its first line -> true) shows whole.
## `problems`: only errors and warnings.
func rows(problems: bool, fold: bool, opened: Dictionary) -> Array:
	var at: PackedInt32Array = []
	var times: PackedInt32Array = []
	var of: PackedInt32Array = []
	var last: PackedInt32Array = []
	var from: PackedInt32Array = []
	var to: PackedInt32Array = []
	var entries := _entries(problems)
	var repeats: Array = _repeating(problems, entries) if fold else []
	var next := 0
	var i := 0
	while i < entries.size():
		var until := i + 1
		var name := -1
		var parts := {}  # entry -> [how often, the last]
		var shown: PackedInt32Array = [i]
		if next < repeats.size() and int(repeats[next][0]) == i:
			var r: PackedInt32Array = repeats[next]
			next += 1
			until = r[1]
			name = heads[entries[i]]
			var open := opened.has(name)
			shown = range(i, until) if open else []
			for p in range(3, r.size(), 3):
				parts[r[p]] = [-r[p + 1] if open else r[p + 1], heads[entries[r[p + 2]]]]
				if not open:
					shown.append_array(range(r[p], r[p] + r[2]))
			if not open:
				from.append(name)
				to.append(heads[entries[until - 1] + 1] - 1)
		for n in shown:
			for line in range(heads[entries[n]], heads[entries[n] + 1]):
				at.append(line)
				times.append(1)
				of.append(name)
				last.append(line)
			if parts.has(n):
				var first := at.size() - (heads[entries[n] + 1] - heads[entries[n]])
				times[first] = parts[n][0]
				last[first] = parts[n][1]
		i = until
	return [at, times, of, last, from, to]


func _entries(problems: bool) -> PackedInt32Array:
	if not problems:
		return PackedInt32Array(range(heads.size() - 1))
	var out: PackedInt32Array = []
	for e in heads.size() - 1:
		if level[heads[e]] != PLAIN:
			out.append(e)
	return out


func _repeating(problems: bool, entries: PackedInt32Array) -> Array:
	_one.lock()
	if not _repeats.has(problems):
		_repeats[problems] = _look_for_repeats(entries)
	var out: Array = _repeats[problems]
	_one.unlock()
	return out


## Every fold, as [its first entry, one past its last, how many entries a part has, and of each part: its first entry, how often
## it came, where it came last]. A block that repeats is one part; of those that take turns each is one.
func _look_for_repeats(entries: PackedInt32Array) -> Array:
	var out: Array = []
	var count := entries.size()
	var ids: PackedInt32Array = []
	var next: PackedInt32Array = []  # where the same comes next
	var third: PackedInt32Array = []  # and after that
	ids.resize(count)
	next.resize(count)
	third.resize(count)
	var seen := {}
	for i in range(count - 1, -1, -1):
		ids[i] = _shapes[entries[i]]
		next[i] = seen.get(ids[i], count)
		third[i] = next[next[i]] if next[i] < count else count
		seen[ids[i]] = i
	var work := [WORK * count]
	var i := 0
	while i < count:
		if third[i] == count or int(work[0]) <= 0:
			i += 1
			continue
		var block := _block(i, entries, ids, next, work)
		var turns := _turns(i, ids, third, work)
		var better := block
		# A block reads better than its lines each with a number, unless it has one of them twice or they go on in another order.
		if not turns.is_empty() and (block.is_empty() or turns[1] >= block[1] + block[2] \
				or turns[1] >= block[1] and (turns.size() / 3 - 1 < block[2] or _only_problems(i, i + block[2], entries))):
			better = turns
		if better.is_empty():
			i += 1
			continue
		out.append(better)
		i = better[1]
	looked = WORK * count - int(work[0])
	return out


func _only_problems(from: int, to: int, entries: PackedInt32Array) -> bool:
	for i in range(from, to):
		if level[heads[entries[i]]] == PLAIN:
			return false
	return true


## The block that begins at `i` and is there at least three times, one right after the other: of several the one that goes on longest.
func _block(i: int, entries: PackedInt32Array, ids: PackedInt32Array, next: PackedInt32Array, work: Array) -> PackedInt32Array:
	var count := ids.size()
	var best := i
	var size := 0
	var n := next[i]
	while n < count and n - i <= BLOCK and i + (n - i) * MANY <= count:
		var p := n - i
		n = next[n]
		work[0] -= 1
		# Within what repeats already, one that is longer is only the same several times over.
		if p <= best - i - size or ids[i + p * 2] != ids[i]:
			continue
		if p > 1 and heads[entries[i + p - 1] + 1] - heads[entries[i]] > BLOCK and _lines_of(i, i + p, entries) > BLOCK:
			break
		if ids.slice(i, i + p * (MANY - 1)) != ids.slice(i + p, i + p * MANY):
			continue
		var end := i + p * MANY
		while end < count and ids[end] == ids[end - p]:
			end += 1
		work[0] -= end - i
		end -= (end - i) % p
		if end > best:
			best = end
			size = p
	return PackedInt32Array([i, best, size, i, (best - i) / size, best - size]) if size > 0 else PackedInt32Array()


func _lines_of(from: int, to: int, entries: PackedInt32Array) -> int:
	var sum := 0
	for i in range(from, to):
		sum += heads[entries[i] + 1] - heads[entries[i]]
	return sum


## From `i` on, as long as nothing comes but a few that each are there at least three times. What comes less often ends it.
func _turns(i: int, ids: PackedInt32Array, third: PackedInt32Array, work: Array) -> PackedInt32Array:
	var first := {}
	var end := i
	while end < ids.size():
		if not first.has(ids[end]):
			if first.size() == FEW or third[end] == ids.size() or third[end] - end > REACH:
				break
			first[ids[end]] = end
		end += 1
	work[0] -= end - i
	var was := -1
	while was != end:
		was = end
		for f: int in first.values():
			if f < end and third[f] >= end:
				end = f
	if end <= i:
		return PackedInt32Array()
	var times := {}
	var last := {}
	for n in range(i, end):
		times[ids[n]] = int(times.get(ids[n], 0)) + 1
		last[ids[n]] = n
	var out := PackedInt32Array([i, end, 1])
	for id: int in times:
		out.append_array(PackedInt32Array([first[id], times[id], last[id]]))
	return out


## The lines with `words` in them, in any case. One in a closed fold is there when the line that stands for it hasn't got them.
func find(words: String, shown: Array, problems: bool) -> PackedInt32Array:
	var out: PackedInt32Array = []
	var at: PackedInt32Array = shown[0]
	for line in at:
		if lines[line].containsn(words):
			out.append(line)
	var from: PackedInt32Array = shown[4]
	var to: PackedInt32Array = shown[5]
	for f in from.size():
		var r := at.bsearch(from[f])
		var stands := {}  # shape -> the first line of the entry that is shown
		for e in range(heads.bsearch(from[f]), heads.bsearch(to[f])):
			var head := heads[e]
			if problems and level[head] == PLAIN:
				continue
			if r < at.size() and at[r] == head:
				r += heads[e + 1] - head
				if not stands.has(_shapes[e]):
					stands[_shapes[e]] = head
				continue
			var by := int(stands[_shapes[e]]) - head
			for line in range(head, heads[e + 1]):
				if lines[line].containsn(words) and not lines[line + by].containsn(words):
					out.append(line)
	out.sort()
	return out


## The closed fold that hides `line`; -1 when it is shown, or not there with this filter.
static func fold_of(line: int, shown: Array) -> int:
	var at: PackedInt32Array = shown[0]
	var r := at.bsearch(line)
	if r < at.size() and at[r] == line:
		return -1
	var f := (shown[4] as PackedInt32Array).bsearch(line, false) - 1
	return shown[4][f] if f >= 0 and shown[5][f] >= line else -1
