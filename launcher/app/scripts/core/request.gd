extends RefCounted
## One GET, for net.gd: on a thread of its own that never waits for the server but only looks whether something has come,
## so it ends at once when it is told to. Godot's HTTPRequest can't be stopped while a server that went silent keeps the
## connection open. A redirect is followed here too, as every address on the way has to pass url_ok().
##
## Reading an answer's headers or its end, HTTPClient itself doesn't come back while a server goes on sending. Such a thread
## is left behind (`_left`): it writes nothing any more, its connection is cut so that it ends, and then it is let go.

const HOPS := 8  # redirects
const CHUNK := 1024 * 1024  # read at a time at most
const STOP_MS := 200  # the longest stop() waits

static var _left: Array[RefCounted] = []

# What `problem` can be: "quiet", "lost" (or never made), "redirect", "host", "large", "part", "unreadable", "write".
var url := ""
var headers := PackedStringArray()
var takes := {}  # the codes whose answer is read -> the most bytes of it
var file := ""  # where the answer goes: a 206 at its end, any other from its start. "": into `body`
var from := 0  # the first byte asked for: what a 206 has to start with
var same_host := false  # sent on to another one, it isn't asked
var total_ms := 0  # to be done within, 0 no limit
var quiet_ms := 30000  # without anything from the server

var over := false  # set last; read the following only then
var problem := ""
var code := 0
var answered := PackedStringArray()  # its headers
var body := PackedByteArray()
var got := 0  # bytes so far, also while it runs
var alive_ms := 0  # when the thread last came round, also while it runs

var _thread := Thread.new()
var _stop := false
var _began := 0
var _to: FileAccess
var _peer: StreamPeer  # its connection, once the question is sent
var _file := Mutex.new()  # held while `_to` is used, and by stop() when it takes it away


static func url_ok(address: String) -> bool:
	return not _parts(address).is_empty()


## {tls, host, port, path} of an address the launcher may ask: https, or this computer. Empty for any other.
static func _parts(address: String) -> Dictionary:
	var tls := address.begins_with("https://")
	if not tls and not address.begins_with("http://"):
		return {}
	for i in address.length():
		if address.unicode_at(i) < 32:
			return {}
	var rest := address.get_slice("#", 0).substr(8 if tls else 7)
	var end := rest.length()
	for mark in "/?":
		if rest.contains(mark):
			end = mini(end, rest.find(mark))
	var host := rest.left(end)
	var port := host.get_slice(":", 1) if host.contains(":") else "443"
	if host.count(":") > 1 or not port.is_valid_int() or int(port) < 1 or int(port) > 65535 or (not tls and not host.contains(":")):
		return {}
	host = host.get_slice(":", 0)
	if host == "" or host.contains("@") or host.contains("\\") or host.contains(" ") or (not tls and not host in ["127.0.0.1", "localhost"]):
		return {}
	var path := rest.substr(end)
	return {"tls": tls, "host": host, "port": int(port), "path": path if path.begins_with("/") else "/" + path}


## The address `from` sends on to with "Location: `to`".
static func sent_on(from: String, to: String) -> String:
	to = to.strip_edges().replace(" ", "%20")
	var colon := to.find(":")
	var slash := to.find("/")
	if colon > 0 and (slash < 0 or colon < slash) and (to.find("?") < 0 or colon < to.find("?")):
		return to.left(colon).to_lower() + to.substr(colon)
	var scheme := from.get_slice("://", 0) + "://"
	if to.begins_with("//"):
		return scheme + to.substr(2)
	var here := from.get_slice("#", 0).get_slice("?", 0).trim_prefix(scheme)
	var host := here.get_slice("/", 0)
	var path := here.substr(host.length())
	if to == "" or to.begins_with("?") or to.begins_with("#"):
		return scheme + host + (path if path != "" else "/") + to
	var query := to.substr(to.find("?")) if to.contains("?") else ""
	var full := to.get_slice("?", 0)
	if not full.begins_with("/"):
		full = path.left(path.rfind("/") + 1) + full if path != "" else "/" + full
	var out: Array[String] = []
	var steps := full.substr(1).split("/")
	for i in steps.size():
		if steps[i] == "..":
			out.pop_back()
		if not steps[i] in [".", ".."]:
			out.append(steps[i])
		elif i == steps.size() - 1:
			out.append("")
	return scheme + host + "/" + "/".join(out) + query


func start() -> Error:
	left()
	alive_ms = Time.get_ticks_msec()
	return _thread.start(_go)


## Ends it, wherever it is, and waits for that a moment. False when its thread is still busy: then nothing in here is to be
## read, and `file` is free all the same.
func stop() -> bool:
	_stop = true
	var until := Time.get_ticks_msec() + STOP_MS
	while _thread.is_alive() and Time.get_ticks_msec() < until:
		OS.delay_msec(1)
	if not _thread.is_alive():
		if _thread.is_started():
			_thread.wait_to_finish()
		return true
	_close()  # what was written is in the file after this, and _open() and _take() do nothing any more
	var peer: StreamPeer = (_peer as StreamPeerTLS).get_stream() if _peer is StreamPeerTLS else _peer
	if peer is StreamPeerTCP:
		(peer as StreamPeerTCP).disconnect_from_host()  # or it reads on, and keeps all of it, for as long as something comes
	_left.append(self)
	return false


