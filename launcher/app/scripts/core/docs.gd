extends RefCounted
## The guide (data/guide.json): Zenith's pages and its longer documents.
##
## A page ("page" in the list) is in the launcher, made by tools/guide_pages.py from docs/systems: nothing is asked for it.
## page() gives it for the version the player has: what a later one brings is marked, what a later one ended is left out.
## With none installed it is for the newest one the pages know: that is the one they are about to install.
##
## A document is markdown, read from the first of these that has it: the launcher itself (its own guide), the current
## version's folder (a download brings its own documents), the cache, and GitHub, at that version's tag, or main when it
## has none. GitHub is asked only when the player lets the launcher ask on its own, or pressed the button for it.

const Args := preload("res://scripts/core/args.gd")
const Content := preload("res://scripts/core/content.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")

const LIST_FILE := "res://data/guide.json"
const PAGES_DIR := "res://data/guide/"
const PAGES_PATH := "docs/systems/"  # in the repository
const RAW := "https://raw.githubusercontent.com/Zenith-3D-Team/Zenith/"
const PAGES := "https://github.com/Zenith-3D-Team/Zenith/blob/"
const LAUNCHER_PAGES := "https://github.com/Zenith-3D-Team/Zenith-Launcher/blob/main/"  # the launcher's own documents
const MAX_RESULTS := 60
const MOST_OF_ONE := 5  # parts of one page
const SMALL_WORDS := ["a", "all", "an", "and", "are", "at", "be", "can", "can't", "change", "do", "does", "doesn't", "don't", "for", "from", "get", "has",
	"have", "how", "i", "in", "is", "isn't", "it", "make", "me", "my", "no", "not", "of", "off", "on", "or", "out", "so", "that", "the", "there", "this", "to", "turn",
	"use", "want", "what", "when", "where", "which", "why", "with", "work", "working", "works", "you", "your", "zenith"]
## A question with one of these is about something that goes wrong.
const TROUBLE := ["not", "isn't", "doesn't", "don't", "can't", "won't", "wrong", "problem", "problems", "error", "errors", "crash", "crashes", "crashed", "fail", "fails", "weird",
	"strange", "broken", "bugged", "missing", "gone", "stuck"]
## What players say -> what the pages say.
const SAME_AS := {"lag": "slow", "laggy": "slow", "lagging": "slow", "weird": "wrong", "strange": "wrong", "broken": "wrong", "bugged": "wrong", "hotkeys": "key",
	"keybinds": "key", "controls": "key", "gore": "gore", "delete": "remove"}
const BETWEEN := "  ·  "  # the cells of a table's row, in the search

var app: Object
var _docs: Array = []  # {id, title, about, group, folded, path, file, builtin, page, for}
var _pages := {}  # "id version" -> page()
var _parts := {}  # text's hash, or a page's id and version -> its sections, for search()


func setup(a: Object) -> void:
	app = a
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIST_FILE))
	var made: Variant = JSON.parse_string(FileAccess.get_file_as_string(PAGES_DIR + "pages.json"))
	var pages: Dictionary = made["pages"] if made is Dictionary else {}
	for g: Dictionary in (data if data is Array else []):
		for d: Dictionary in g["docs"]:
			if d.has("page"):
				if not pages.has(d["page"]):
					continue
				d.merge(pages[d["page"]])
				d["id"] = d["page"]
				d["path"] = PAGES_PATH + str(d["page"]) + ".html"
			d["group"] = str(g["group"])
			d["folded"] = bool(g.get("folded", false))
			d["minor"] = bool(g.get("minor", false))  # not for most players: found last
			_docs.append(d)


## [{id, title, about, group, folded, url}] in the order the page shows them; folded: its group is closed at first.
func list() -> Array:
	return _docs.map(func(d: Dictionary) -> Dictionary:
		return {"id": d["id"], "title": d["title"], "about": d["about"], "group": d["group"], "folded": d["folded"], "url": url(str(d["id"]))})


## One of Zenith's pages for the player's version: {title, lead, note, blocks}; {} when the id isn't a page's.
func page(id: String) -> Dictionary:
	var d := _doc(id)
	if not d.has("page"):
		return {}
	var version := installed()
	var key := id + " " + version
	if not _pages.has(key):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PAGES_DIR + id + ".json"))
		if not data is Dictionary:
			return {}
		if version == "":
			version = str(data["covers"])
		_pages[key] = {"title": data["title"], "lead": _now(data["lead"], version), "blocks": _blocks_now(data["blocks"], version),
			"note": _about_version(str(data["for"]), str(data["covers"]), installed())}
	return _pages[key]


