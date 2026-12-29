extends SceneTree
## The parts that show and collect text: markdown, the guide's documents and their search, the news, the bug report.
##   -s res://tests/reading_test.gd -- --scratch=<dir>   (launcher/tools/check.py gives it one)

const Args := preload("res://scripts/core/args.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const Markdown := preload("res://scripts/ui/markdown.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")
const Docs := preload("res://scripts/core/docs.gd")
const News := preload("res://scripts/core/news.gd")
const Videos := preload("res://scripts/core/videos.gd")
const BugReport := preload("res://scripts/core/bug_report.gd")
const Config := preload("res://scripts/core/config.gd")
const Item := preload("res://scripts/ui/item.gd")


## Stand-ins for the other parts, as launcher/docs/ARCHITECTURE.md describes them.
class App extends RefCounted:
	var config: Object
	var net: Object
	var installs: Object
	var releases: Object
	var catalog: Object
	var factorio: Object
	var addons: Object
	var zenith: Object


class FakeNet extends RefCounted:
	var auto := false
	var offline := false
	var broken := false  # no connection: the kept copy is the answer, as in net.gd _fall_back()
	var web := {}  # url -> text
	var kept := {}
	var asked: Array[String] = []

	func allowed(manual: bool) -> bool:
		return not offline and (manual or auto)

	func kept_body(url: String) -> PackedByteArray:
		return kept[url] if kept.get(url) is PackedByteArray else str(kept.get(url, "")).to_utf8_buffer()

	func fetch(url: String, manual := false, _accept := "", _max := 0) -> Dictionary:
		if not allowed(manual):
			return {"ok": kept.has(url), "code": 0, "body": kept_body(url), "error": "" if kept.has(url) else "offline", "cached": true}
		asked.append(url)
		if broken or not web.has(url):
			var code := 0 if broken else 404
			var error := "no connection" if broken else "the server answered 404"
			return {"ok": kept.has(url), "code": code, "body": kept_body(url), "error": error, "cached": kept.has(url)}
		else:
			kept[url] = web[url]
			return {"ok": true, "code": 200, "body": kept_body(url), "error": "", "cached": false}


class FakeInstalls extends RefCounted:
	var now := {}
	var all: Array = []

	func list() -> Array:
		return all

	func current() -> Dictionary:
		return now


class FakeSource extends RefCounted:
	signal changed
	var items: Array = []
	var problem := ""
	var manual_asked := 0

	func list() -> Array:
		return items

	func news() -> Array:
		return items

	func refresh(manual := false) -> String:
		manual_asked += 1 if manual else 0
		changed.emit()
		return problem


class FakeFactorio extends RefCounted:
	var saves := ""

	func saves_dir() -> String:
		return saves

	func version() -> String:
		return "2.1.25"


class FakeSettings extends RefCounted:
	var values := {}

	func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
		return values.get(section + "/" + key, fallback)


class FakeGame extends RefCounted:
	var last_code := -1


## What main.gd is to a page.
class PageApp extends Control:
	var config: Object
	var net: Object
	var installs: Object
	var releases: Object
	var catalog: Object
	var factorio: Object
	var addons: Object
	var zenith: Object
	var game: Object
	var docs: Object
	var news: Object
	var bug_report: Object
	var said: Array[String] = []

	func toast(text: String, _kind := "") -> void:
		said.append(text)

	func refresh_header(_page: Control) -> void:
		pass


var _passed := 0
var _failed := 0
var _scratch := ""


func _check(ok: bool, what: String, more: Variant = "") -> void:
	if ok:
		_passed += 1
		print("ok    ", what)
	else:
		_failed += 1
		print("FAIL  ", what, "  ", more)


func _initialize() -> void:
	_scratch = Args.value("--scratch=")
	if _scratch == "":
		print("FAIL  give it a folder: -- --scratch=<dir>")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	root.theme = Ui.theme()  # makes the fonts the pages use
	_markdown_text()
	_markdown_links()
	await _markdown_controls()
	await _figure_at_the_edge()
	await _markdown_files()
	await _docs()
	await _news()
	await _videos()
	_redaction()
	_samples()
	_spellings()
	await _all_files()
	await _left_out_files()
	await _bug_report()
	_issue_url()
	await _pages()
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


# --- markdown ------------------------------------------------------------------------------------------------------

func _kinds(md: String) -> String:
	return " ".join(Text.parse(md).map(func(b: Dictionary) -> String: return str(b["t"])))


func _markdown_text() -> void:
	var b := Text.parse("# One\nsome\nwords  \nbroken\n\n## Two ##\n\nUnder\n===\n\nLess\n---\n")
	_check(_kinds("# One\nsome\nwords  \nbroken\n\n## Two ##\n\nUnder\n===\n\nLess\n---\n") == "h p h h h", "headings and paragraphs", b)
	_check(Text.plain(str(b[1]["text"])) == "some words\nbroken", "a paragraph's lines join, two spaces break them", b[1])
	_check(str(b[2]["text"]) == "Two" and int(b[3]["level"]) == 1 and int(b[4]["level"]) == 2, "heading levels", b)
	_check(str(Text.runs("a **b** *c* `d` ~~e~~ __f__ _g_ ***h***")) == str([["a ", "", ""], ["b", "b", ""], [" ", "", ""], ["c", "i", ""],
		[" ", "", ""], ["d", "c", ""], [" ", "", ""], ["e", "s", ""], [" ", "", ""], ["f", "b", ""], [" ", "", ""], ["g", "i", ""],
		[" ", "", ""], ["h", "bi", ""]]), "bold, italic, code, struck out", Text.runs("a **b** *c* `d` ~~e~~ __f__ _g_ ***h***"))
	_check(Text.runs("**a `**` b**")[1][1] == "bc", "code inside bold", Text.runs("**a `**` b**"))
	_check(Text.plain("2 * 3 * 4, snake_case_name, 5*6 and ** alone") == "2 * 3 * 4, snake_case_name, 5*6 and ** alone", "loose marks stay as they are",
		Text.plain("2 * 3 * 4, snake_case_name, 5*6 and ** alone"))
	_check(Text.plain("\\*no\\* &lt;b&gt; &amp; `` ` ``") == "*no* <b> & `", "escaped characters", Text.plain("\\*no\\* &lt;b&gt; &amp; `` ` ``"))
	_check(Text.plain("<name> and <b>x</b><br/>y <kbd>F1</kbd>") == "<name> and x\ny F1", "tags go, <placeholders> stay", Text.plain("<name> and <b>x</b><br/>y <kbd>F1</kbd>"))
	_check(Text.plain("![A belt](x.png) here") == "A belt here", "a picture is its description")
	_check(_kinds("a\n\n---\n\n* * *\n") == "p hr hr", "rules")
	b = Text.parse("- a\n  goes on\n  - b\n    1. c\n- d\n\n  under d\n\nout\n\n3. three\n4. four\n- [x] done\n- [ ] open\n")
	_check(b.map(func(x: Dictionary) -> int: return int(x["indent"])) == [0, 1, 2, 0, 1, 0, 0, 0, 0, 0], "nested lists", b)
	_check(str(b[0]["text"]) == "a goes on" and str(b[6]["bullet"]) == "3." and str(b[8]["bullet"]) == "☑" and str(b[9]["bullet"]) == "☐", "list marks", b)
	b = Text.parse("```lua\n# not a heading\n  <!-- dev -->\n[b]x[/b]\n```\nafter")
	_check(b.size() == 2 and str(b[0]["text"]) == "# not a heading\n  <!-- dev -->\n[b]x[/b]", "a code block as it is", b)
	_check(_kinds("```\nnever closed\n") == "code", "a code block without its end")
	b = Text.parse("```mermaid\nflowchart LR\n```\n")
	_check(str(b[0]["t"]) == "note" and str(b[0]["text"]).contains("GitHub"), "a diagram is a line about it", b)
	b = Text.parse("| A | B |\n|:-:|--:|\n| `a\\|b` | [x](y) |\n| only one |\n\nafter")
	_check(b.size() == 2 and (b[0]["rows"] as Array).size() == 3 and str(b[0]["rows"][1][0]) == "`a|b`" and b[0]["align"] == [1, 2]
		and str(b[0]["rows"][2][1]) == "", "a table, a bar in a cell, a short row", b)
	b = Text.parse("> [!WARNING]\n> careful\n> - one\n\nafter")
	_check(str(b[0]["t"]) == "quote" and str(b[0]["blocks"][0]["text"]).contains("Warning") and str(b[0]["blocks"][1]["t"]) == "li", "a quote with a list in it", b)
	var cut := Text.clean("a <!-- c --> b\n<!-- dev -->\nsecret\n<!-- /dev -->\nc <!-- dev -->hidden<!-- /dev -->d\n<!-- over\nlines -->\ne `<!-- dev -->` f\n")
	_check(cut == "a  b\nc d\ne `<!-- dev -->` f\n", "comments and development parts go", cut.c_escape())
	b = Text.parse("## Zenith's own add-ons\n## Settings (all)\n## Settings (all)\n## `F5` & more\n")
	_check(b.map(func(x: Dictionary) -> String: return str(x["anchor"])) == ["zeniths-own-add-ons", "settings-all", "settings-all-1", "f5--more"], "headings' names as GitHub makes them", b)
	var took := 1 << 30
	for attempt in 3:  # as in _markdown_files()
		var at := Time.get_ticks_msec()
		Text.plain("**a " + "`x` ".repeat(3000))
		Text.plain("[".repeat(3000) + "*".repeat(3000) + "_a ".repeat(2000))
		took = mini(took, Time.get_ticks_msec() - at)
		if took < 3000:
			break
	_check(took < 3000, "unfinished marks don't take forever", "%d ms" % took)


func _markdown_links() -> void:
	var docs := {"open_doc": func(_p: String, _a: String) -> void: pass, "has_doc": func(p: String) -> bool: return p == "ADDONS.md",
		"base_url": "https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/"}
	for c: Array in [["https://a.b/c?d=1#e", "web"], ["http://a.b", ""], ["#x", "anchor"], ["ADDONS.md#x", "doc"], ["OTHER.md", "page"],
			["../LICENSE", "page"], ["javascript:alert(1)", ""], ["file:///C:/x.exe", ""], ["FILE:///etc", ""], ["C:/x.exe", ""], ["\\\\host\\x", ""],
			["//host/x", ""], ["steam://run/1", ""], ["https://a.b\\c", ""], ["https://a.b/\"x", ""], ["", ""], ["mailto:a@b", ""]]:
		_check(Text.link_kind(str(c[0]), docs) == str(c[1]), "link %s: %s" % [str(c[0]), str(c[1]) if str(c[1]) != "" else "nothing"], Text.link_kind(str(c[0]), docs))
	var r := Text.runs("see [the **bold** `code`](ADDONS.md#x \"title\"), https://a.b/c). <https://d.e> [a](b_(c))")
	_check(r[1] == ["the ", "", "ADDONS.md#x"] and r[2] == ["bold", "b", "ADDONS.md#x"] and r[4] == ["code", "c", "ADDONS.md#x"], "a link's words keep their style", r)
	_check(r.has(["https://a.b/c", "", "https://a.b/c"]) and r.has(["https://d.e", "", "https://d.e"]) and r.has(["a", "", "b_(c)"]), "bare and bracketed addresses", r)
	_check(Text.runs("[![logo](a.png)](https://x.y)") == [["logo", "", "https://x.y"]], "a picture that is a link", Text.runs("[![logo](a.png)](https://x.y)"))


func _labels(under: Node) -> Array:
	var out: Array = []
	for c in under.find_children("*", "RichTextLabel", true, false):
		out.append(c)
	return out


## Higher where it is wider, as the guide's figures. It gives up before Godot would.
class Figure extends Control:
	var turns := 0

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and turns < 200:
			turns += 1
			custom_minimum_size.y = floorf(size.x * 0.5)


## A page that would fit without a scroll bar's room and not with it, or the other way round, comes to rest.
func _figure_at_the_edge() -> void:
	var most := 0
	for high in range(180, 206):
		var made := Markdown.reader()
		var figure := Figure.new()
		(made[1] as Control).add_child(figure)
		root.add_child(made[0])
		(made[0] as Control).size = Vector2(400, high)
		await _frames(3)
		most = maxi(most, figure.turns)
		(made[0] as Node).queue_free()
	_check(most < 20, "a page with a figure, about as high as its window, is laid out once and not without end", most)


func _markdown_controls() -> void:
	var opened: Array[String] = []
	var docs: Array = []
	var box := Markdown.reader()
	var scroll: ScrollContainer = box[0]
	scroll.size = Vector2(500, 300)
	root.add_child(scroll)
	var md := "# Top\n[b]not bold[/b] [url=https://evil]x[/url] [img]res://a.png[/img]\n\n[bad](javascript:x) [good](https://a.b) [doc](ADDONS.md#h) [down](#far)\n\n" \
		+ "word word word\n\n".repeat(200) + "## Far\n\nlast\n\n" + "after\n\n".repeat(40) + "| a | b |\n|---|---|\n| " + "long words ".repeat(60) + "| x |\n"
	var view: Control = Markdown.render(md, {"open_url": func(u: String) -> void: opened.append(u), "open_doc": func(p: String, a: String) -> void: docs.append([p, a])})
	(box[1] as Control).add_child(view)
	_check(bool(view.call("scroll_to", "far")) and not bool(view.call("scroll_to", "nowhere")), "scroll_to knows the headings")
	var frames := 0
	while not bool(view.get("done")) and frames < 600:
		await process_frame
		frames += 1
	_check(bool(view.get("done")), "it is built over frames", frames)
	var labels := _labels(view)
	var second: RichTextLabel = labels[1]
	_check(second.get_parsed_text() == "[b]not bold[/b] [url=https://evil]x[/url] [img]res://a.png[/img]", "square brackets stay text", second.get_parsed_text())
	for n in 8:
		await process_frame
	_check(scroll.scroll_vertical > 1000, "a link to a heading scrolls there", scroll.scroll_vertical)
	_check((box[1] as Control).size.x <= 500.0, "a long table row stays inside the page", (box[1] as Control).size)
	var links: RichTextLabel = labels[2]
	for to: String in ["javascript:x", "file:///C:/x.exe", "https://a.b", "ADDONS.md#h"]:
		links.meta_clicked.emit(to)
	_check(opened.size() == 1 and opened[0] == "https://a.b", "only the web link was opened", opened)
	_check(docs == [["ADDONS.md", "h"]], "another document is asked of the page", docs)
	_check(links.selection_enabled, "text can be selected")
	scroll.queue_free()


## Every document the launcher shows, from this checkout: nothing stops them, and building them never holds a frame long.
func _markdown_files() -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var files: Array[String] = []
	for f in DirAccess.get_files_at(repo.path_join("docs/release-notes")):
		files.append("docs/release-notes/" + f)
	_check(files.size() > 5, "there are release notes to try", files)
	files.append_array(["docs/USER-GUIDE.md", "docs/ADDONS.md", "docs/RUNNING.md", "docs/MODELLERS.md", "docs/MODEL-PACK-STANDARD.md",
		"docs/MODEL-PACK-ENTITIES.md", "docs/TROUBLESHOOTING.md",
		"docs/PACK-ANIMATIONS.md", "docs/ROADMAP.md", "MODDING.md", "CONTRIBUTING.md", "CREDITS.md", "LICENSING.md", "launcher/docs/USER-GUIDE.md"])
	for f in files:
		if not FileAccess.file_exists(repo.path_join(f)):
			_check(false, "%s is there" % f)
			continue
		var md := FileAccess.get_file_as_string(repo.path_join(f))
		# A computer with other work to do holds one try up, a slow page every one of them.
		for attempt in 3:
			var made := Markdown.reader()
			var scroll: ScrollContainer = made[0]
			scroll.size = Vector2(700, 600)
			root.add_child(scroll)
			var at := Time.get_ticks_usec()
			var view: Control = Markdown.render(md, {})
			(made[1] as Control).add_child(view)
			var first := Time.get_ticks_usec() - at
			var worst := 0
			var frames := 0
			while not bool(view.get("done")) and frames < 3000:
				at = Time.get_ticks_usec()
				await process_frame
				worst = maxi(worst, Time.get_ticks_usec() - at)
				frames += 1
			var quick := first < 400000 and worst < 400000
			if quick or attempt == 2:
				var all := "\n".join(_labels(view).map(func(l: RichTextLabel) -> String: return l.get_parsed_text()))
				_check(bool(view.get("done")) and all.length() > 100 and all.count("<!--") == md.count("`<!--"), "%s (%d KB, starts in %d ms, longest frame %d ms, %d frames)"
					% [f, md.length() / 1024, first / 1000, worst / 1000, frames], all.length())
				_check(quick, "%s doesn't hold the window up" % f.get_file(), [first, worst])
			scroll.queue_free()
			if quick:
				break


# --- the guide -----------------------------------------------------------------------------------------------------

func _docs() -> void:
	var app := App.new()
	var net := FakeNet.new()
	var installs := FakeInstalls.new()
	app.net = net
	app.installs = installs
	var docs := Docs.new()
	docs.setup(app)
	var ids: Array = docs.list().map(func(d: Dictionary) -> String: return str(d["id"]))
	_check(ids.has("launcher") and ids.has("play") and ids.has("problems") and ids.has("addons") and ids.has("writing-addons") and ids.has("pack-standard"), "the guide's documents", ids)
	var raw := "https://raw.githubusercontent.com/Zenith-3D-Team/Zenith/"

	var r: Dictionary = await docs.text("launcher")
	_check(bool(r["ok"]) and str(r["source"]) == "launcher" and str(r["text"]).begins_with("# "), "the launcher's own guide is in it", r["error"])
	r = await docs.text("writing-addons")
	_check(not bool(r["ok"]) and str(r["error"]) == "offline" and net.asked.is_empty(), "nothing is asked without the player", r)
	net.web[raw + "main/docs/ADDONS.md"] = "# Add-ons\nfrom main"
	r = await docs.text("writing-addons", true)
	_check(str(r["text"]).contains("from main") and str(r["source"]) == "web", "with no version installed it is main's", r)
	installs.now = {"dir": _scratch.path_join("install"), "version": "0.3.3"}
	net.kept.clear()
	net.asked.clear()
	net.web[raw + "v0.3.3/docs/ADDONS.md"] = "# Add-ons\nfrom the tag"
	r = await docs.text("writing-addons", true)
	_check(str(r["text"]).contains("from the tag"), "an installed version's documents are its tag's", r)
	r = await docs.text("writing-addons")
	_check(str(r["source"]) == "kept" and net.asked.size() == 1, "a kept one isn't asked for again", [r, net.asked])
	_write(_scratch.path_join("install/ADDONS.md"), "# Add-ons\nfrom the folder\n\n## Safe mode\nHold **Shift** while it starts.\n\n| Key | Does |\n|---|---|\n| F9 | reloads |\n")
	r = await docs.text("writing-addons")
	_check(str(r["source"]) == "install" and str(r["text"]).contains("from the folder"), "the version's own folder comes first", r)
	net.web[raw + "main/docs/ROADMAP.md"] = "# Roadmap\nonly on main"
	r = await docs.text("roadmap", true)
	_check(str(r["text"]).contains("only on main"), "a document the tag hasn't is main's", r)
	installs.now = {}
	r = await docs.text("roadmap", true)
	_check(str(r["source"]) == "web", "main's document is asked for again", r)
	net.broken = true
	r = await docs.text("roadmap", true)
	_check(bool(r["ok"]) and str(r["source"]) == "kept", "without a connection it is the kept copy, and says so", r)
	installs.now = {"dir": _scratch.path_join("install"), "version": "0.3.3"}
	net.broken = false
	net.offline = true
	r = await docs.text("credits", true)
	_check(not bool(r["ok"]) and str(r["error"]) == "offline", "offline says so", r)
	r = await docs.text("nothing")
	_check(not bool(r["ok"]), "no such document")

	_check(docs.resolve("modellers", "ADDONS.md") == "writing-addons" and docs.resolve("modellers", "../LICENSING.md") == "licensing"
		and docs.resolve("credits", "docs/USER-GUIDE.md") == "play" and docs.resolve("writing-addons", "TROUBLESHOOTING.md") == "problems" and docs.resolve("launcher", "../../docs/USER-GUIDE.md#play-with-friends") == "multiplayer" and docs.resolve("modellers", "SWITCHES.md") == "" and docs.resolve("modellers", "MODEL-PACK-ENTITIES.md") == "pack-entities", "links between documents")
	for id: String in ["launcher", "launcher-privacy"]:  # these are in the app itself: a press leads to a page of it, or to the web
		var got: Dictionary = await docs.text(id)
		var dead: Array = []
		var out: Array = []  # to a file of Zenith's in the browser: tools/check.py for_app() makes these links to pages here
		for m in RegEx.create_from_string("\\]\\(([^)#]+)").search_all(str(got["text"])):
			if not m.get_string(1).begins_with("https://") and docs.resolve(id, m.get_string(1)) == "":
				dead.append(m.get_string(1))
			if m.get_string(1).begins_with("https://github.com/Zenith-3D-Team/Zenith/") or m.get_string(1).begins_with("https://raw.githubusercontent.com/Zenith-3D-Team/Zenith/"):
				out.append(m.get_string(1))
		_check(bool(got["ok"]) and dead.is_empty(), "every link in %s leads somewhere" % id, dead)
		_check(out.is_empty(), "and to Zenith's documents as pages here, not in the browser", out)
	_check(docs.url("writing-addons") == "https://github.com/Zenith-3D-Team/Zenith/blob/v0.3.3/docs/ADDONS.md", "its page on GitHub", docs.url("writing-addons"))
	_check(docs.url("launcher") == "https://github.com/Zenith-3D-Team/Zenith-Launcher/blob/main/launcher/docs/USER-GUIDE.md", "the launcher's own is in its own repository", docs.url("launcher"))

	var found := docs.search("shift starts")
	found = found.filter(func(f: Dictionary) -> bool: return str(f["id"]) == "writing-addons")
	_check(found.size() >= 1 and str(found[0]["heading"]) == "Safe mode" and str(found[0]["anchor"]) == "safe-mode"
		and str(found[0]["excerpt"]).contains("Shift") and int(found[0]["line"]) > 0, "search finds the part with every word", found)
	found = docs.search("SAFE mode")
	_check(not found.is_empty() and str(found[0]["heading"]) == "Safe mode", "headings come first, in any case", found)
	_guide_pages(docs, installs)
	_check(docs.search("reloads").size() >= 1 and docs.search("zzqx").is_empty() and docs.search("  ").is_empty(), "words in tables; nothing for nothing")
	var at := Time.get_ticks_msec()
	docs.search("the")
	_check(Time.get_ticks_msec() - at < 500, "a second search is quick", Time.get_ticks_msec() - at)


## Zenith's pages: they are in the app, and fit the version the player has.
func _guide_pages(docs: Docs, installs: FakeInstalls) -> void:
	var had: Dictionary = installs.now
	var page := docs.page("belt-v2")
	_check(str(page.get("title")) == "Belts" and docs.page("credits").is_empty() and docs.url("belt-v2") == "", "a page of Zenith's is in the launcher, and a document is none", page.keys())
	var words := func(of: Dictionary) -> String: return "\n".join(docs._flat(of).map(func(b: Dictionary) -> String: return Text.plain(b["text"]) if b.has("text") else str(b.get("rows", ""))))
	var before: String = words.call(page)
	if FileAccess.get_file_as_string("res://data/guide/belt-v2.json").contains('"n"]'):
		_check(before.contains("known fault of 0.3.3") and before.contains('["0.3.4", "n"]') and str(page["note"]) == "Describes Zenith 0.3.3, the version you have.", "what a later version brings is marked", page["note"])
	else:  # the pages of a release: its marks are taken out, and they are for that version only
		_check(not before.contains("known fault of 0.3.3") and str(page["note"]).begins_with("Describes Zenith 0.3.4. You have 0.3.3"), "a page for a newer version says so", page["note"])
	installs.now = {}
	var none: String = words.call(docs.page("belt-v2"))
	_check(not none.contains("known fault of 0.3.3") and not none.contains('"n"]') and str(docs.page("belt-v2")["note"]) == "Describes Zenith 0.3.4.", "with none installed a page is for the newest version", docs.page("belt-v2")["note"])
	installs.now = {"dir": "x", "version": "0.3.4"}
	var after: String = words.call(docs.page("belt-v2"))
	_check(not after.contains("known fault of 0.3.3") and not after.contains('"n"]') and str(docs.page("belt-v2")["note"]) == "Describes Zenith 0.3.4, the version you have.", "with that version the mark and what it ended are gone", docs.page("belt-v2")["note"])
	_check(Docs._now(["Look. ", ["Old.", "", "", "0.3.4"], " ", ["0.3.4", "n"], " New."], "0.3.4") == ["Look. ", "New."] and Docs._now([["0.3.4", "n"], " New."], "0.3.4") == ["New."],
		"and leave no gap", Docs._now(["Look. ", ["Old.", "", "", "0.3.4"], " ", ["0.3.4", "n"], " New."], "0.3.4"))
	_check(Docs._about_version("0.3.3", "0.3.4", "0.3.9").contains("may be missing") and Docs._about_version("0.3.3", "0.3.4", "0.3.2").contains("may be different"), "a page says when it isn't for the version one has")
	var joined := Markdown.Words.whole("godot --path x -- --a=b|c, /f3d-status a/b -s")
	var j := Markdown.Words.JOIN
	_check(joined.count(j) == 4 and joined.contains("--" + j + "path") and joined.contains("/" + j + "f3d") and joined.contains("-" + j + "s") and joined.contains(" -- ")
		and joined.contains("a/b"), "a line of code isn't broken inside a switch or a command", joined)
	installs.now = {"dir": "x", "version": "0.3.3"}
	_check(docs.resolve("settings", "belt-v2.html") == "belt-v2" and docs.resolve("belt-v2", "nothing.html") == "" and docs.resolve("launcher", "../../docs/systems/settings.html") == "settings", "links between pages")
	var found := docs.search("rewind window")
	_check(not found.is_empty() and str(found[0]["id"]) == "belt-v2" and str(found[0]["anchor"]) != "", "the search looks into folded parts", found)
	found = docs.search("belts")
	_check(str(found[0]["id"]) == "belt-v2" and str(found[0]["heading"]) == "", "the page with that name comes first", found[0])
	found = docs.search("view distance")
	_check(found.slice(0, 8).all(func(f: Dictionary) -> bool: return not str(f["id"]) in ["running", "protocol", "bridge"]), "a player's pages come before the developers'", found.slice(0, 8))
	for f: Dictionary in found:
		if str(f["excerpt"]).begins_with("… "):
			var line := str(f["excerpt"]).trim_prefix("… ").left(24)
			var whole: bool = docs._sections("", str(f["id"])).any(func(s: Dictionary) -> bool: return (" " + " ".join(s["lines"])).contains(" " + line)) if not docs.page(str(f["id"])).is_empty() else true
			_check(whole, "an excerpt begins with a word", f["excerpt"])
	found = docs.search("Where are my worlds?")
	_check(not found.is_empty() and str(found[0]["id"]) == "launcher", "a question finds what it is about", found.slice(0, 3))
	for q: Array in [["How do I play my Factorio save?", ["play"]], ["Why is it slow?", ["rendering", "play"]], ["lag", ["rendering", "play"]], ["How do my friends join?", ["multiplayer", "launcher"]],
			["How do I change the keys?", ["play", "ui"]], ["no sound", ["sounds"]], ["How do I update Zenith?", ["launcher"]], ["turn off blood", ["combat"]],
			["my belts look weird", ["belt-v2"]], ["how do I use my mods", ["frontend"]], ["zoom out further", ["camera"]], ["turn off weather", ["lighting"]], ["game crashes", ["play"]], ["multiplayer not working", ["multiplayer"]], ["black screen", ["play", "startup"]]]:
		found = docs.search(str(q[0]))
		_check(not found.is_empty() and str(found[0]["id"]) in (q[1] as Array), "\"%s\" leads to %s" % [q[0], q[1][0]], found.slice(0, 2))
	_check(Text.marked("Belt and belts", PackedStringArray(["belt"])) == [["Belt", true], [" and ", false], ["belt", true], ["s", false]], "found words are marked in any case", Text.marked("Belt and belts", PackedStringArray(["belt"])))
	_check(docs.search("ctrl f9").any(func(f: Dictionary) -> bool: return str(f["id"]) == "settings"), "and finds keys")
	_check(Text.link_kind("app:settings", {}) == "" and Text.link_kind("app:settings", {"open_app": func(_w: String) -> void: pass}) == "app", "only a page of Zenith's leads into the launcher")
	installs.now = had


# --- the news ------------------------------------------------------------------------------------------------------

func _news() -> void:
	var app := App.new()
	app.config = Config.new(_scratch.path_join("news.cfg"))
	var alone := News.new()
	alone.setup(app)
	_check(alone.items().is_empty() and alone.unread() == 0 and await alone.refresh() == "", "no parts, no news, no error")
	var releases := FakeSource.new()
	var catalog := FakeSource.new()
	app.releases = releases
	app.catalog = catalog
	releases.items = [{"version": "0.3.2", "title": "", "notes": "old", "published": 1000, "url": "https://r/2"},
		{"version": "0.3.3", "title": "Zenith 0.3.3", "notes": "new", "published": 3000, "url": "https://r/3"}]
	catalog.items = [{"id": "001-hello", "title": "Hello", "body": "words", "published": 2000, "date": "1970-01-01"}]
	var news := News.new()
	news.setup(app)
	var told: Array = [0]
	news.changed.connect(func() -> void: told[0] += 1)
	var items := news.items()
	_check(items.map(func(i: Dictionary) -> String: return str(i["id"])) == ["release-0.3.3", "news-001-hello", "release-0.3.2"], "merged, newest first", items)
	_check(str(items[2]["title"]) == "Zenith 0.3.2" and str(items[1]["kind"]) == "news" and str(items[0]["body"]) == "new" and str(items[0]["version"]) == "0.3.3", "each with its fields", items)
	_check(news.unread() == 1, "at first only the newest is unread", news.unread())
	news.mark_seen()
	_check(news.unread() == 0 and int(told[0]) == 1, "seen", [news.unread(), told])
	catalog.items.append({"id": "002", "title": "Later", "body": "", "published": 4000})
	catalog.items.append({"id": "003", "title": "As text", "body": "", "published": "1970-01-01T02:00:00Z"})
	_check(news.unread() == 2 and int(news.items()[0]["published"]) == 7200, "new ones are unread", news.items())
	_check((Config.new(_scratch.path_join("news.cfg"))).get_value("news", "seen") == "3000", "it is kept in the settings")
	releases.problem = "It didn't work."
	_check(await news.refresh(true) == "It didn't work." and releases.manual_asked == 1 and catalog.manual_asked == 1 and int(told[0]) > 1, "refresh asks both and tells what went wrong", told)


## A feed as YouTube writes it, of [id, title, published, description].
static func _feed(videos: Array) -> String:
	var out := '<?xml version="1.0" encoding="UTF-8"?>\n<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/">\n <title>Zenith</title><published>2026-10-31T20:20:01+00:00</published>\n'
	for v: Array in videos:
		out += ' <entry>\n  <id>yt:video:%s</id>\n  <yt:videoId>%s</yt:videoId>\n  <title>%s</title>\n  <author><name>N</name></author>\n  <published>%s</published>\n' % [v[0], v[0], v[1], v[2]] \
			+ '  <media:group><media:title>other</media:title><media:thumbnail url="https://elsewhere.example/x.jpg"/><media:description>%s</media:description></media:group>\n </entry>\n' % v[3]
	return out + "</feed>"


## The feed is out, and oEmbed names the playlist's newest video.
func _newest_without_feed(videos: Object, net: FakeNet) -> void:
	var playlist := Videos.NAMES + ("https://www.youtube.com/playlist?list=" + Videos.PLAYLIST).uri_encode()
	var before: Array = videos.call("list")
	net.web[Videos.FEED] = "<html>503</html>"
	net.web[playlist] = '{"title": "Zenith", "thumbnail_url": "https://i.ytimg.com/vi/%s/hqdefault.jpg"}' % before[0]["id"]
	videos.set("_asked", 0)
	_check(bool(videos.call("is_old")), "a list from long ago may miss videos")
	_check(await videos.call("refresh", true) == "" and videos.call("list") == before and not bool(videos.call("is_old")), "the newest one is here already: nothing is missing, and nothing is said")
	net.web[playlist] = '{"thumbnail_url": "https://i.ytimg.com/vi/eeeeeeeeeee/hqdefault.jpg"}'
	_check(await videos.call("refresh", true) != "" and (videos.call("list") as Array).size() == 3, "one nobody can name isn't added")
	net.web[Videos.NAMES + "https://www.youtube.com/watch?v=eeeeeeeeeee".uri_encode()] = '{"title": "The  newest"}'
	_check(await videos.call("refresh", true) == "", "a new one is asked for by its id")
	var list: Array = videos.call("list")
	_check(list.size() == 4 and str(list[0]["title"]) == "The newest" and str(list[0]["id"]) == "eeeeeeeeeee" and absi(int(list[0]["published"]) - int(Time.get_unix_time_from_system())) < 60, "and is the first of the list", list)
	for bad: String in ["https://elsewhere.example/vi/fffffffffff/x.jpg", "https://i.ytimg.com/vi/../../x/hqdefault.jpg", ""]:
		net.web[playlist] = JSON.stringify({"thumbnail_url": bad})
		_check(await videos.call("refresh", true) != "" and (videos.call("list") as Array).size() == 4, "%s names no video" % JSON.stringify(bad))
	videos.set("_list", before)
	net.web.erase(playlist)


func _videos() -> void:
	DirAccess.remove_absolute(Videos._file())
	var app := PageApp.new()
	root.add_child(app)
	app.config = Config.new(_scratch.path_join("videos.cfg"))
	var net := FakeNet.new()
	app.net = net
	var news := News.new()
	news.setup(app)
	_check(news.videos == null and news.items().is_empty(), "the videos aren't even loaded before News is opened")
	var videos: Object = news.open_videos()
	var shipped: Array = videos.call("list")
	_check(shipped.size() >= 12 and shipped.all(func(v: Dictionary) -> bool: return not Videos.clean(v).is_empty() and int(v["published"]) > 1_700_000_000 and str(v["title"]) != ""), "the launcher comes with the playlist's videos", shipped.size())
	_check(news.items().size() == shipped.size() and str(news.items()[0]["kind"]) == "video" and str(news.items()[0]["url"]).begins_with("https://www.youtube.com/watch?v="), "they are in the news")
	_check(await videos.call("refresh", false) == "offline" and net.asked.is_empty(), "nothing is asked unless the player allowed it")

	var told: Array = [0]
	news.changed.connect(func() -> void: told[0] += 1)
	var feed := _feed([["aaaaaaaaaaa", "Old &amp; good", "2026-11-01T00:00:00+00:00", "one\ntwo https://github.com/x"], ["bbbbbbbbbbb", "New  &lt;b&gt;one", "2026-12-01T00:00:00+00:00", ""],
		["bbbbbbbbbbb", "Twice", "2026-12-01T00:00:00+00:00", ""], ["../../../etc", "Bad", "2026-12-02T00:00:00+00:00", ""], ["ddddddddddd\n", "Bad", "2026-12-02T00:00:00+00:00", ""], ["ccccccccccc", "", "yesterday", ""]])
	net.web[Videos.FEED] = feed
	_check(await videos.call("refresh", true) == "" and int(told[0]) == 1, "the playlist is asked for", told)
	var list: Array = videos.call("list")
	_check(list.map(func(v: Dictionary) -> String: return str(v["id"])) == ["bbbbbbbbbbb", "aaaaaaaaaaa", "ccccccccccc"], "newest first, each once, and only what is a video", list)
	_check(str(list[1]["title"]) == "Old & good" and str(list[0]["title"]) == "New <b>one" and int(list[1]["published"]) == 1793491200 and str(list[1]["about"]).begins_with("one\ntwo"), "with title, day and words", list)
	_check(str(list[2]["title"]) == "A video" and int(list[2]["published"]) == 0, "one without a title or a day is still one", list[2])
	net.auto = true
	_check(await videos.call("refresh", false) == "" and net.asked.size() == 1, "opening News again soon asks nobody", net.asked)
	var again := News.new()
	again.setup(app)
	_check((again.open_videos().call("list") as Array).size() == 3, "the list is kept for the next start")

	var bodies := {"nothing": "", "a web page": "<!DOCTYPE html><html><body><p>503</p></body></html>", "half a feed": feed.left(300), "no XML": "{}<<<>&&", "entities": '<!DOCTYPE a [<!ENTITY x "xxxxxxxxxx">]><feed><entry><yt:videoId>&x;</yt:videoId></entry></feed>'}
	for what: String in bodies:
		net.web[Videos.FEED] = bodies[what]
		_check(await videos.call("refresh", true) != "" and (videos.call("list") as Array).size() == 3, "%s instead of the feed: the list stays" % what)
	net.asked.clear()
	videos.set("_asked", 0)
	_check(await videos.call("refresh", false) != "" and net.asked.is_empty(), "after a failure nobody is asked again at once", net.asked)
	net.broken = true
	_check(await videos.call("refresh", true) == "no connection" and (videos.call("list") as Array).size() == 3, "no connection: the list stays")
	net.broken = false
	await _newest_without_feed(videos, net)
	var many: Array = []
	for i in Videos.FEED_HOLDS:
		many.append(["video%06d" % i, "V", "2026-12-%02dT00:00:00+00:00" % (i + 2), ""])
	net.web[Videos.FEED] = _feed(many)
	_check(await videos.call("refresh", true) == "" and (videos.call("list") as Array).size() == Videos.FEED_HOLDS + 3, "a full feed keeps the older ones it no longer names")
	net.web[Videos.FEED] = feed
	_check(await videos.call("refresh", true) == "" and (videos.call("list") as Array).size() == 3, "a short one is the whole playlist: a video taken out goes")

	var image := Image.create_empty(480, 360, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	image.fill_rect(Rect2i(0, 0, 480, 45), Color.BLACK)
	image.fill_rect(Rect2i(0, 315, 480, 45), Color.BLACK)
	net.asked.clear()
	net.web[Videos.PICTURE % "aaaaaaaaaaa"] = image.save_jpg_to_buffer(0.9)
	net.web[Videos.PICTURE % "bbbbbbbbbbb"] = image.save_png_to_buffer()
	var blank: Texture2D = videos.call("picture_now", "aaaaaaaaaaa")
	_check(blank.get_width() == 480 and blank.get_height() == 270, "a picture that isn't here has its place kept")
	_check(await videos.call("load_picture", "aaaaaaaaaaa", true) and videos.call("picture_now", "aaaaaaaaaaa") != blank, "a picture comes")
	var made: Image = Videos.decode(image.save_jpg_to_buffer(0.9))
	_check(made.get_size() == Videos.SHAPE and made.get_pixel(240, 4).r > 0.8 and made.get_pixel(240, 265).r > 0.8, "without YouTube's black bars", [made.get_size(), made.get_pixel(240, 4)])
	_check(not await videos.call("load_picture", "bbbbbbbbbbb", true) and not await videos.call("load_picture", "ccccccccccc", true), "no JPEG or none at all: none is shown")
	var before := net.asked.size()
	_check(not await videos.call("load_picture", "ccccccccccc", true) and net.asked.size() == before, "one that couldn't be had isn't asked for with every click")
	_check(net.asked.all(func(u: String) -> bool: return u.begins_with("https://i.ytimg.com/vi/")), "only YouTube's picture host is asked", net.asked)
	app.queue_free()


# --- the bug report ------------------------------------------------------------------------------------------------

## Made up names, put together here so no whole path stands in this file (tools/release/leak_scan.py).
const USER := "Jo.Q"
const HOME := "C:/" + "Users/" + USER


func _report(who := {}) -> BugReport:
	var app := App.new()
	app.zenith = FakeSettings.new()
	var installs := FakeInstalls.new()
	installs.now = {"dir": _scratch.path_join("install"), "version": "0.3.3"}
	app.installs = installs
	app.factorio = FakeFactorio.new()
	var addons := FakeSource.new()
	addons.items = [{"id": "cinematic-camera", "name": "Cinematic camera", "on": true}, {"id": "tooltips", "name": "Tooltips", "on": false}]
	app.addons = addons
	var b := BugReport.new()
	b.setup(app)
	b.zenith_logs = _scratch.path_join("zenith/logs")
	b.server_dir = _scratch.path_join("zenith/server-data")
	b.factorio_dir = _scratch.path_join("factorio")
	b.launcher_logs = _scratch.path_join("launcher-logs")
	b.out_dir = _scratch.path_join("bug reports")
	b.who = who if not who.is_empty() else {"home": HOME.replace("/", "\\"), "user": USER, "pc": "JOS-DESKTOP"}
	return b


func _redaction() -> void:
	var b := _report()
	for form: String in [HOME, HOME.to_lower(), HOME.to_upper(), HOME.replace("/", "\\"), HOME.replace("/", "\\\\"), HOME.replace("/", "//")]:
		var out := b.redact("(%s/AppData/x) \"%s\" end" % [form, form])
		_check(out == "(%USERPROFILE%/AppData/x) \"%USERPROFILE%\" end", "the user's folder as %s" % form.replace(USER, "...").replace(USER.to_lower(), "...").replace(USER.to_upper(), "..."), out)
	var others := b.redact("D:\\" + "Users\\someone\\a, C:/" + "Users/JOQ~1/b, /c/" + "Users/Other/c, /home/other/d, \\\\wsl$\\home\\x\\e")
	_check(others == "%USERPROFILE%\\a, %USERPROFILE%/b, /c/" + "Users/<user>/c, /home/<user>/d, \\\\wsl$\\home\\<user>\\e", "anybody's folder", others)
	var names := b.redact("jo.q joined; Host JOS-DESKTOP, jos-desktop.local; joxq and Jo.Queen stay")
	_check(names == "<user> joined; Host <pc>, <pc>.local; joxq and Jo.Queen stay", "the names by themselves", names)
	_check(_report({"home": "/home/player", "user": "player", "pc": ""}).redact("player 1 in /home/player/x") == "player 1 in /home/<user>/x", "a user name that is a common word stays in sentences",
		_report({"home": "/home/player", "user": "player", "pc": ""}).redact("player 1 in /home/player/x"))
	var secret := "hunter" + "2x9"
	for line: String in ["--rcon-password %s --next", "\"--rcon-password\" \"%s\" \"--next\"", "--rcon-password=%s --next", "'--rcon-password' '%s' --next", "{\"game_password\": \"%s\", \"next\": 1}", "token=%s next"]:
		var out := b.redact(line % secret)
		_check(not out.contains(secret) and out.contains("<removed>") and out.contains("next"), "password in: " + line % "...", out)
	_write(_scratch.path_join("zenith/server-data/rcon-password.txt"), "s3cretword\n")
	_check(b.redact("auth s3cretword ok") == "auth <removed> ok", "the server's own password anywhere", b.redact("auth s3cretword ok"))
	_check(b.redact("server-data/rcon-password.txt is there") == "server-data/rcon-password.txt is there", "the file's name isn't a password")
	_addresses(b)
	var net := b.redact("peer 81.2.69.142:34197, 127.0.0.1:34200, 192.168.1.5:34197, driver 32.0.15.9636, version 2.1.25")
	_check(net == "peer <address>:34197, 127.0.0.1:34200, 192.168.1.5:34197, driver 32.0.15.9636, version 2.1.25", "other players' addresses", net)


## Made up, as everything here.
const NOW := "k3v9x2m7q1" + "w8r4t6"  # the server's password now
const BEFORE := "p5n8b1z4c7" + "h2j9d3"  # and the one an older log has


## A report of its own, with nothing but these logs: [[path under its folder, text]].
func _logs_of(dir: String, logs: Array, password := "") -> BugReport:
	var b := _report({"home": HOME.replace("/", "\\"), "user": "Jo.Quill", "pc": "QUILL-TOWER"})
	var base := _scratch.path_join(dir)
	b.zenith_logs = base.path_join("zenith")
	b.server_dir = base.path_join("server")
	b.factorio_dir = base.path_join("factorio")
	b.launcher_logs = base.path_join("launcher")
	b.out_dir = base.path_join("out")
	for f: Array in logs:
		_write(base.path_join(str(f[0])), str(f[1]))
	if password != "":
		_write(b.server_dir.path_join("rcon-password.txt"), password + "\r\n")
	b.files()  # it now knows which logs there are
	return b


func _cleaned(b: BugReport, text: String) -> String:
	return str(b.text_of({"text": text}))


func _unpacked(path: String) -> Dictionary:
	var out := {}
	var zip := ZIPReader.new()
	if path == "" or zip.open(path) != OK:
		return out
	for f in zip.get_files():
		if not f.ends_with("/"):
			out[f] = zip.read_file(f).get_string_from_utf8()
	zip.close()
	return out


## The lines that the game's rules (client/scripts/menu/report_clean.gd) must clean to the same, letter for letter.
func _samples() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/report_samples.json"))
	_check(data is Dictionary and (data["cases"] as Array).size() > 20, "the shared lines are there")
	if not data is Dictionary:
		return
	var home := "C:/" + "Users/Jo.Quill"
	var put := func(text: String) -> String:
		return text.replace("{HOME_BACK}", home.replace("/", "\\")).replace("{HOME_JSON}", home.replace("/", "\\\\")).replace("{HOME}", home).replace("{USERS}", "Users")
	var i := 0
	for c: Dictionary in data["cases"]:
		i += 1
		# The line another file has stands in one of the server's logs.
		var b := _logs_of("samples/%d" % i, [["server/factorio-current.log", put.call(str(c.get("learn", "nothing")))]])
		var out := _cleaned(b, put.call(str(c["in"])))
		_check(out == str(c["out"]), "shared line: %s" % c["name"], out)


func _spellings() -> void:
	var b := _logs_of("spellings", [])
	var lines := {
		"with a space": "--rcon-password %s --next",
		"with =": "--rcon-password=%s --next",
		"both quoted": "\"--rcon-password\" \"%s\" \"--next\"",
		"the value quoted": "--rcon-password \"%s\" --next",
		"= and quotes": "--rcon-password=\"%s\" --next",
		"quoted together": "\"--rcon-password=%s\" --next",
		"single quotes": "'--rcon-password' '%s' --next",
		"in capitals": "--RCON-PASSWORD %s --next",
		"a JSON list": "[\"--rcon-password\", \"%s\", \"--next\"]",
		"JSON in a JSON text": "{\"args\": \"--rcon-password \\\"%s\\\" --next\"}",
		"a JSON list in a JSON text": "{\"args\": \"[\\\"--rcon-password\\\",\\\"%s\\\",\\\"--next\\\"]\"}",
		"several spaces": "--rcon-password    %s --next",
		"a JSON setting": "{\"game_password\": \"%s\", \"--next\": 1}",
		"an escaped JSON setting": "\"{\\\"password\\\":\\\"%s\\\",\\\"--next\\\":1}\"",
	}
	for how: String in lines:
		for secret: String in [BEFORE, "a9-b$c.d*e", "ab,cd(ef)#1"]:
			var out := _cleaned(b, "one\n" + str(lines[how]) % secret + "\ntwo\n")
			_check(not out.contains(secret) and not out.contains(secret.substr(3)) and out.contains("<removed>") and out.contains("next")
				and out.begins_with("one\n") and out.ends_with("two\n"), "a password %s (%d letters)" % [how, secret.length()], out)
	for quoted: String in ["\"--rcon-password\" \"%s\" \"--next\"", "--rcon-password=\"%s\" --next", "\"--rcon-password=%s\" --next"]:
		var out := _cleaned(b, quoted % "two words9")
		_check(not out.contains("words9") and out.contains("next"), "a password with a space in quotes: " + quoted % "...", out)
	var inner := _cleaned(b, "--rcon-password \"ab\\\"cd99\" --next, then ab\"cd99 alone")
	_check(not inner.contains("cd99") and inner.contains("next"), "a password with a quote in it", inner)
	# A log cut off in the middle of the password, by its end or by a broken line.
	for cut: String in ["\"--rcon-password\" \"%s", "--rcon-password %s", "--rcon-password=\"%s", "{\\\"--rcon-password\\\",\\\"%s"]:
		for ending: String in ["", "\n   0.002 2026"]:
			var out := _cleaned(b, "before\n" + cut % BEFORE.left(9) + ending)
			_check(not out.contains(BEFORE.left(4)) and out.begins_with("before") and out.ends_with(ending), "a line cut in the password: " + cut % "...", out)
	var known := _logs_of("spellings-known", [], NOW)
	for ends: String in ["says " + NOW.left(8), NOW.right(8) + " it was"]:
		var out := _cleaned(known, ends)
		_check(not out.contains(NOW.left(8)) and not out.contains(NOW.right(8)) and out.contains("<removed>"), "a log that begins or ends in the known password", out)
	var zeros := ("--rcon-password " + BEFORE + " and " + NOW.left(5)).to_utf8_buffer()
	zeros.append_array([0, 0, 0])
	zeros.append_array((NOW.substr(5) + " end").to_utf8_buffer())
	var file := _scratch.path_join("spellings-known/zeros.log")
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_buffer(zeros)
	f.close()
	var text := str(known.text_of({"path": file}))
	_check(not text.contains(NOW.substr(5)) and not text.contains(BEFORE), "zeros of a power cut in the password", text)
	_zeros(b)
	var mary := _cleaned(b, "C:\\\\" + "Users\\\\Mary Ann\\\\b")
	_check(not mary.contains("Mary") and not mary.contains("Ann"), "a folder's name with a space", mary)


## A power cut leaves runs of zeros in a log: what comes after them stays, and megabytes of them don't take long.
func _zeros(b: BugReport) -> void:
	var run := PackedByteArray()
	run.resize(4096)
	var bytes := "before the cut\n".to_utf8_buffer() + run + ("after it --rcon-password " + BEFORE.left(7)).to_utf8_buffer() + run + (BEFORE.substr(7) + " the last line\n").to_utf8_buffer()
	var file := _scratch.path_join("zeros.log")
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var text := str(b.text_of({"path": file}))
	_check(text == "before the cut\nafter it --rcon-password <removed> the last line\n", "a log with zeros in it keeps what follows, and a password split by them is taken out", text)
	run.resize(6 * 1048576)
	f = FileAccess.open(file, FileAccess.WRITE)
	f.store_buffer("first\n".to_utf8_buffer() + run + "last\n".to_utf8_buffer())
	f.close()
	var t0 := Time.get_ticks_msec()
	text = str(b.text_of({"path": file}))
	var took := Time.get_ticks_msec() - t0
	print("      6 MB of zeros in %d ms" % took)
	_check(text == "first\nlast\n" and took < 5000, "megabytes of zeros are handled in a few seconds", [text.length(), took])


## All the files together: a password that one names is in others too.
func _all_files() -> void:
	var command := "   0.001 Program arguments: \"factorio\" \"--rcon-password\" \"%s\" \"--next\"\n"
	var b := _logs_of("all", [["zenith/godot.log", "Zenith at %s\nmenu: connecting to play.example.org:34197\nthe old one was %s.\n" % [HOME, BEFORE]],
		["server/factorio-current.log", command % NOW + "peer 81.2.69.142:34197 play.example.org\n"],
		["server/factorio-previous.log", command % BEFORE + "Alice joined the game\nand %s again, xx%sxx\n" % [NOW, NOW]],
		["factorio/factorio-current.log", command % NOW.left(7) + "peer play.example.org\n"],
		["launcher/godot.log", "said %s and %s\n" % [BEFORE, NOW]]])
	var shown := {}
	for f: Dictionary in b.files():
		shown[str(f["name"])] = str(b.text_of(f))
	var zip := _unpacked(await b.make({"what": "the word was " + BEFORE}))
	for name: String in ["zenith/godot.log", "server/factorio-current.log", "server/factorio-previous.log", "factorio/factorio-current.log", "launcher/godot.log", "report.txt"]:
		var text := str(zip.get(name, ""))
		_check(text != "" and [NOW, BEFORE, NOW.left(7), "Jo.Q", "81.2.69.142", "play.example.org"].all(func(bad: String) -> bool: return not text.contains(bad)),
			"all files together: nothing private in " + name, text)
		if name != "report.txt":
			_check(str(shown.get(name, "")) == text, "what is shown is what the zip holds: " + name)
	_check(str(zip.get("server/factorio-previous.log", "")).contains("Alice joined the game"), "players' names stay readable")
	var details := {"what": "It said " + BEFORE, "expected": "", "how": "", "version": "", "addons": ""}
	_check(not b.issue_url(details, "a.zip").uri_decode().contains(BEFORE), "nor in the address GitHub gets")

	# Longer than what is kept: the cut goes through lines and through the password, and a log can be one endless line.
	var line := "   1.000 Info peer 81.2.69.142:34197 at 12:34:56 --rcon-password %s \"%s/x\" and %s\n" % [NOW, HOME, NOW]
	var times := int(12.0 * 1048576 / line.length())
	var huge := _logs_of("huge", [["server/factorio-current.log", line.repeat(times)], ["server/factorio-previous.log", line.replace("\n", " ").repeat(times)]])
	var t0 := Time.get_ticks_msec()
	zip = _unpacked(await huge.make({"what": "x"}))
	print("      two logs of 12 MB in %d ms" % (Time.get_ticks_msec() - t0))
	for name: String in ["server/factorio-current.log", "server/factorio-previous.log"]:
		var text := str(zip.get(name, ""))
		_check(text != "" and not text.contains(NOW.left(6)) and not text.contains(NOW.right(6)) and not text.contains("Jo.Q") and not text.contains("81.2.69"),
			"nothing private in a very large log: " + name, text.length())
		DirAccess.remove_absolute(_scratch.path_join("huge").path_join(name))
	_check(str(zip.get("server/factorio-current.log", "")).length() > 6000000, "its start and its end are there")


## As after a password file that can't be read.
class NoPasswordFile extends BugReport:
	func _password_in(_file: String) -> Variant:
		return null


## A log that goes away after it was listed.
class GoneLog extends BugReport:
	func files() -> Array:
		var out := super.files()
		out.append({"name": "server/gone.log", "title": "Gone", "path": "res://not/there.log", "size": 1, "state": "", "from": 0, "to": 0})
		return out


## Never a file as it is, and the player is told which isn't there.
func _left_out_files() -> void:
	for kind: Script in [GoneLog, NoPasswordFile]:
		var b: BugReport = kind.new()
		var from := _report()
		for field: String in ["app", "zenith_logs", "server_dir", "factorio_dir", "launcher_logs", "out_dir", "who"]:
			b.set(field, from.get(field))
		b.zenith_logs = _scratch.path_join("left/zenith")
		b.out_dir = _scratch.path_join("left/out")
		_write(b.zenith_logs.path_join("godot.log"), "fine\n")
		var zip := _unpacked(await b.make({"what": "x"}))
		var left: Variant = b.get("left_out")
		if kind == GoneLog:
			_check(left is Array and left == ["server/gone.log"] and zip.has("zenith/godot.log") and not zip.has("server/gone.log"), "a log that can't be read stays out and is named", left)
		else:
			_check(left is Array and (left as Array).has("zenith/godot.log") and (left as Array).has("report.txt") and zip.is_empty(), "nothing goes in as it is when it can't be cleaned", [left, zip.keys()])


## Lines as Factorio and Zenith write them, with addresses from the ranges kept for documentation.
func _addresses(b: BugReport) -> void:
	for c: Array in [
			["Own address is IP ADDR:({[2001:db8:12:3400:5:6:7:8]:34197})", "Own address is IP ADDR:({[<address>]:34197})"],
			["IP ADDR:({[2001:DB8::a1]:34197}), IP ADDR:({203.0.113.7:34197})", "IP ADDR:({[<address>]:34197}), IP ADDR:({<address>:34197})"],
			["peer ::ffff:203.0.113.7 left", "peer <address> left"],
			["refused: 203.0.113.7 is not in --allow.", "refused: <address> is not in --allow."],
			["menu: connecting to factory.example.org:34200 from UDP 34201", "menu: connecting to <address>:34200 from UDP 34201"],
			["menu: connecting to [2001:db8::7]:34200 through its relay (TCP)", "menu: connecting to [<address>]:34200 through its relay (TCP)"],
			["bridge: relay at friends-pc:34200 lost: friends-pc closed it", "bridge: relay at <address>:34200 lost: <address> closed it"],
			["menu: RCON through the relay at factory.example.org:34200", "menu: RCON through the relay at <address>:34200"],
			["menu: no local RCON at friends-pc:34198: timed out", "menu: no local RCON at <address>:34198: timed out"],
			["menu: in the game (factory.example.org:34200, 81 chunks, 2 s after ready)", "menu: in the game (<address>:34200, 81 chunks, 2 s after ready)"],
			["\"--mp-connect\" \"factory.example.org:34197\"", "\"--mp-connect\" \"<address>:34197\""],
			["--menu-connect=friends-pc:34200", "--menu-connect=<address>:34200"]]:
		_check(b.redact(str(c[0])) == str(c[1]), "address in: " + str(c[1]), b.redact(str(c[0])))
	for line: String in ["   0.001 12:34:56; Factorio 2.1.25 (build 84321, win64, steam, space-age)", "12:34:56:789 at 1:2:3", "Loading mod base 2.1.25.4 (data.lua)",
			"Zenith 0.3.3.0", "driver 9.18.13.4, NVIDIA 45.33.32.1", "Version: 45.33.32.1", "flib_1.16.2.1.zip", "position (-12.5, 34.25), chunk 1.2.3",
			"menu: connecting to 127.0.0.1:34200 from UDP 34201", "bridge: relay at 192.168.1.20:34200 connected", "menu: in the game (localhost:34200, 9 chunks)",
			"IP ADDR:({[::1]:34197}) IP ADDR:({[fe80::1234:5]:34197}) IP ADDR:({[fd12:3456::1]:34197})", "172.16.0.4 10.1.2.3 169.254.7.7 255.255.255.255 0.0.0.0",
			"::ffff:127.0.0.1", "Add::Face and std::dead::beef()", "socket 127.0.0.1:34200 bound"]:
		_check(b.redact(line) == line, "stays: " + line, b.redact(line))
	var settings: FakeSettings = b.app.get("zenith")
	settings.values = {"factorio/last_address": "last.example.net:34200"}
	_check(b.redact("resolving Last.Example.net, then blast.example.net") == "resolving <address>, then blast.example.net", "the server joined last, anywhere", b.redact("resolving Last.Example.net, then blast.example.net"))
	settings.values = {}


func _bug_report() -> void:
	var b := _report()
	for f: Array in [["zenith/logs/godot.log", "last run at " + HOME + "/x"], ["zenith/logs/godot2026-01-01T10.00.00.log", "a"], ["zenith/logs/godot2026-01-02T10.00.00.log", "b"],
			["zenith/logs/godot2026-01-03T10.00.00.log", "c"], ["zenith/logs/notes.txt", "mine"], ["zenith/server-data/factorio-current.log", "server --rcon-password abcdefg"],
			["factorio/factorio-current.log", "own"], ["launcher-logs/godot.log", "launcher"]]:
		_write(_scratch.path_join(str(f[0])), str(f[1]))
	var names: Array = b.files().map(func(f: Dictionary) -> String: return str(f["name"]))
	_check(names == ["system.txt", "zenith/godot.log", "zenith/godot2026-01-03T10.00.00.log", "zenith/godot2026-01-02T10.00.00.log",
		"server/factorio-current.log", "factorio/factorio-current.log", "launcher/godot.log"], "the last logs, and only logs", names)
	_check(", ".join(b.addons_on()) == "Cinematic camera" and b.zenith_version() == "0.3.3", "version and add-ons are filled in", b.addons_on())
	names.erase("factorio/factorio-current.log")
	var path: String = await b.make({"what": "It broke in " + HOME, "expected": "", "how": "", "version": "0.3.3", "addons": "Cinematic camera", "files": names})
	var zip := ZIPReader.new()
	_check(path.ends_with(".zip") and path.begins_with(_scratch) and zip.open(path) == OK, "the zip is written", [path, b.problem])
	var inside := Array(zip.get_files()).filter(func(f: String) -> bool: return not f.ends_with("/"))
	_check(inside.has("report.txt") and inside.has("system.txt") and inside.has("zenith/godot.log") and inside.size() == names.size() + 1, "it has the ticked files", inside)
	_check(not inside.has("factorio/factorio-current.log"), "an unticked file is left out", inside)
	var all := ""
	for f in inside:
		all += zip.read_file(f).get_string_from_utf8() + "\n"
	zip.close()
	_check(not all.contains(USER) and not all.contains("abcdefg") and all.contains("%USERPROFILE%/x") and all.contains("It broke in"), "nothing private in any of them", all)
	var long := "start " + HOME + "\n" + ("line at " + HOME + "/y\n").repeat(400000) + "the end\n"
	_write(_scratch.path_join("zenith/logs/godot.log"), long)
	var short := str(b.text_of(b.files()[1]))
	_check(short.length() < long.length() and short.begins_with("start %") and short.ends_with("the end\n") and short.contains("left out here") and not short.contains(USER), "a very long log keeps its start and end", [long.length(), short.length()])
	b.out_dir = _scratch.path_join("zenith/logs/godot.log")  # a file: nothing can be written in it
	_check(await b.make({"what": "x"}) == "" and b.problem != "", "it says when the zip can't be written", b.problem)


func _issue_url() -> void:
	var b := _report()
	var details := {"what": "Belts & trains #1\nsecond line", "expected": "50% faster", "how": "", "version": "0.3.3", "addons": "Cinematic camera"}
	var url := b.issue_url(details, "a.zip")
	_check(url.begins_with("https://github.com/Zenith-3D-Team/Zenith/issues/new?labels=bug&title=Belts%20%26%20trains%20%231&body="), "the issue's address and title", url)
	var body := url.get_slice("&body=", 1).uri_decode()
	_check(body.contains("second line") and body.contains("50% faster") and body.contains("Zenith 0.3.3, Launcher ") and body.contains("Factorio 2.1.25") and body.contains("Cinematic camera") and body.contains("`a.zip`"), "its text", body)
	_left_out(b, details)
	details["what"] = "é & ".repeat(4000)
	details["how"] = "[step] ".repeat(3000)
	for limit in [2000, 7000]:
		var r := b.issue(details, "a.zip", limit)
		_check(str(r["url"]).length() <= limit and str(r["url"]).length() > limit / 2 and bool(r["cut"]) and str(r["url"]).uri_decode().contains("in the zip"), "a long text is cut to %d" % limit, str(r["url"]).length())
	details["what"] = "I was in " + HOME
	details["how"] = ""
	_check(not b.issue_url(details, "a.zip").uri_decode().contains(USER), "no private folder in it")
	_check(BugReport.search_url("belts & \"x\"").begins_with("https://github.com/Zenith-3D-Team/Zenith/issues?q=is%3Aissue%20belts%20%26%20"), "looking for known problems", BugReport.search_url("belts & \"x\""))


## Without the tick at "Versions, system and graphics card" nothing of it is in the text or the address, and without the names of
## the add-ons in their field none of them.
func _left_out(b: BugReport, details: Dictionary) -> void:
	var d := details.duplicate()
	d["files"] = ["zenith/godot.log"]
	d["addons"] = ""
	for text: String in [b.report_text(d, ""), b.issue_url(d, "a.zip").uri_decode()]:
		for line in b.system_text().strip_edges().split("\n"):
			_check(not text.contains(line), "left out of the report: " + line.get_slice(" ", 0), text)
		_check(not text.contains("Versions") and not text.contains("0.3.3") and not text.contains("Add-ons") and text.contains("50% faster"), "neither versions nor add-ons, but what was written", text)
	d["files"] = ["system.txt"]
	_check(b.report_text(d, "").contains("**Versions:** Zenith 0.3.3, Launcher "), "with its tick the versions are in it", b.report_text(d, ""))


# --- the pages -----------------------------------------------------------------------------------------------------

func _page(app: PageApp, script: String) -> Control:
	var page: Control = (load(script) as GDScript).new()
	page.set("app", app)
	page.size = Vector2(900, 600)
	root.add_child(page)
	page.call("build")
	for c: Control in page.call("header_actions"):
		page.add_child(c)
	return page


func _find(under: Node, type: String, text: String) -> Node:
	for c in under.find_children("*", type, true, false):
		if str(c.get("text")).contains(text):
			return c
	return null


## One of a page's list (ui/item.gd) by its title.
func _card(under: Node, title: String) -> Button:
	for l in under.find_children("*", "Label", true, false):
		var at := l.get_parent()
		while at != null and at != under and not at is Item:
			at = at.get_parent()
		if at is Item and at.title == l and l.text.contains(title):
			return at
	return null


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## The three pages with stand-ins behind them: they open, show what they should, and never ask by themselves.
func _pages() -> void:
	var app := PageApp.new()
	root.add_child(app)
	var net := FakeNet.new()
	var installs := FakeInstalls.new()
	app.net = net
	app.installs = installs
	app.config = Config.new(_scratch.path_join("pages.cfg"))
	app.game = FakeGame.new()
	var releases := FakeSource.new()
	app.releases = releases
	app.catalog = FakeSource.new()
	app.news = News.new()
	app.news.call("setup", app)
	var none: Array = []
	app.news.call("open_videos").set("_list", none)
	app.docs = Docs.new()
	app.docs.call("setup", app)

	var page := _page(app, "res://scripts/pages/news.gd")
	page.call("shown", {})
	await _frames(3)
	var nothing := _find(page, "Label", "No news on this computer yet")
	_check(nothing != null and (nothing as Label).is_visible_in_tree(), "the news page with nothing to show")
	releases.items = [{"version": "0.3.2", "title": "Zenith 0.3.2", "notes": "# Zenith 0.3.2\nolder words", "published": 1000, "url": "https://github.com/x"},
		{"version": "0.3.3", "title": "Zenith 0.3.3", "notes": "newer words", "published": 3000, "url": "https://github.com/x"}]
	page.call("shown", {})
	await _frames(3)
	_check(not (nothing as Label).is_visible_in_tree() and _labels(page).size() == 1 and str(_labels(page)[0].get_parsed_text()) == "newer words", "the newest is open")
	_check(_find(_card(page, "Zenith 0.3.3"), "Label", "New") != null and _find(_card(page, "Zenith 0.3.2"), "Label", "New") == null and app.news.call("unread") == 0,
		"it is marked as new, and counts as seen from now on")
	installs.all = [{"version": "0.3.2", "dir": "x"}]
	page.call("shown", {})
	await _frames(3)
	_check(_find(_card(page, "Zenith 0.3.2"), "Label", "Installed") != null and _find(_card(page, "Zenith 0.3.3"), "Label", "Installed") == null, "a version on this computer says so")
	page.call("shown", {"id": "release-0.3.2"})
	await _frames(3)
	_check(_labels(page).size() == 1 and str(_labels(page)[0].get_parsed_text()) == "older words", "one asked for by its id, without its title twice")
	var two: Array = [{"id": "aaaaaaaaaaa", "title": "A trailer" + " with a long name".repeat(9), "about": "watch https://github.com/x", "published": 2000}]
	app.news.videos.set("_list", two)
	page.call("_show_kind", "video")
	await _frames(3)
	var watch := _find(page, "Button", "Watch on YouTube")
	_check(watch != null and _card(page, "A trailer") != null and _card(page, "Zenith 0.3.3") == null and not page.find_children("*", "TextureButton", true, false).is_empty(), "only the videos, the first one open with its picture")
	var row := _card(page, "A trailer") as Item
	var picture := row.title.get_parent().get_child(0) as TextureRect
	_check(picture.size.y > 90 and picture.get_global_rect().end.y <= row.title.get_global_rect().position.y and row.get_global_rect().encloses(row.under.get_global_rect()),
		"a video's name is under its picture, also under a blank one", [picture.get_global_rect(), row.title.get_global_rect(), row.get_global_rect()])
	_check(row.title.get_visible_line_count() == 2 and row.title.get_line_count() > 2, "a long name takes two lines of its card", row.title.get_line_count())
	_check((watch as Button).size.y < 50 and (watch.get_parent() as Control).size.y > 70, "a long name doesn't stretch the button beside it", [(watch as Button).size, (watch.get_parent() as Control).size])
	page.call("_show_kind", "release")
	await _frames(3)
	_check(_card(page, "A trailer") == null and _card(page, "Zenith 0.3.3") != null and _find(page, "Button", "Watch on YouTube") == null, "only the updates")
	page.call("_show_kind", "")
	await _frames(3)
	_check(_card(page, "A trailer") != null and _card(page, "Zenith 0.3.3") != null, "and everything again")
	page.queue_free()

	installs.now = {"dir": _scratch.path_join("version-a"), "version": "dev"}
	_write(_scratch.path_join("version-a/ADDONS.md"), "# Add-ons\nof version a\n\n[guide](MODELLERS.md#start)")
	_write(_scratch.path_join("version-a/MODELLERS.md"), "# Guide\nplaying\n\n## Start\nhere")
	_write(_scratch.path_join("version-b/ADDONS.md"), "# Add-ons\nof version b")
	page = _page(app, "res://scripts/pages/guide.gd")
	page.size = Vector2(1000, 600)
	page.call("shown", {"id": "writing-addons"})
	await _frames(5)
	_check(_labels(page).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text() == "of version a"), "the guide opens a document")
	(_labels(page)[2] as RichTextLabel).meta_clicked.emit("MODELLERS.md#start")
	await _frames(5)
	_check(_labels(page).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text() == "playing"), "a link opens the other document")
	page.call("_go_back")
	await _frames(5)
	_check(_labels(page).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text() == "of version a"), "and Back goes back")
	page.call("_go_ahead")
	await _frames(5)
	_check(_labels(page).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text() == "playing"), "and Forward forward")
	page.call("_go_back")
	await _frames(5)
	installs.now = {"dir": _scratch.path_join("version-b"), "version": "dev"}
	page.call("shown", {})
	await _frames(5)
	_check(_labels(page).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text() == "of version b"), "another version's document after changing to it")
	page.call("shown", {"id": "credits"})
	await _frames(5)
	_check(_find(page, "Button", "Download it from GitHub") != null and net.asked.is_empty(), "one that isn't here has a button, and nothing was asked")
	page.call("shown", {"search": "of version b"})
	await _frames(5)
	var hit := _find(page, "Label", "Writing add-ons") != null and _labels(page.get("_left")).any(func(l: RichTextLabel) -> bool: return l.get_parsed_text().contains("of version b"))
	_check(hit, "the search shows what it found")
	page.call("shown", {"id": "belt-v2", "anchor": "known-limits"})
	await _frames(40)
	var fold: Array = page.get("_view").get("_folds")[0]
	_check((fold[2] as Control).visible and int(page.get("_reader").scroll_vertical) > 500, "a link into a folded part opens it and goes there", page.get("_reader").scroll_vertical)
	page.size = Vector2(1500, 800)
	for to: String in ["how-it-works", "if-something-looks-wrong"]:  # the second is too near the end to get to the top
		page.call("shown", {"id": "sounds", "anchor": to})
		await _frames(40)
		var marked := (page.get("_contents") as Control).get_children().filter(func(b: Node) -> bool: return b is Button and (b as Button).button_pressed)
		_check(marked.size() == 1 and str(marked[0].get_meta("anchor")) == to, "the heading one went to is marked beside the page", marked.map(func(b: Node) -> String: return str(b.get_meta("anchor"))))
	page.call("shown", {"id": "belt-v2"})
	await _frames(40)
	_check(not page.find_children("*", "BeltBlocks", true, false).is_empty() or _find(page, "Button", "Block the end") != null, "a figure that can be tried is there")
	page.queue_free()
	page = _page(app, "res://scripts/pages/guide.gd")
	page.size = Vector2(684, 480)
	page.call("shown", {})
	await _frames(5)
	_check(str(page.get("_open_id")) == "belt-v2", "it opens where one was last", page.get("_open_id"))
	_check(not (page.get("_left_side") as Control).visible and (page.get("_right_side") as Control).visible, "a small window has the page alone", [page.size, page.get("_listing")])
	(page.get("_all") as Button).pressed.emit()
	await _frames(2)
	_check((page.get("_left_side") as Control).visible and not (page.get("_right_side") as Control).visible, "and the list when it is asked for")
	page.queue_free()

	var reporter := _report()
	reporter.app = app
	app.zenith = FakeSettings.new()
	app.factorio = FakeFactorio.new()
	app.bug_report = reporter
	page = _page(app, "res://scripts/pages/report.gd")
	page.call("shown", {})
	await _frames(2)
	_check(_find(page, "Label", "stopped unexpectedly") == null, "no crash, no word of one")
	var tick: CheckBox = _find(page, "CheckBox", "Your own Factorio")
	_check(tick != null and ((page.call("_details") as Dictionary)["files"] as Array).has("factorio/factorio-current.log"), "every file is ticked at first")
	tick.button_pressed = false
	page.call("shown", {})
	_check(not ((page.call("_details") as Dictionary)["files"] as Array).has("factorio/factorio-current.log"), "one that was unticked stays so")
	var sent: Label = _find(page, "Label", "GitHub gets that at once")
	_check(sent != null and sent.is_visible_in_tree() and sent.text.contains("graphics card") and _find(page, "Label", "nothing is sent") == null, "it says what GitHub gets when the form opens", sent.text if sent != null else "")
	var system: CheckBox = _find(page, "CheckBox", "Versions, system and graphics card")
	system.button_pressed = false
	await _frames(2)
	_check(sent.text.contains("nothing about the versions") and not (page.get("_version") as Control).is_visible_in_tree(), "without the versions it says that, and their field is gone", sent.text)
	(page.get("_what") as TextEdit).text = "Something"
	var zipped := await reporter.make(page.call("_details") as Dictionary)
	var reader := ZIPReader.new()
	_check(reader.open(zipped) == OK and not reader.get_files().has("system.txt") and not reader.read_file("report.txt").get_string_from_utf8().contains("CPU: "), "nor are they in the zip", reader.get_files())
	reader.close()
	(page.get("_what") as TextEdit).text = ""
	system.button_pressed = true
	_check((page.get("_version") as Control).is_visible_in_tree() and sent.text.contains("graphics card"), "ticked again they are back", sent.text)
	await page.call("_make")
	_check(app.said.size() == 1 and app.said[0].contains("what happened"), "nothing is made without a word about the bug", app.said)
	(app.game as FakeGame).last_code = 139
	page.call("shown", {})
	await _frames(2)
	_check(_find(page, "Label", "code 139") != null, "a crash is named at the top")
	page.queue_free()
	app.queue_free()