## Lets go of those left behind that have ended; how many haven't.
static func left() -> int:
	for r: RefCounted in _left.duplicate():
		if not (r.get("_thread") as Thread).is_alive():
			(r.get("_thread") as Thread).wait_to_finish()
			_left.erase(r)
	return _left.size()


func header(wanted: String) -> String:
	for h in answered:
		var at := h.find(":")
		if at > 0 and h.left(at).to_lower() == wanted:
			return h.substr(at + 1).strip_edges()
	return ""


# --- on the thread ----------------------------------------------------------------------------------------------------

func _go() -> void:
	_began = Time.get_ticks_msec()
	var at := url
	for hop in HOPS + 1:
		var next := _ask(at)
		if next == "":
			break
		if hop == HOPS or not url_ok(next) or (at.begins_with("https://") and not next.begins_with("https://")):
			problem = "redirect"
			break
		if same_host and (str(_parts(next)["host"]).to_lower() != str(_parts(url)["host"]).to_lower() or _parts(next)["port"] != _parts(url)["port"]):
			problem = "host"
			break
		at = next
	_close()
	if problem == "" and header("content-encoding").to_lower() == "gzip" and file == "" and not body.is_empty():
		_unpack(int(takes.get(code, 0)))
	over = true


func _close() -> void:
	_file.lock()
	if _to != null:
		_to.close()
		_to = null
	_file.unlock()


func _unpack(most: int) -> void:
	var zip := StreamPeerGZIP.new()
	zip.start_decompression(false, CHUNK)
	var out := PackedByteArray()
	var at := 0
	while problem == "" and at < body.size():
		var fed: Array = zip.put_partial_data(body.slice(at, at + CHUNK / 16))
		var some: Array = zip.get_partial_data(zip.get_available_bytes())
		out.append_array(some[1])
		at += int(fed[1])
		if int(fed[0]) != OK or (int(fed[1]) == 0 and (some[1] as PackedByteArray).is_empty()):
			problem = "unreadable"
		elif out.size() > most:
			problem = "large"
	body = out


## Asks one address; answers where it sends on to, "" when it is over.
func _ask(address: String) -> String:
	var to := _parts(address)
	if to.is_empty():
		problem = "redirect"
		return ""
	var http := HTTPClient.new()
	http.read_chunk_size = CHUNK
	if http.connect_to_host(str(to["host"]), int(to["port"]), TLSOptions.client() if to["tls"] else null) != OK:
		problem = "lost"
		return ""
	var sent := false
	var heard := false
	var ends := false  # the server says when the answer is over; without that it is when the connection is closed
	var status := http.get_status()
	var last := Time.get_ticks_msec()
	while not _stop:
		http.poll()
		var now := Time.get_ticks_msec()
		alive_ms = now
		var before := status
		var came := 0
		status = http.get_status()
		if status == HTTPClient.STATUS_CONNECTED and not sent:
			if http.request(HTTPClient.METHOD_GET, str(to["path"]), headers) != OK:
				problem = "lost"
				break
			sent = true
			_peer = http.connection
			continue
		if not heard and http.has_response() and status in [HTTPClient.STATUS_BODY, HTTPClient.STATUS_CONNECTED]:
			heard = true
			code = http.get_response_code()
			answered = http.get_response_headers()
			if code in [301, 302, 303, 307, 308] and header("location") != "":
				http.close()
				return sent_on(address, header("location"))
			if not takes.has(code):
				break
			ends = http.get_response_body_length() >= 0 or http.is_response_chunked()
			problem = _open(http.get_response_body_length())
			if problem != "":
				break
		if status == HTTPClient.STATUS_BODY:
			var bytes := http.read_response_body_chunk()
			came = bytes.size()
			if came > 0 and not _take(bytes):
				break
			status = http.get_status()
		if heard and (status == HTTPClient.STATUS_CONNECTED or (status == HTTPClient.STATUS_DISCONNECTED and not ends)):
			break  # all of it is there
		if not status in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_BODY]:
			problem = "lost"
			break
		if came > 0 or status != before:
			last = now
		elif now - last > quiet_ms:
			problem = "quiet"
			break
		if total_ms > 0 and now - _began > total_ms:
			problem = "quiet"
			break
		if came == 0:
			OS.delay_msec(1)
	http.close()
	if _stop and problem == "":
		problem = "lost"
	return ""


## Before the first byte of an answer said to have `length` (-1: it doesn't say).
func _open(length: int) -> String:
	if length < -1:
		return "unreadable"
	if length > int(takes[code]):
		return "large"
	if file == "":
		return ""
	if code == 206 and not header("content-range").to_lower().replace(" ", "").begins_with("bytes%d-" % from):
		return "part"
	_file.lock()
	if not _stop:
		_to = FileAccess.open(file, FileAccess.READ_WRITE if code == 206 and FileAccess.file_exists(file) else FileAccess.WRITE)
	if _to != null:
		_to.seek_end()
	_file.unlock()
	return "" if _to != null else "write"


func _take(bytes: PackedByteArray) -> bool:
	if got + bytes.size() > int(takes[code]):
		problem = "large"
	elif file == "":
		body.append_array(bytes)
	else:
		_file.lock()
		if _to == null or not _to.store_buffer(bytes):
			problem = "write"
		_file.unlock()
	if problem != "":
		return false
	got += bytes.size()
	return true