## "0.3.3", or "" when none is installed or it has no such number.
func installed() -> String:
	var version := str(_install().get("version", ""))
	return version if RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(version) != null else ""


## `written`: the version a page describes; `covers`: the newest one whose news are marked in it.
static func _about_version(written: String, covers: String, have: String) -> String:
	if have == "":
		return "Describes Zenith %s." % covers
	if Content.compare_versions(have, written) < 0:
		return "Describes Zenith %s. You have %s, so some of this may be different for you." % [written, have]
	if Content.compare_versions(have, covers) > 0:
		return "Describes Zenith %s. You have %s, so what is newest may be missing here." % [covers, have]
	return "Describes Zenith %s, the version you have." % have


## A text without what a later version ended ([words, style, link, "0.3.4"]) and, once that version is there, without the
## mark that it is still to come ([version, "n"]).
static func _now(text: Array, version: String) -> Array:
	var out: Array = []
	var space := true  # so far it ends with one, or is empty: another is left out
	for r: Variant in text:
		if r is Array and (r.size() > 3 and _has(version, str(r[3])) or r.size() > 1 and str(r[1]) == "n" and _has(version, str(r[0]))):
			continue
		var words := str(r[0]) if r is Array else str(r)
		if space and words.begins_with(" "):
			words = words.trim_prefix(" ")
			if words == "":
				continue
			if r is Array:
				r = [words] + (r as Array).slice(1)
			else:
				r = words
		out.append(r)
		space = words.ends_with(" ") or words.ends_with("\n")
	return out


static func _has(version: String, wanted: String) -> bool:
	return version != "" and Content.compare_versions(version, wanted) >= 0


static func _blocks_now(blocks: Array, version: String) -> Array:
	var out: Array = []
	for b: Dictionary in blocks:
		if b.has("until") and _has(version, str(b["until"])):
			continue
		for part: String in ["text", "title", "caption"]:
			if b.get(part) is Array:
				b[part] = _now(b[part], version)
		if b.has("blocks"):
			b["blocks"] = _blocks_now(b["blocks"], version)
		if b.has("rows"):
			var ends: Dictionary = b.get("until_rows", {})
			var rows: Array = []
			for n in (b["rows"] as Array).size():
				if not (ends.has(str(n)) and _has(version, str(ends[str(n)]))):
					rows.append((b["rows"][n] as Array).map(func(cell: Array) -> Array: return _now(cell, version)))
			b["rows"] = rows
		out.append(b)
	return out


func _doc(id: String) -> Dictionary:
	for d: Dictionary in _docs:
		if str(d["id"]) == id:
			return d
	return {}


## The document's page on GitHub; "" for one of Zenith's pages, which would be only its source there.
func url(id: String) -> String:
	var d := _doc(id)
	if d.has("page"):
		return ""
	if d.has("builtin"):
		return LAUNCHER_PAGES + str(d["path"])
	return PAGES + _refs()[0] + "/" + str(d["path"]) if not d.is_empty() else ""


## The folder it is in on GitHub, for its relative links.
func base_url(id: String) -> String:
	return url(id).get_base_dir() + "/"


## The document or page a relative link in `id` goes to, "" when the guide hasn't it. A page can stand for documents that
## tell the same, or for a part of one ("also" in the list): links to these lead to it.
func resolve(id: String, link: String) -> String:
	var path := str(_doc(id).get("path", "")).get_base_dir().path_join(link.get_slice("#", 0)).simplify_path()
	if link.contains("#"):
		for d: Dictionary in _docs:
			if (d.get("also", []) as Array).has(path + "#" + link.get_slice("#", 1)):
				return str(d["id"])
	for d: Dictionary in _docs:
		if str(d["path"]) == path or (d.get("also", []) as Array).has(path):
			return str(d["id"])
	return ""


func _install() -> Dictionary:
	var parts: Object = app.get("installs")
	return parts.call("current") if parts != null else {}


## The tags to read at, best first.
func _refs() -> Array[String]:
	return ["v" + installed(), "main"] if installed() != "" else ["main"]


