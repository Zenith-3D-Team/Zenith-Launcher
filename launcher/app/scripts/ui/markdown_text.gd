extends RefCounted
## GitHub-flavoured markdown read into blocks and runs of words, with nothing drawn: markdown.gd makes controls of them,
## docs.gd searches them. It has what Zenith's release notes and documents use, no more.

const TAGS := "a|abbr|b|big|blockquote|br|center|code|dd|del|details|div|dl|dt|em|font|h[1-6]|hr|i|img|ins|kbd|li|ol|p|picture|pre|s|small|source|span|strike|strong|sub|summary|sup|table|tbody|td|tfoot|th|thead|tr|tt|u|ul|video"
const ALERTS := {"[!NOTE]": "Note", "[!TIP]": "Tip", "[!IMPORTANT]": "Important", "[!WARNING]": "Warning", "[!CAUTION]": "Caution"}

static var _res := {}  # pattern -> RegEx


static func _re(pattern: String) -> RegEx:
	if not _res.has(pattern):
		_res[pattern] = RegEx.create_from_string(pattern)
	return _res[pattern]


# --- the text ------------------------------------------------------------------------------------------------------

## The document without its HTML comments and without the parts only Zenith's development builds have
## (<!-- dev --> to <!-- /dev -->). Code blocks stay as they are.
static func clean(md: String) -> String:
	md = md.replace("\r\n", "\n").replace("\r", "\n").trim_prefix("\ufeff")
	if not md.contains("<!--"):
		return md
	var out := PackedStringArray()
	var fence := ""
	var in_comment := false
	var in_dev := false
	for line in md.split("\n"):
		var bare := line.strip_edges()
		if not in_comment and (fence != "" or _fence(bare) != ""):
			if not in_dev:
				out.append(line)
			if fence == "":
				fence = _fence(bare)
			elif _closes(bare, fence):
				fence = ""
			continue
		var kept := ""
		var rest := line
		var cut := false
		while true:
			if in_comment:
				cut = true
				var end := rest.find("-->")
				if end < 0:
					break
				in_comment = false
				rest = rest.substr(end + 3)
			var at := rest.find("<!--")
			while at >= 0 and rest.left(at).count("`") % 2 == 1:  # written about, in `code`
				at = rest.find("<!--", at + 4)
			if at < 0:
				if not in_dev:
					kept += rest
				break
			if not in_dev:
				kept += rest.left(at)
			rest = rest.substr(at + 4)
			in_comment = true
			var close := rest.find("-->")
			var word := rest.left(close).strip_edges() if close >= 0 else ""
			if word == "dev":
				in_dev = true
			elif word == "/dev":
				in_dev = false
		if (cut or in_dev) and kept.strip_edges() == "":
			continue
		out.append(kept)
	return "\n".join(out)


## The ``` or ~~~ a code block starts with, "" when the line is none.
static func _fence(bare: String) -> String:
	if not (bare.begins_with("```") or bare.begins_with("~~~")):
		return ""
	var n := 3
	while n < bare.length() and bare[n] == bare[0]:
		n += 1
	if bare[0] == "`" and bare.substr(n).contains("`"):
		return ""  # ```code``` inside a line
	return bare.left(n)


static func _closes(bare: String, fence: String) -> bool:
	return bare.length() >= fence.length() and bare.begins_with(fence) and bare.replace(fence[0], "") == ""


## Its blocks, in order:
##   {t: "h", level, text, anchor}  {t: "p", text, indent}  {t: "li", text, indent, bullet}  {t: "code", text, indent}
##   {t: "table", rows: [[cell]], align: [0|1|2], indent}  {t: "quote", blocks}  {t: "hr"}  {t: "note", text}
static func parse(md: String) -> Array:
	return _parse(clean(md).split("\n"), {})


