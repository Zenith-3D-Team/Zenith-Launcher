extends Node
## One launcher at a time: two would undo each other's settings and installs. The first listens on a port of this
## computer only, picked by its settings file, so launchers with settings of their own don't meet. A second one finds
## the port taken, asks the first to come forward, and ends.
##
## The first answers from a thread of its own, so it does while it still starts or is busy.

signal asked  # a second launcher was started

const PORTS := 41000
const SPAN := 4000
const ASK := "zenith-launcher: come forward "
const YES := "zenith-launcher: here "
const REACH := 400  # ms to reach the port: it is on this computer
const PATIENCE := 2000  # ms for an answer
const LOOK := 50  # ms between two looks for a call

var _server := TCPServer.new()
var _thread := Thread.new()
var _stop := false
var _mark := ""


static func port_of(file: String) -> int:
	return PORTS + file.to_lower().hash() % SPAN


## Two settings files can have the same port: who has another mark isn't meant.
static func mark_of(file: String) -> String:
	return file.to_lower().sha256_text().left(16) + "\n"


## Is this the only launcher using this settings file? If not, the other one has been asked to come forward. A port that
## something else has taken doesn't keep the launcher from opening. For a node in the tree.
func is_first(file: String) -> bool:
	var port := port_of(file)
	_mark = mark_of(file)
	if _server.listen(port, "127.0.0.1") != OK:
		return not call_other(port, _mark)
	if _thread.start(_answer) != OK:
		_server.stop()
	return true


static func call_other(port: int, mark: String) -> bool:
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host("127.0.0.1", port) != OK:
		return false
	var at := Time.get_ticks_msec()
	while peer.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() - at < REACH:
		OS.delay_msec(5)
		peer.poll()
	return peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and peer.put_data((ASK + mark).to_ascii_buffer()) == OK \
			and _hear(peer, PATIENCE) == YES + mark


## The line that comes within so many ms, or "".
static func _hear(peer: StreamPeerTCP, within: int) -> String:
	var at := Time.get_ticks_msec()
	var said := ""
	while Time.get_ticks_msec() - at < within and said.length() < 100:
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break
		if peer.get_available_bytes() == 0:
			OS.delay_msec(5)
			continue
		said += char(peer.get_u8())
		if said.ends_with("\n"):
			return said
	return ""


func _answer() -> void:
	while not _stop:
		if not _server.is_connection_available():
			OS.delay_msec(LOOK)
			continue
		var peer := _server.take_connection()
		if peer != null and _hear(peer, REACH) == ASK + _mark:
			peer.put_data((YES + _mark).to_ascii_buffer())
			asked.emit.call_deferred()
			OS.delay_msec(LOOK)  # it is read before the line is closed


## Before it is freed: a node can't go while its thread runs.
func _exit_tree() -> void:
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()
	_server.stop()
