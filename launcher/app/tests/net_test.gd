extends SceneTree
## What the launcher asks for (scripts/core/net.gd, request.gd) against a server in this process that says exactly what a
## test tells it to: goes silent, sends on, sends too much. Everything is written under --scratch=:
##   -s res://tests/net_test.gd -- --scratch=<dir> --cache-dir=<dir>/cache   (launcher/tools/check.py gives them)

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Net := preload("res://scripts/core/net.gd")
const Request := preload("res://scripts/core/request.gd")
const Catalog := preload("res://scripts/core/catalog.gd")


class App extends RefCounted:
	var net: Net


## `says`: path -> what it answers, or (what was asked) -> that. The connection stays open after it unless "Connection: close"
## is in it.
class Site extends Node:
	var says := {}
	var asked: Array[String] = []
	var port := 0
	var _tcp := TCPServer.new()
	var _open: Array = []  # [peer, what it said so far, whether it was answered]

	func start() -> bool:
		for p in range(35600, 35700):
			if _tcp.listen(p, "127.0.0.1") == OK:
				port = p
				return true
		return false

	func url(path: String) -> String:
		return "http://127.0.0.1:%d/%s" % [port, path]

	func _process(_delta: float) -> void:
		while _tcp.is_connection_available():
			_open.append([_tcp.take_connection(), "", false])
		for c: Array in _open.duplicate():
			var peer: StreamPeerTCP = c[0]
			peer.poll()
			if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_open.erase(c)
			elif not c[2]:
				if peer.get_available_bytes() > 0:
					c[1] = str(c[1]) + peer.get_utf8_string(peer.get_available_bytes())
				if str(c[1]).contains("\r\n\r\n"):
					c[2] = true
					_answer(peer, str(c[1]))

	func _answer(peer: StreamPeerTCP, request: String) -> void:
		asked.append(request)
		var said: Variant = says.get(request.get_slice(" ", 1).trim_prefix("/"), answer(404, PackedByteArray()))
		var bytes: PackedByteArray = said.call(request) if said is Callable else said
		peer.put_data(bytes)
		if bytes.slice(0, 400).get_string_from_ascii().contains("Connection: close"):
			peer.disconnect_from_host()

	static func answer(code: int, body: PackedByteArray, more := "", length := -1) -> PackedByteArray:
		return ("HTTP/1.1 %d X\r\nContent-Length: %d\r\n%s\r\n" % [code, body.size() if length < 0 else length, more]).to_ascii_buffer() + body

	## The part of `body` a request asks for.
	static func part(body: PackedByteArray, request: String) -> PackedByteArray:
		var span := request.get_slice("Range: bytes=", 1).get_slice("\r\n", 0).split("-")
		return answer(206, body.slice(int(span[0]), int(span[1]) + 1), "Content-Range: bytes %s-%s/%d\r\n" % [span[0], span[1], body.size()])


## A server of its own thread that answers with `head` and then goes on for ever with nothing that ends it.
class Flood extends RefCounted:
	var port := 0
	var head := PackedByteArray()
	var over := false
	var _tcp := TCPServer.new()
	var _thread := Thread.new()

	func _init(says: PackedByteArray) -> void:
		head = says
		for p in range(35700, 35800):
			if _tcp.listen(p, "127.0.0.1") == OK:
				port = p
				break
		_thread.start(_run)

	func _run() -> void:
		var open: Array[StreamPeerTCP] = []
		var more := "a".repeat(262144).to_ascii_buffer()
		while not over:
			if _tcp.is_connection_available():
				open.append(_tcp.take_connection())
				open[-1].put_data(head)
			var sent := 0
			for peer in open:
				peer.poll()
				if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
					sent += int(peer.put_partial_data(more)[1])
			if sent == 0:
				OS.delay_usec(50)
		for peer in open:
			peer.disconnect_from_host()

	func url() -> String:
		return "http://127.0.0.1:%d/x" % port

	func end() -> void:
		over = true
		_thread.wait_to_finish()


const FIRST := "Content-Range: bytes 0-299999/300000\r\n"

var passed := 0
var failed := 0
var dir := ""
var net: Net
var site: Site
var file := PackedByteArray()