static func _parse(lines: PackedStringArray, anchors: Dictionary) -> Array:
	var item := _re("^(\\s*)([-*+]|\\d{1,9}[.)])(?:\\s+(.*))?$")
	var rule := _re("^\\s{0,3}([-*_])(?:\\s*\\1){2,}\\s*$")
	var head := _re("^\\s{0,3}(#{1,6})(?:\\s+(.*?))?(?:\\s+#+)?\\s*$")
	var delim := _re("^\\s*\\|?\\s*:?-+:?\\s*(?:\\|\\s*:?-+:?\\s*)*\\|?\\s*$")
	var out: Array = []
	var open := {}  # the paragraph or list item that the next line may go on
	var stack: Array[int] = []  # the indents of the lists that are open
	var blank := true
	var i := 0
	while i < lines.size():
		var line := lines[i].replace("\t", "    ")
		var bare := line.strip_edges()
		var pad := line.length() - line.strip_edges(true, false).length()
		i += 1
		if bare == "":
			open = {}
			blank = true
			continue
		var was_blank := blank
		blank = false
		var first := bare[0]
		var depth := 0  # how many lists this line is inside of
		for s in stack:
			if pad > s:
				depth += 1
		if first == "`" or first == "~":
			var fence := _fence(bare)
			if fence != "":
				var code := PackedStringArray()
				while i < lines.size() and not _closes(lines[i].strip_edges(), fence):
					var l := lines[i].replace("\t", "    ")
					code.append(l.substr(mini(pad, l.length() - l.strip_edges(true, false).length())))
					i += 1
				i += 1
				if bare.trim_prefix(fence).strip_edges().to_lower().begins_with("mermaid"):
					out.append({"t": "note", "text": "A diagram is here: open this page on GitHub to see it."})
				else:
					out.append({"t": "code", "text": "\n".join(code), "indent": depth})
				open = {}
				continue
		if (first in ["=", "-"]) and str(open.get("t", "")) == "p" and bare.replace(first, "") == "":
			open["t"] = "h"
			open["level"] = 1 if first == "=" else 2
			open["anchor"] = _anchor(str(open["text"]), anchors)
			open = {}
			continue
		if first == "#":
			var h := head.search(line)
			if h != null:
				var text := h.get_string(2)
				out.append({"t": "h", "level": h.get_string(1).length(), "text": text, "anchor": _anchor(text, anchors)})
				open = {}
				stack.clear()
				continue
		if (first in ["-", "*", "_"]) and rule.search(line) != null:
			out.append({"t": "hr"})
			open = {}
			stack.clear()
			continue
		if first == ">":
			var inner := PackedStringArray()
			i -= 1
			while i < lines.size() and lines[i].strip_edges() != "" and (lines[i].strip_edges().begins_with(">") or not inner.is_empty()):
				var q := lines[i].strip_edges(true, false)
				q = q.trim_prefix(">").trim_prefix(" ")
				inner.append("**%s**  " % ALERTS[q.strip_edges()] if ALERTS.has(q.strip_edges()) else q)
				i += 1
			out.append({"t": "quote", "blocks": _parse(inner, anchors)})
			open = {}
			continue
		if first in ["-", "*", "+"] or first.is_valid_int():
			var m := item.search(line)
			# "1986. A year" in the middle of a paragraph is no list; only one that starts with 1 is.
			if m != null and (open.is_empty() or str(open["t"]) == "li" or first in ["-", "*", "+"] or m.get_string(2).left(-1) == "1"):
				while not stack.is_empty() and pad < stack[-1]:
					stack.pop_back()
				if stack.is_empty() or pad >= stack[-1] + 2:
					stack.append(pad)
				var body := m.get_string(3)
				var bullet := "•" if not first.is_valid_int() else m.get_string(2)
				if body.begins_with("[ ] ") or body.to_lower().begins_with("[x] "):
					bullet = "☐" if body[1] == " " else "☑"
					body = body.substr(4)
				open = {"t": "li", "text": body, "indent": stack.size() - 1, "bullet": bullet}
				out.append(open)
				continue
		if line.contains("|") and i < lines.size() and lines[i].contains("|") and delim.search(lines[i]) != null:
			var top := _cells(line)
			var align: Array[int] = []
			for c in _cells(lines[i]):
				align.append(1 if c.begins_with(":") and c.ends_with(":") else 2 if c.ends_with(":") else 0)
			if top.size() == align.size():
				var rows: Array = [top]
				i += 1
				while i < lines.size() and lines[i].strip_edges() != "" and lines[i].contains("|"):
					var cells := _cells(lines[i])
					cells.resize(top.size())
					rows.append(cells)
					i += 1
				out.append({"t": "table", "rows": rows, "align": align, "indent": depth})
				open = {}
				continue
		if not open.is_empty():
			open["text"] = str(open["text"]) + _join(str(open["text"])) + bare + ("  " if line.ends_with("  ") else "")
			continue
		if was_blank and pad >= 4 and depth == 0:
			var code := PackedStringArray([line.substr(4)])
			while i < lines.size() and (lines[i].begins_with("    ") or lines[i].begins_with("\t") or lines[i].strip_edges() == ""):
				code.append(lines[i].replace("\t", "    ").substr(4))
				i += 1
			out.append({"t": "code", "text": "\n".join(code).strip_edges(false, true), "indent": 0})
			continue
		if depth == 0:
			stack.clear()
		open = {"t": "p", "text": bare + ("  " if line.ends_with("  ") else ""), "indent": depth}
		out.append(open)
	return out