## {ok, text, source: "launcher" | "install" | "kept" | "web" | "", error}. `manual`: the player asked for it.
func text(id: String, manual := false) -> Dictionary:
	var here := _at_hand(id)
	var net: Object = app.get("net")
	# A document of a release never changes; one kept from main does.
	var old := str(here.get("ref", "")) == "main" and net != null and bool(net.call("allowed", manual))
	if (bool(here["ok"]) and not old) or _doc(id).is_empty():
		return here
	var error := "offline"
	if net != null:
		for ref in _refs():
			var r: Dictionary = await net.call("fetch", RAW + ref + "/" + str(_doc(id)["path"]), manual)
			if bool(r["ok"]):
				return {"ok": true, "text": (r["body"] as PackedByteArray).get_string_from_utf8(), "source": "kept" if bool(r["cached"]) else "web", "error": ""}
			error = str(r["error"])
			if int(r["code"]) != 404:
				break
	return here if bool(here["ok"]) else {"ok": false, "text": "", "source": "", "error": error}


## What text() gives without asking anybody.
func _at_hand(id: String) -> Dictionary:
	var d := _doc(id)
	if d.is_empty():
		return {"ok": false, "text": "", "source": "", "error": "there is no such document"}
	if d.has("page"):
		return {"ok": not page(id).is_empty(), "text": "", "source": "launcher", "error": "it is missing from this launcher"}
	if d.has("builtin"):
		var t := FileAccess.get_file_as_string(str(d["builtin"]))
		return {"ok": t != "", "text": t, "source": "launcher", "error": "" if t != "" else "it is missing from this launcher"}
	var dir := str(_install().get("dir", ""))
	if d.has("file") and dir != "" and FileAccess.file_exists(dir.path_join(str(d["file"]))):
		return {"ok": true, "text": FileAccess.get_file_as_string(dir.path_join(str(d["file"]))), "source": "install", "error": ""}
	var net: Object = app.get("net")
	if net != null:
		for ref in _refs():
			var body: PackedByteArray = net.call("kept_body", RAW + ref + "/" + str(d["path"]))
			if not body.is_empty():
				return {"ok": true, "text": body.get_string_from_utf8(), "source": "kept", "error": "", "ref": ref}
	return {"ok": false, "text": "", "source": "", "error": "offline"}


## The documents at hand that search() looks through.
func searchable() -> int:
	return _docs.filter(func(d: Dictionary) -> bool: return bool(_at_hand(str(d["id"]))["ok"])).size()


## Parts of the documents at hand that hold every word: [{id, title, heading, anchor, line, excerpt}], the page that fits
## best first, and all its parts together. A word in a page's name counts most, then one in a heading, then what a line
## begins with, then the text. What is technical, for developers or in a long document comes after the player's pages.
func search(words: String) -> Array:
	var wanted := important(words)
	if wanted.is_empty():
		return []
	var trouble := Array(_said(words)).any(func(w: String) -> bool: return TROUBLE.has(w))
	var said := " ".join(_said(words))
	var found := _search(wanted, wanted.size(), said, trouble)
	return found if not found.is_empty() or wanted.size() < 2 else _search(wanted, wanted.size() - 1, said, trouble)


## The words of a question that say what it is about, each without its ending, so that it is found in every form:
## "Where are my worlds?" -> "world", "game crashes" -> "game", "crash".
static func important(words: String) -> PackedStringArray:
	var all := _said(words)
	var kept := PackedStringArray()
	for w in all:
		if not SMALL_WORDS.has(w):
			kept.append(str(SAME_AS.get(w, _stem(w))))
	return kept if not kept.is_empty() else all


## What was typed, word by word; "cant" is "can't".
static func _said(words: String) -> PackedStringArray:
	var out := words.to_lower().replace("?", " ").replace("!", " ").replace(",", " ").replace("’", "'").split(" ", false)
	for i in out.size():
		if out[i] in ["cant", "dont", "doesnt", "isnt", "wont"]:
			out[i] = out[i].trim_suffix("t") + "'t"
	return out


static func _stem(word: String) -> String:
	for ending: String in ["ing", "ly", "es", "ed", "s"]:
		var rest := word.trim_suffix(ending)
		if rest != word and rest.length() >= (3 if ending == "s" else 4) and not word.ends_with("ss"):
			return rest
	return word