func _initialize() -> void:
	dir = Args.value("--scratch=")
	if dir == "" or not Paths.cache_dir().begins_with(dir):
		print("FAIL  give --scratch, and --cache-dir inside it")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	net = Net.new()
	root.add_child(net)
	site = Site.new()
	root.add_child(site)
	check("the test's server listens", site.start())
	for i in 300000:
		file.append(i * 7 % 251)
	addresses()
	await silent()
	await on_again()
	await endless()
	await other_part()
	await sent_on()
	await too_much()
	await answers()
	await kept()
	# Ends while a server is silent, as when the launcher is closed: check.py fails on any error, and on waiting for it.
	net.download(site.url("silent"), dir.path_join("dl/last.zip"), file.size(), sha(file), "last")
	net.fetch(site.url("silent"), true)  # not one that is answered: it can be over before the other has begun
	await until(func() -> bool: return net._running.size() == 2)
	var at := Time.get_ticks_msec()
	net.queue_free()
	await process_frame
	await process_frame
	check("closing doesn't wait for a silent server", Time.get_ticks_msec() - at < 300, Time.get_ticks_msec() - at)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(what: String, good: bool, detail: Variant = "") -> void:
	last = what if good else last
	if good:
		passed += 1
	else:
		failed += 1
		print("FAIL  ", what, "   ", detail)


func same(what: String, got: Variant, wanted: Variant) -> void:
	check(what, got == wanted, "got %s, wanted %s" % [got, wanted])


var last := ""  # what was right before


func until(ready: Callable) -> void:
	var end := Time.get_ticks_msec() + 30000  # a busy PC
	while not ready.call():
		if Time.get_ticks_msec() > end:
			check("it comes to an end", false, "after: " + last)
			return
		await process_frame