## Two spaces at a line's end break the line; anything else goes on in it.
static func _join(so_far: String) -> String:
	return "\n" if so_far.ends_with("  ") else "" if so_far.ends_with("\n") else " "


static func _cells(line: String) -> PackedStringArray:
	var bare := line.strip_edges().replace("\\|", "\u0001").trim_prefix("|").trim_suffix("|")
	var out := PackedStringArray()
	for c in bare.split("|"):
		out.append(c.strip_edges().replace("\u0001", "|"))
	return out


## The name GitHub gives a heading: "Zenith's own add-ons" -> "zeniths-own-add-ons", the second one "...-1".
static func _anchor(text: String, taken: Dictionary) -> String:
	var slug := _re("[^\\p{L}\\p{N}_\\- ]").sub(plain(text).to_lower(), "", true).strip_edges().replace(" ", "-")
	var n := int(taken.get(slug, 0))
	taken[slug] = n + 1
	return slug if n == 0 else "%s-%d" % [slug, n]


## A text as the words a reader sees.
static func plain(text: Variant) -> String:
	var out := PackedStringArray()
	for r: Array in runs(text):
		out.append(("From " if str(r[1]) == "n" else "") + str(r[0]))
	return "".join(out)


## `text` cut at the words that were searched for: [[part, whether it is one], ...].
static func marked(text: String, find: PackedStringArray) -> Array:
	var out: Array = []
	var low := text.to_lower()
	var at := 0
	while at < text.length():
		var next := text.length()
		var long := 0
		for w in find:
			var n := low.find(w, at)
			if n >= 0 and (n < next or n == next and w.length() > long):
				next = n
				long = w.length()
		if next > at:
			out.append([text.substr(at, next - at), false])
		if long == 0:
			break
		out.append([text.substr(next, long), true])
		at = next + long
	return out


## The text cut into [words, style, link]; style is a set of "b" "i" "s" "c", link "" or where it goes. A text of one of
## Zenith's pages (tools/guide_pages.py) is cut already; there "k" is a key and "n" a version something begins with.
static func runs(text: Variant) -> Array:
	var out: Array = []
	if text is Array:
		for r: Variant in text:
			out.append([str(r), "", ""] if r is String else [str(r[0]), str(r[1]) if r.size() > 1 else "", str(r[2]) if r.size() > 2 else ""])
	else:
		_runs(str(text), "", "", out, 0)
	return out


static func _token() -> RegEx:
	# What is inside **bold** or a link: code, an escaped character, or anything but the marks of those. The three never
	# match the same text, so a mark without its end costs little to find out.
	var inner := "(?:`[^`]*`|\\\\.|[^`\\\\])+?"
	return _re("\\\\[!-/:-@\\[-`{-~]" \
		+ "|(?<tick>`+)(?<code>[^`](?:.*?[^`])?)\\k<tick>(?!`)" \
		+ "|!\\[(?<alt>[^\\]]*)\\]\\([^)]*\\)" \
		+ "|\\[(?<label>(?:`[^`]*`|\\\\.|!\\[[^\\]]*\\]\\([^)]*\\)|\\[[^\\[\\]]*\\]|[^`\\\\\\[\\]])+)\\]\\(\\s*<?(?<to>[^()\\s<>]*(?:\\([^()\\s]*\\)[^()\\s<>]*)*)>?(?:\\s+(?:\"[^\"]*\"|'[^']*'))?\\s*\\)" \
		+ "|<(?<auto>https?://[^>\\s]+)>" \
		+ "|</?(?<tag>(?i:" + TAGS + "))(?=[\\s/>])[^>]*>" \
		+ "|\\*\\*(?=\\S)(?<b1>" + inner + ")(?<=\\S)\\*\\*(?!\\*(?!\\*))" \
		+ "|(?<!\\w)__(?=\\S)(?<b2>" + inner + ")(?<=\\S)__(?!\\w)" \
		+ "|\\*(?=[^\\s*])(?<i1>" + inner + ")(?<=[^\\s*])\\*(?!\\*)" \
		+ "|(?<!\\w)_(?=[^\\s_])(?<i2>" + inner + ")(?<=[^\\s_])_(?!\\w)" \
		+ "|~~(?=\\S)(?<strike>" + inner + ")(?<=\\S)~~" \
		+ "|(?<![\\w/])(?<bare>https?://[^\\s<>\\[\\]`\"']+[^\\s<>\\[\\]`\"'.,;:!?)*_])")