## `least`: how many of the words a part has to hold; `said`: what was typed.
func _search(wanted: PackedStringArray, least: int, said: String, trouble: bool) -> Array:
	var pages: Array = []  # [points, its place in the list, its parts]
	for n in _docs.size():
		var d: Dictionary = _docs[n]
		var here := _at_hand(str(d["id"]))
		if not bool(here["ok"]):
			continue
		var hits: Array = []  # [points, its place on the page, what was found]
		var less := 25 if bool(d["minor"]) else 0
		if not d.has("page"):
			less += 5
		var name_of := str(d["title"]).to_lower()
		var about := _share(str(d["about"]).to_lower(), wanted)
		if _share(name_of, wanted) >= 1.0 or about >= 1.0:
			var whole := name_of.length() - " ".join(wanted).length() in [0, 1, 2]
			hits.append([(130 if whole and name_of.begins_with(wanted[0]) else 100 if about < 1.0 else 70) - less, -1, {"id": d["id"], "title": d["title"], "heading": "", "anchor": "", "line": 0, "excerpt": str(d["about"])}])
		var parts := _sections(str(here["text"]), str(d["id"]) if d.has("page") else "") if str(d["id"]) != "problems" else []  # it has the other pages' words
		for at in parts.size():
			var s: Dictionary = parts[at]
			var all := str(s["lower"])
			if Array(wanted).filter(func(w: String) -> bool: return _fits(all, w) > 0.0).size() < least:
				continue
			var found := {"id": d["id"], "title": d["title"], "heading": s["heading"], "anchor": s["anchor"]}
			var best := _excerpt(s, wanted)
			var points := 10.0 + 50.0 * _share(str(s["heading"]).to_lower(), wanted) + 15.0 * float(best["share"]) + 10.0 * _share(name_of, wanted)
			var phrase := " ".join(wanted)
			if all.contains("\n" + phrase):  # what a line is about: a setting, a word that is explained
				points += 25.0
			elif wanted.size() > 1 and all.contains(phrase):
				points += 15.0
			if said.contains(" ") and all.contains(said):
				points += 45.0
			if bool(s["technical"]):
				points -= 40.0
			elif trouble and (str(s["heading"]).begins_with("If something") or str(s["heading"]).begins_with("When something")):
				points += 40.0
			elif str(s["heading"]).begins_with("Optional"):
				points -= 30.0
			points += 5.0 * about
			best.erase("share")
			found.merge(best)
			hits.append([points - less, at, found])
		if not hits.is_empty():
			hits.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[1] < b[1])
			pages.append([hits[0][0], n, hits.slice(0, MOST_OF_ONE).map(func(h: Array) -> Dictionary: return h[2])])
	pages.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[1] < b[1])
	var out: Array = []
	for p: Array in pages:
		out.append_array(p[2])
	return out.slice(0, MAX_RESULTS)


## How many of the words are in a text, 0 to 1.
static func _share(text: String, wanted: PackedStringArray) -> float:
	var sum := 0.0
	for w in wanted:
		sum += _fits(text, w)
	return sum / maxf(1.0, wanted.size())


## How well a text has a word: 1 at the beginning of one of its words, half in the middle of one, 0 not at all. A short
## one has to be a whole word: "mod" isn't in "mode".
static func _fits(text: String, word: String) -> float:
	var at := text.find(word)
	var best := 0.0
	while at >= 0 and best < 1.0:
		var end := at + word.length()
		if text.substr(end, 1) == "s":
			end += 1
		var begins := at == 0 or not _letter(text.unicode_at(at - 1))
		if word.length() > 3 or begins and (end >= text.length() or not _letter(text.unicode_at(end))):
			best = maxf(best, 1.0 if begins else 0.5)
		at = text.find(word, at + 1)
	return best


static func _letter(c: int) -> bool:
	return c >= 97 and c <= 122 or c >= 48 and c <= 57


