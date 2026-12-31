extends RefCounted
## The models for Factorio's mods, from the releases of their one repository: the catalogue's entries with `made_for` have
## their version from here (catalog.gd). A release holds the newest zip of every pack, "<id>_<version>.zip", so one request
## is enough; only the newest finished one counts, and a pack that isn't in it isn't offered.
##
## What is listed is as sure as Zenith's own releases (releases.gd): an address in that repository and the SHA-256 GitHub
## publishes for the file. No signature like the catalogue's says more, so these packs may hold nothing but models (packs.gd
## models_problem()).
##
## A repository that isn't there is no error: it is private until the first release, and nothing is released then.

const Content := preload("res://scripts/core/content.gd")
const Releases := preload("res://scripts/core/releases.gd")

const REPO := "Zenith-3D-Team/Zenith-Mod-Models"  # the one place that names it
const URL := "https://api.github.com/repos/" + REPO + "/releases?per_page=10"
const PAGE := "https://github.com/" + REPO + "/releases/"
const MOST := 256 * 1024 * 1024  # bytes of a zip
const SINCE := "0.3.4"  # the first Zenith that draws them as they are meant; an entry's own zenith_min goes before it

signal changed
signal _answered

var app: Object
var url := URL  # (tests: a server on this computer)
var page := PAGE
var _packs := {}  # an id with _ for - -> its version, as a catalogue entry has them
var _web := ""  # the release's page
var _asking := false
var _asked_manual := false
var _asked_at := 0
var _known := false  # GitHub has answered since the launcher started
var _answer := ""


func setup(a: Object) -> void:
	app = a
	var net: Object = app.get("net")
	var kept: PackedByteArray = net.call("kept_body", url) if net != null else PackedByteArray()
	_take(JSON.parse_string(kept.get_string_from_utf8()) if not kept.is_empty() else null)


func _take(data: Variant) -> void:
	var got := parse(data, page)
	_packs = got["packs"]
	_web = got["url"]


## The version of a pack that is out, or {}. `least`: the first Zenith its entry says it needs, "" for SINCE.
func version_of(id: String, least := "") -> Dictionary:
	var v: Dictionary = _packs.get(id.replace("-", "_"), {})
	if v.is_empty() or least == "" or Content.compare_versions(least, SINCE) <= 0:
		return v
	return v.merged({"zenith_min": least}, true)


## The newest release's page, or "".
func web_page() -> String:
	return _web


## Why a pack has no version, for the player.
func why() -> String:
	var net: Object = app.get("net") if app != null else null
	if not _known and _web == "" and net != null and bool(net.call("allowed", true)) and not bool(net.call("allowed", false)):
		return "Press Check for updates to see if it is out."
	return "Not released yet."


## Asks GitHub; not `manual`: only when the launcher may by itself, and not twice in half an hour. "" or, when the player
## asked, why there is no answer.
func refresh(manual := false) -> String:
	while _asking:  # one request at a time; its answer is this one's too, unless it wasn't allowed to ask and this one is
		await _answered
		if not manual or _asked_manual or _answer == "":
			return _said(manual)
	var net: Object = app.get("net")
	var now := int(Time.get_unix_time_from_system())
	if not manual and (now - _asked_at < Releases.FRESH_FOR or not bool(net.call("allowed", false))):
		return ""
	_asking = true
	_asked_manual = manual
	var r: Dictionary = await net.call("fetch_json", url, manual, Releases.ACCEPT)
	_answer = str(r["error"])
	if int(r["code"]) == 404:  # not there yet, or taken away
		net.call("forget", url)
		_answer = ""
		r = {"ok": true, "data": [], "cached": false}
	if _answer == "" and bool(r["cached"]):
		_answer = "offline"
	if _answer == "":
		_take(r["data"])
		_known = true
	_asked_at = now  # a failure's too: at GitHub's limit, a page that is opened again doesn't ask again
	_asking = false
	changed.emit()
	_answered.emit()
	return _said(manual)


func _said(manual: bool) -> String:
	if not manual or _answer == "":
		return ""
	return "GitHub can't be asked for the newest models right now (%s)." % _answer + (" This is the list from before." if _web != "" else "")


## GitHub's answer: {url: the newest finished release's page, packs: {id: {version, url, sha256, size, released: the day
## this version first came out, zenith_min, changes}}}. A file that isn't a pack's, isn't at that release's own address, is
## too large or has no SHA-256 is left out.
static func parse(data: Variant, at := PAGE) -> Dictionary:
	var out := {"url": "", "packs": {}}
	var newest := ""
	var first := {}  # "<file> <sha256>" -> the day
	for r: Variant in data if data is Array else []:
		var tag := str(r.get("tag_name", "")) if r is Dictionary else ""
		if not _is_tag(tag) or Releases._is(r, "draft") or Releases._is(r, "prerelease") or not str(r.get("html_url", "")).begins_with(at):
			continue
		var packs := _packs_of(r, tag, at)
		var day := str(r.get("published_at", "")).left(10)
		for id: String in packs:
			var same := str(packs[id]["url"]).get_file() + " " + str(packs[id]["sha256"])
			if day.length() == 10 and (not first.has(same) or day < str(first[same])):
				first[same] = day
		if newest == "" or Content.compare_versions(tag, newest) > 0:
			newest = tag
			out = {"url": str(r["html_url"]), "packs": packs}
	for id: String in out["packs"]:
		var v: Dictionary = out["packs"][id]
		v["released"] = first.get(str(v["url"]).get_file() + " " + str(v["sha256"]), "")
	return out


static func _is_tag(tag: String) -> bool:
	return RegEx.create_from_string("^v\\d{1,6}(\\.\\d{1,6}){0,2}$").search(tag) != null


static func _packs_of(release: Dictionary, tag: String, at: String) -> Dictionary:
	var out := {}
	var name := RegEx.create_from_string("^([a-z0-9][a-z0-9_-]*)_(\\d{1,4}(?:\\.\\d{1,4}){1,3})\\.zip$")
	var assets: Variant = release.get("assets")
	for a: Variant in assets if assets is Array else []:
		var m := name.search(str(a.get("name", ""))) if a is Dictionary else null
		if m == null or not Content.valid_id(m.get_string(1)):
			continue
		var asset := Releases._asset(a)
		if str(asset["url"]) != at + "download/" + tag + "/" + m.get_string() or not Releases.is_sum(str(asset["sha256"])) \
				or int(asset["size"]) <= 0 or int(asset["size"]) > MOST:
			continue
		var id := m.get_string(1).replace("-", "_")
		var version := m.get_string(2)
		if not out.has(id) or Content.compare_versions(version, str(out[id]["version"])) > 0:
			out[id] = {"version": version, "url": asset["url"], "sha256": asset["sha256"], "size": asset["size"], "released": "",
				"zenith_min": SINCE, "changes": ""}
	return out