static func _runs(text: String, style: String, link: String, out: Array, deep: int) -> void:
	if deep > 8:
		out.append([text, style, link])
		return
	var re := _token()
	var at := 0
	while at < text.length():
		var m := re.search(text, at)
		if m == null:
			break
		_words(text.substr(at, m.get_start() - at), style, link, out)
		at = m.get_end()
		var all := m.get_string()
		match all[0]:
			"\\":
				out.append([all[1], style, link])
			"`":
				var code := m.get_string("code")
				if code.length() > 2 and code[0] == " " and code[-1] == " ":
					code = code.substr(1, code.length() - 2)
				out.append([code, style + "c", link])
			"!":
				_words(m.get_string("alt"), style, link, out)
			"[":
				_runs(m.get_string("label"), style, m.get_string("to") if link == "" else link, out, deep + 1)
			"<":
				if m.get_string("auto") != "":
					out.append([m.get_string("auto"), style, m.get_string("auto")])
				elif m.get_string("tag").to_lower() == "br":
					out.append(["\n", style, link])
				elif m.get_string("tag").to_lower() == "img":
					var alt := _re("alt=[\"']([^\"']*)").search(all)
					if alt != null:
						_words(alt.get_string(1), style, link, out)
			"*", "_":
				if m.get_start("b1") >= 0 or m.get_start("b2") >= 0:
					_runs(m.get_string("b1") + m.get_string("b2"), style + "b", link, out, deep + 1)
				else:
					_runs(m.get_string("i1") + m.get_string("i2"), style + "i", link, out, deep + 1)
			"~":
				_runs(m.get_string("strike"), style + "s", link, out, deep + 1)
			_:
				out.append([all, style, all if link == "" else link])
	_words(text.substr(at), style, link, out)


static func _words(text: String, style: String, link: String, out: Array) -> void:
	if text == "":
		return
	if text.contains("&"):
		text = text.replace("&nbsp;", "\u00a0").replace("&mdash;", "—").replace("&ndash;", "–").replace("&hellip;", "…").replace("&times;", "×").xml_unescape()
	if text.contains("  \n"):
		text = text.replace("  \n", "\n")
	out.append([text, style, link])


static func web(url: String) -> bool:
	return url.begins_with("https://") and _re("[\\s\\x00-\\x1f\"<>\\\\]").search(url) == null


## What a link does: "web", "anchor", "doc", "app" (a page of the launcher), "page" (a file of the repository, on GitHub),
## or "" (nothing: it is shown as plain words). Everything with a scheme that isn't https is nothing.
static func link_kind(to: String, opts: Dictionary) -> String:
	if web(to):
		return "web"
	if to.begins_with("#"):
		return "anchor" if to.length() > 1 else ""
	if to.begins_with("app:") and opts.has("open_app"):
		return "app"
	if to == "" or to.contains(":") or to.contains("\\") or to.begins_with("/") or to.contains("%"):
		return ""
	if to.get_slice("#", 0).to_lower().get_extension() in ["md", "html"] and opts.has("open_doc") \
			and (not opts.has("has_doc") or bool((opts["has_doc"] as Callable).call(to.get_slice("#", 0)))):
		return "doc"
	return "page" if web(str(opts.get("base_url", "")) + to) else ""