## A document (its text) or page (its id) cut at its headings:
## {heading, anchor, technical: in a folded part, lower: all its words, lines: [words as they are], at: first line}.
func _sections(md: String, page_id := "") -> Array:
	var key: Variant = md.hash() if page_id == "" else page_id + " " + installed()
	if _parts.has(key):
		return _parts[key]
	var out: Array = []
	var now := {}
	var blocks: Array = Text.parse(md) if page_id == "" else _flat(page(page_id))
	for b: Dictionary in blocks:
		if str(b["t"]) == "h" or now.is_empty():
			now = {"heading": "", "anchor": "", "technical": b.has("technical"), "lines": PackedStringArray(), "at": 0}
			out.append(now)
		if str(b["t"]) == "h":
			now["heading"] = Text.plain(b["text"])
			now["anchor"] = b["anchor"]
		_words_of(b, now)
	var line := 1
	for s: Dictionary in out:
		s["at"] = line
		line += (s["lines"] as PackedStringArray).size()
		s["lower"] = "\n".join(s["lines"]).to_lower()
	_parts[key] = out
	return out


## A page's blocks with those of its boxes and folded parts in their place; a folded part's name is a heading.
static func _flat(of: Dictionary, technical := false) -> Array:
	var out: Array = [{"t": "p", "text": of["lead"]}] if of.has("lead") else []
	for b: Dictionary in of.get("blocks", []):
		var fold := str(b["t"]) == "fold"
		if fold:
			out.append({"t": "h", "text": [b["title"]], "anchor": b["anchor"], "technical": true})
		if b.has("blocks"):
			out.append_array(_flat({"blocks": b["blocks"]}, technical or fold))
		elif technical and str(b["t"]) == "h":
			out.append({"t": "h", "text": b["text"], "anchor": b["anchor"], "technical": true})
		else:
			out.append(b)
	return out


func _words_of(b: Dictionary, into: Dictionary) -> void:
	var lines: PackedStringArray = into["lines"]
	match str(b["t"]):
		"table":
			for r: Variant in b["rows"]:
				lines.append(_bare(BETWEEN.join(r)) if r is PackedStringArray else BETWEEN.join((r as Array).map(func(c: Array) -> String: return Text.plain(c))))
		"cards":
			for c: Dictionary in b["cards"]:
				lines.append("%s: %s" % [c["title"], c["about"]])
		"fig":
			lines.append(Text.plain(b.get("caption", "")))
		"quote":
			into["lines"] = lines
			for inner: Dictionary in b["blocks"]:
				_words_of(inner, into)
			return
		"code":
			lines.append_array(str(b["text"]).split("\n"))
		_:
			if b.has("text"):
				lines.append(_bare(str(b["text"])) if b["text"] is String else Text.plain(b["text"]))
	into["lines"] = lines


## The words of a line, near enough for searching: Text.plain() on every line of every document takes too long.
static func _bare(text: String) -> String:
	if text.contains("]("):
		text = RegEx.create_from_string("\\]\\([^)]*\\)").sub(text, "", true).replace("[", "")
	return text.replace("**", "").replace("`", "").replace("\n", " ")


## {line, excerpt, share}: the line with the most of the words, from the beginning of the sentence they are in, or of a word
## near them when that is far; share: how many of the words it has.
static func _excerpt(s: Dictionary, wanted: PackedStringArray) -> Dictionary:
	var lines: PackedStringArray = s["lines"]
	var best := -1
	var most := 0.0
	for n in range(1 if str(s["heading"]) != "" else 0, lines.size()):  # the heading is shown over it already
		var share := _share(lines[n].to_lower(), wanted)
		if share > most:
			best = n
			most = share
	if best < 0:
		return {"line": int(s["at"]), "excerpt": str(lines[1]).left(160) if lines.size() > 1 else "", "share": 0.0}
	var line := lines[best]
	var low := line.to_lower()
	var first := line.length()
	for w in wanted:
		var at := low.find(w)
		if at >= 0:
			first = mini(first, at)
	var from := 0
	if first > 40:
		for mark: String in [". ", "? ", "! ", ": ", BETWEEN]:
			var at := line.rfind(mark, first - 1)
			if at >= 0 and at + mark.length() <= first and first - at < 110:
				from = maxi(from, at + mark.length())
		if from == 0:
			var at := line.rfind(" ", maxi(0, first - 50))
			from = at + 1 if at >= 0 else 0
	var words := line.substr(from, 170)
	var cut := from + 170 < line.length()
	if cut:
		words = words.left(maxi(words.rfind(" "), 100))
	return {"line": int(s["at"]) + best, "excerpt": ("… " if from > 0 else "") + words.strip_edges() + (" …" if cut else ""), "share": most}