static func sha(body: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(body)
	return h.finish().hex_encode()


func fetch(path: String, most := 1024 * 1024) -> Dictionary:
	return await net.fetch(site.url(path), true, "", most)


func load_file(path: String, size := -1) -> Net.Job:
	return net.download(site.url(path), dir.path_join("dl/%s.zip" % path), file.size() if size < 0 else size, sha(file), path)


func ended(job: Net.Job) -> void:
	await until(func() -> bool: return not job.active())


# --- the tests --------------------------------------------------------------------------------------------------------

func addresses() -> void:
	for good in ["https://github.com/a/b?c=d#e", "https://a.b:8443", "http://127.0.0.1:80/x", "http://localhost:8000/"]:
		check("asked: " + good, Net.url_ok(good))
	for bad in ["", "http://github.com/", "ftp://a.b/", "https://", "https:///x", "http://127.0.0.1/x", "http://127.0.0.1:80@evil.example/x", "https://a@b.c/", "http://localhost:80.evil.example/",
			"http://127.0.0.2:80/", "https://a.b:x/", "https://a.b\\@c.d/", "https://a.b/\r\nx", "file:///C:/x"]:
		check("never asked: " + bad.c_escape(), not Net.url_ok(bad))
	for way: Array in [["https://a.b/c/d?e", "f/g?h=../i", "https://a.b/c/f/g?h=../i"], ["https://a.b/c/d", "/x", "https://a.b/x"], ["https://a.b/c/d", "../../../x", "https://a.b/x"],
			["https://a.b:1/c/d?e", "?f", "https://a.b:1/c/d?f"], ["https://a.b", "x", "https://a.b/x"], ["https://a.b/c", "//e.f/g", "https://e.f/g"], ["https://a.b/c/d/", "./..", "https://a.b/c/"],
			["https://a.b/c", "HTTPS://e.f/g h", "https://e.f/g%20h"], ["https://a.b/c", "/x?u=http://y", "https://a.b/x?u=http://y"], ["https://a.b/c", "file:///x", "file:///x"]]:
		same("%s sends on to %s" % [way[0], way[1]], Request.sent_on(way[0], way[1]), way[2])


## A server that keeps the connection open and says no more: before its first byte, and in the middle.
func silent() -> void:
	site.says["silent"] = PackedByteArray()
	site.says["half"] = Site.answer(206, file.slice(0, 1000), FIRST, file.size())
	for path: String in ["silent", "half"]:
		var job := load_file(path)
		await until(func() -> bool: return site.asked.size() > 0 and (path == "silent" or FileAccess.file_exists(job.path + ".part")) and not net._running.is_empty())
		for i in 5:
			await process_frame
		var at := Time.get_ticks_msec()
		job.cancel()
		await job.finished
		check("Cancel acts at once, " + path, job.state == "cancelled" and Time.get_ticks_msec() - at < 200, [job.state, Time.get_ticks_msec() - at])
		site.asked.clear()


## After a silence or a lost connection a download goes on from where it was.
func on_again() -> void:
	net.quiet_ms = 300
	for way: Array in [["silence", ""], ["lost", "Connection: close\r\n"]]:
		var times := [0]
		site.asked.clear()
		site.says[way[0]] = func(request: String) -> PackedByteArray:
			times[0] += 1
			return Site.answer(206, file.slice(0, 100000), FIRST + way[1], file.size()) if times[0] == 1 else Site.part(file, request)
		var job := load_file(way[0])
		await ended(job)
		same("a download goes on after " + str(way[0]), [job.state, job.error, FileAccess.get_file_as_bytes(job.path) == file], ["done", "", true])
		check("from where it was", site.asked.size() == 2 and site.asked[-1].contains("Range: bytes=100000-299999"), site.asked)
	net.quiet_ms = Net.QUIET_MS


## A server that never comes to the end of its headers, or of what follows the answer: Godot goes on reading it.
func endless() -> void:
	var never := func() -> void: check("the program isn't ended", false)
	net.end_now = never
	var said := ("HTTP/1.1 206 X\r\n%sTransfer-Encoding: chunked\r\n\r\n5\r\n" % FIRST).to_ascii_buffer() + file.slice(0, 5) + "\r\n0\r\nA: ".to_ascii_buffer()
	for kind: Array in [["headers", "HTTP/1.1 200 X\r\nA: ".to_ascii_buffer()], ["the end", said]]:
		var flood := Flood.new(kind[1])
		net.timeout_ms = 300
		var at := Time.get_ticks_msec()
		var r: Dictionary = await net.fetch(flood.url(), true)
		check("asking comes to an end without " + str(kind[0]), not r["ok"] and Time.get_ticks_msec() - at < 2500, [r["error"], Time.get_ticks_msec() - at])
		var path := dir.path_join("dl/endless.zip")
		var job: Net.Job = net.download(flood.url(), path, file.size(), sha(file), "endless")
		await until(func() -> bool: return not net._running.is_empty())
		var one: Request = net._running[0]
		for i in 20:
			await process_frame
		at = Time.get_ticks_msec()
		job.cancel()
		await job.finished
		check("Cancel too", job.state == "cancelled" and Time.get_ticks_msec() - at < 500, Time.get_ticks_msec() - at)
		await until(func() -> bool: return Request.left() == 0)
		check("its thread ends, though the server goes on", Request.left() == 0 and not flood.over)
		one.code = 206
		one.answered = PackedStringArray([FIRST.strip_edges()])
		check("and can't write any more", one._open(5) != "" and not one._take("xyz".to_ascii_buffer()) and one._to == null)
		site.says["endless"] = func(request: String) -> PackedByteArray: return Site.part(file, request)
		job = net.download(site.url("endless"), path, file.size(), sha(file), "again")
		await ended(job)
		same("the file is free for the next one", [job.state, job.error, FileAccess.get_file_as_bytes(path) == file], ["done", "", true])
		flood.end()
	net.timeout_ms = Net.TIMEOUT_MS
	var stuck := Request.new()
	var free := [false]
	stuck._thread.start(func() -> void:
		while not free[0]:
			OS.delay_msec(5))
	check("one that can't be ended is left behind", not stuck.stop() and Request.left() == 1)
	var ends := [0]
	net.end_now = func() -> void: ends[0] += 1
	var from := Time.get_ticks_msec()
	net._on_quit()
	check("closing waits for it a moment only", ends[0] == 1 and Time.get_ticks_msec() - from < 1500, [ends, Time.get_ticks_msec() - from])
	net.end_now = never
	free[0] = true
	await until(func() -> bool: return Request.left() == 0)
	net._on_quit()


## A download goes on in a file that has its start already.
func other_part() -> void:
	var path := dir.path_join("dl/part.zip")
	var begin := func() -> void:
		write(path + ".part", file.slice(0, 200000))
		write(path + ".part.txt", sha(file).to_ascii_buffer())
	for what: String in [FIRST, ""]:
		begin.call()
		site.says["part"] = Site.answer(206, file.slice(0, 100000), what)
		var job := load_file("part")
		await ended(job)
		same("not the part that was asked for (%s)" % what.strip_edges(), [job.state, FileAccess.get_file_as_bytes(path + ".part") == file.slice(0, 200000)], ["failed", true])
	begin.call()
	site.says["part"] = Site.answer(206, file.slice(200000), "Content-Range: Bytes  200000-299999/*\r\n")
	var other := load_file("part")
	await ended(other)
	same("the part that was asked for, in other letters", [other.state, FileAccess.get_file_as_bytes(path) == file], ["done", true])
	DirAccess.remove_absolute(path)
	begin.call()
	site.says["part"] = Site.answer(200, file.slice(0, 50000), "", file.size())
	var whole := load_file("part")
	await until(func() -> bool: return whole.got != 200000 and whole.got != 0)
	same("all of it from the start is said so", whole.got, 50000)
	whole.cancel()
	await whole.finished


func sent_on() -> void:
	site.says["old"] = Site.answer(302, PackedByteArray(), "Location: /new\r\n")
	site.says["new"] = Site.answer(200, "here".to_ascii_buffer())
	same("a redirect is followed", (await fetch("old"))["body"].get_string_from_ascii(), "here")
	site.says["to-file"] = Site.answer(302, PackedByteArray(), "Location: %s\r\n" % site.url("file"))
	site.says["file"] = func(request: String) -> PackedByteArray: return Site.part(file, request)
	site.asked.clear()
	var job := load_file("to-file")
	await ended(job)
	same("a download too", [job.state, FileAccess.get_file_as_bytes(job.path) == file], ["done", true])
	check("which still asks for its part", site.asked[-1].contains("Range: bytes=0-299999"), site.asked[-1])
	site.asked.clear()
	for to in ["http://127.0.0.2:%d/new" % site.port, "http://example.invalid/", "file:///C:/x"]:
		site.says["away"] = Site.answer(302, PackedByteArray(), "Location: %s\r\n" % to)
		same("never to " + to, [(await fetch("away"))["error"], site.asked.size()], [Net.NOT_HTTPS, 1])
		site.asked.clear()
	job = load_file("away")
	await ended(job)
	same("nor a download, which doesn't try again", [job.state, job.error, site.asked.size()], ["failed", Net.NOT_HTTPS, 1])
	site.asked.clear()
	site.says["round"] = Site.answer(301, PackedByteArray(), "Location: round\r\n")
	same("nor round and round", [(await fetch("round"))["ok"], site.asked.size()], [false, 9])
	var second := Site.new()
	root.add_child(second)
	second.start()
	second.says["new"] = site.says["new"]
	site.says["over"] = Site.answer(302, PackedByteArray(), "Location: %s\r\n" % second.url("new"))
	for own: bool in [true, false]:
		var r: Dictionary = await net.fetch(site.url("over"), true, "", 1000, own)
		same("to another host, own host only %s" % own, [r["error"], second.asked.size()], [Net.OTHER_HOST, 0] if own else ["", 1])
	var app := App.new()
	app.net = net
	var catalog := Catalog.new()
	catalog.app = app
	catalog.test_url = site.url("catalog.json")
	root.add_child(catalog)
	var image := Image.create(4, 3, false, Image.FORMAT_RGB8).save_png_to_buffer()
	second.asked.clear()
	for on: Site in [site, second]:
		on.says["one.png"] = Site.answer(200, image)
		var name := "own.png" if on == site else "other.png"
		site.says[name] = Site.answer(302, PackedByteArray(), "Location: %s\r\n" % on.url("one.png"))
		var got: Texture2D = await catalog.picture({"url": site.url(name), "sha256": sha(image)}, true)
		same("a picture of the catalogue comes from its own host only", [got != null, second.asked.size()], [on == site, 0])
	catalog.queue_free()
	second.queue_free()
	same("on to the same one", (await net.fetch(site.url("old"), true, "", 1000, true))["body"].get_string_from_ascii(), "here")


func too_much() -> void:
	site.says["more"] = Site.answer(206, file, "", 4000000000)
	var job := load_file("more", 1000)
	await ended(job)
	same("a part larger than asked for", [job.state, job.error], ["failed", "the server sends more than the file has"])
	site.says["endless"] = "HTTP/1.1 200 X\r\nConnection: close\r\n\r\n".to_ascii_buffer() + file
	job = load_file("endless", 1000)
	await ended(job)
	same("more than the file has", [job.state, job.error], ["failed", "the server sends more than the file has"])
	check("isn't written", FileAccess.get_size(job.path + ".part") <= 1000, FileAccess.get_size(job.path + ".part"))
	same("nor a long list", [(await fetch("endless", 1000))["ok"], (await fetch("new", 3))["ok"], (await fetch("new", 4))["ok"]], [false, false, true])


## The forms an answer can have.
func answers() -> void:
	site.says["zipped"] = Site.answer(200, file.compress(FileAccess.COMPRESSION_GZIP), "Content-Encoding: gzip\r\n")
	same("a packed one", (await fetch("zipped"))["body"], file)
	site.says["zipped%202"] = site.says["zipped"]
	same("one that unpacks to too much", (await net.fetch(site.url("zipped%202"), true, "", 200000))["error"], "the answer couldn't be read")
	var bomb := PackedByteArray()
	bomb.resize(50 * 1024 * 1024)
	site.says["zipped"] = Site.answer(200, bomb.compress(FileAccess.COMPRESSION_GZIP), "Content-Encoding: gzip\r\n")
	same("nor one that unpacks to very much", (await fetch("zipped", 1024 * 1024))["error"], "the answer couldn't be read")
	bomb.resize(20 * 1024 * 1024)
	site.says["zipped"] = Site.answer(200, bomb.compress(FileAccess.COMPRESSION_GZIP), "Content-Encoding: gzip\r\n")
	same("a very long one is whole", (await fetch("zipped", 20 * 1024 * 1024))["body"], bomb)
	site.says["pieces"] = "HTTP/1.1 200 X\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n".to_ascii_buffer()
	same("one in pieces", (await fetch("pieces"))["body"].get_string_from_ascii(), "abcde")
	site.says["open"] = "HTTP/1.1 200 X\r\nConnection: close\r\n\r\nabc".to_ascii_buffer()
	same("one that ends with the connection", (await fetch("open"))["body"].get_string_from_ascii(), "abc")
	site.says["cut"] = Site.answer(200, "abc".to_ascii_buffer(), "Connection: close\r\n", 10)
	same("one cut off", [(await fetch("cut"))["ok"], (await fetch("cut"))["error"]], [false, "no connection"])
	site.says["nothing"] = Site.answer(200, PackedByteArray())
	same("an empty one", [(await fetch("nothing"))["ok"], (await fetch("nothing"))["body"].size()], [true, 0])
	same("none", (await fetch("gone"))["error"], "the server answered 404")
	var job := load_file("gone")
	await ended(job)
	same("a file that isn't there", [job.state, job.error], ["failed", "the server answered 404"])
	site.says["whole"] = Site.answer(200, file)
	job = load_file("whole", 0)
	await ended(job)
	same("a file of unknown size from a server without parts", [job.state, FileAccess.get_file_as_bytes(job.path) == file], ["done", true])


## Answers in the cache folder, whole and damaged.
func kept() -> void:
	var list := "[1, 2, 3, 4, 5, 6, 7, 8, 9]".to_ascii_buffer()
	var ask := func() -> Dictionary: return await net.fetch_json(site.url("list"), true)
	site.says["list"] = func(request: String) -> PackedByteArray:
		return Site.answer(304, PackedByteArray()) if request.contains("If-None-Match: \"v1\"") else Site.answer(200, list, "ETag: \"v1\"\r\n")
	var cached: String = Net._cache_file(site.url("list"))
	await ask.call()
	site.asked.clear()
	var r: Dictionary = await ask.call()
	same("an unchanged list isn't sent twice", [r["ok"], (r["data"] as Array).size(), site.asked.size(), site.asked[0].contains("If-None-Match")], [true, 9, 1, true])
	same("nothing unfinished is left", Array(DirAccess.get_files_at(cached.get_base_dir())).filter(func(f: String) -> bool: return f.ends_with(".part")), [])
	for how: Array in [["cut", list.slice(0, 12), ""], ["empty", PackedByteArray(), ""], ["cut, as older launchers kept it", list.slice(0, 12), "\"v1\""]]:
		write(cached, how[1])
		if how[2] != "":
			write(cached + ".etag", str(how[2]).to_ascii_buffer())
		r = await ask.call()
		same("a kept one that is %s is asked for anew" % how[0], [r["ok"], FileAccess.get_file_as_bytes(cached) == list], [true, true])
	write(cached, list.slice(0, 12))
	same("and never shown", net.kept_body(site.url("list")).size(), 0)
	write(cached, "{no json".to_ascii_buffer())
	write(cached + ".etag", ("\"v1\"\n" + Net._sum("{no json".to_ascii_buffer())).to_ascii_buffer())
	r = await ask.call()
	same("one that was kept well but can't be read too", [r["ok"], r["data"] is Array], [true, true])
	DirAccess.remove_absolute(cached + ".etag")
	DirAccess.make_dir_absolute(cached + ".part")
	site.says["list"] = Site.answer(200, "[1]".to_ascii_buffer())
	r = await ask.call()
	same("one that can't be kept is shown all the same", [r["ok"], (r["data"] as Array).size()], [true, 1])
	DirAccess.remove_absolute(cached + ".part")


func write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
