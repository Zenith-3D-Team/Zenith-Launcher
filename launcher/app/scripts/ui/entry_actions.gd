extends RefCounted
## What a player can do with one add-on or pack of the catalogue, for its card and its details (ui/shelf.gd): which
## version is there and which is newer, its switch, Install, Update and Uninstall. The questions before a switch and
## before an uninstall are the Add-ons page's too.

const Ui := preload("res://scripts/ui/ui.gd")
const Content := preload("res://scripts/core/content.gd")

const LOCKED := "Zenith is running. Close it first."

## What was done, for whoever shows it: `why` it went wrong ("" when it didn't), and what to say when it went well.
signal done(why: String, good: String)
## Something is under way, or a question was answered with no: what is shown isn't right any more.
signal stale

var app: Control
var part: Object  # core/addons.gd or core/packs.gd
var is_pack := false


func _init(a: Control, p: Object, packs: bool) -> void:
	app = a
	part = p
	is_pack = packs


func locked() -> bool:
	return bool(app.get("zenith").get("locked"))


# --- in words ----------------------------------------------------------------------------------------------------------

## The version that is installed and where it is from, else the one Install would bring. `have`: the installed one, or {}.
func version(e: Dictionary, have: Dictionary) -> String:
	if not have.is_empty():
		return "%s · %s" % [short_version(have), _from(have)] if str(have["version"]) != "" else short_version(have)
	var offered: Dictionary = e["latest"] if not (e["latest"] as Dictionary).is_empty() else _newest(e)  # out, but not for this Zenith
	return "Version %s · %s" % [str(offered["version"]), Ui.size_text(int(offered["size"]))] if not offered.is_empty() else ""


## The installed version, or where it is from when it doesn't say one: a pack may leave it out.
func short_version(have: Dictionary) -> String:
	var from := _from(have)
	return "Version " + str(have["version"]) if str(have["version"]) != "" else from.left(1).to_upper() + from.substr(1)


func _from(have: Dictionary) -> String:
	var came: bool = not bool(have["removable"]) if is_pack else not bool(have["user"])
	return "came with Zenith" if came else "added by you"


## The newest version that is out, whichever Zenith it is for, or {}.
static func _newest(e: Dictionary) -> Dictionary:
	var out := {}
	for v: Dictionary in e["versions"]:
		if out.is_empty() or Content.compare_versions(str(v["version"]), str(out["version"])) > 0:
			out = v
	return out


static func _is_newer(v: Dictionary, have: Dictionary) -> bool:
	return not have.is_empty() and not v.is_empty() and Content.compare_versions(str(v["version"]), str(have["version"])) > 0


## Whether Update would bring a newer one.
func can_update(e: Dictionary, have: Dictionary) -> bool:
	return _is_newer(e["latest"], have)


## "0.8.0 is newer", as the Versions page says it, with what it needs when this Zenith can't use it; or "".
func newer(e: Dictionary, have: Dictionary) -> String:
	if can_update(e, have):
		return "%s is newer" % str(e["latest"]["version"])
	var v := _newest(e)
	if not _is_newer(v, have):
		return ""
	var least := str(v.get("zenith_min", ""))
	return "%s is newer, for %s" % [str(v["version"]), "Zenith %s and newer" % least if least != "" else "another Zenith"]


## On, off or what is in the way.
func state(e: Dictionary, have: Dictionary) -> String:
	if have.is_empty():
		return str(e["why"]) if str(e["why"]) != "" else "Not installed"
	if _too_new(have):
		return "Installed, but " + str(have["problem"]).trim_prefix("it ")
	if str(have["problem"]) != "":
		return "Installed, but broken"
	if have.has("waits_for"):
		return "Installed, waits for its add-on"
	if not bool(have["on"]):
		return "Off"
	for need: Dictionary in have.get("missing", []):
		if str(need["state"]) != "mod":
			return "On, but needs %s" % str(need["name"])
	return "On"


## Nothing is wrong with it but that this Zenith is too old for it (core/addons.gd list()).
static func _too_new(have: Dictionary) -> bool:
	return str(have["problem"]).begins_with("it needs Zenith ")


## The state in a word or two, for the list beside an open entry: "Needs Zenith 0.3.4 or newer", without which one it is now.
func short_state(e: Dictionary, have: Dictionary) -> String:
	if have.is_empty():
		var said := state(e, have)
		return "Not checked yet" if said.begins_with("Press ") else said.get_slice(";", 0)
	if _too_new(have) or str(have["problem"]) == "" and have.has("waits_for"):
		return "Waits"
	if str(have["problem"]) != "":
		return "Broken"
	return "Won't start" if state(e, have).contains(",") else state(e, have)


## Why Zenith doesn't use one that is installed, as a sentence, or "".
static func reason(have: Dictionary) -> String:
	if have.is_empty():
		return ""
	if str(have["problem"]) != "":
		return "Zenith can't use it: %s." % str(have["problem"])
	return "It goes with the add-on %s: Zenith uses it when that is installed and on." % str(have["waits_for"]) if have.has("waits_for") else ""


## The state as a label; what is wrong isn't told by its colour alone.
func state_label(e: Dictionary, have: Dictionary) -> Label:
	var said := state(e, have)
	var color := Ui.GOOD if said == "On" else Ui.WARN if said.begins_with("On,") or said.begins_with("Installed,") else Ui.MUTED
	return Ui.label(said, Ui.SMALL, color, true)


# --- the controls ------------------------------------------------------------------------------------------------------

static func _named(c: Control, key: String) -> Control:
	c.set_meta("focus_key", key)  # (as Shelf.name_control())
	return c


## The switch of an installed one, or null.
func switch_of(e: Dictionary, have: Dictionary) -> CheckButton:
	if have.is_empty() or str(have["problem"]) != "" or have.has("waits_for"):
		return null
	var on := CheckButton.new()
	on.set_pressed_no_signal(bool(have["on"]))
	on.disabled = locked()
	on.tooltip_text = LOCKED if on.disabled else "Switch %s %s" % [str(e["name"]), "off" if bool(have["on"]) else "on"]
	on.accessibility_name = str(e["name"])
	on.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	on.toggled.connect(func(to: bool) -> void: _on_switch(have, to))
	return _named(on, str(e["id"]) + "/on") as CheckButton


## Install or Update, or null when there is nothing to do.
func install_of(e: Dictionary, have: Dictionary) -> Button:
	var latest: Dictionary = e["latest"]
	if latest.is_empty() or not have.is_empty() and not can_update(e, have) and str(have["problem"]) == "":
		return null
	var b := Ui.button("Install" if have.is_empty() else "Update", _on_install.bind(e, have.is_empty()), "go",
		"Version %s, %s" % [str(latest["version"]), Ui.size_text(int(latest["size"]))])
	var busy := bool(part.call("busy", str(e["id"])))
	b.disabled = busy or locked() or is_pack and str(part.call("folder")) == ""
	if busy:
		b.text = "Installing…"
	elif b.disabled:
		b.tooltip_text = LOCKED if locked() else "Install Zenith first."
	b.accessibility_name = "%s, %s" % [b.text, str(e["name"])]
	return _named(b, str(e["id"]) + "/install") as Button


## Uninstall of an installed one, or null. A pack that came with Zenith only switches off.
func uninstall_of(e: Dictionary, have: Dictionary) -> Button:
	if have.is_empty() or is_pack and not bool(have["removable"]):
		return null
	var b := Ui.button("Uninstall", _on_uninstall.bind(e, have), "dark", "Moves it to the recycle bin; asks first")
	b.disabled = locked() or bool(part.call("busy", str(e["id"])))
	if locked():
		b.tooltip_text = LOCKED
	b.accessibility_name = "Uninstall, " + str(e["name"])
	return _named(b, str(e["id"]) + "/uninstall") as Button


# --- what they do ------------------------------------------------------------------------------------------------------

func _on_switch(have: Dictionary, on: bool) -> void:
	if not is_pack and not await may_switch(app, have, on):
		stale.emit()
		return
	done.emit(str(part.call("set_used" if is_pack else "set_on", str(have["id"]), on)), "")


func _on_install(e: Dictionary, fresh: bool) -> void:
	stale.emit()  # shown at the end of the frame, when it is under way: the button says so
	var why: String = await part.call("install", e)
	var good := "%s %s is installed." % [str(e["name"]), str((e["latest"] as Dictionary).get("version", ""))]
	var have: Dictionary = part.call("find", part.call("list"), str(e["id"])) if fresh and is_pack else {}
	if not have.is_empty() and bool(have["on"]):
		good = "%s is installed and on. Its place in the order is under Installed." % str(e["name"])
	elif fresh:  # an add-on, or a pack whose add-on was switched off
		good = "%s is installed and off. Switch it on here." % str(e["name"])
	done.emit(why, good)


func _on_uninstall(e: Dictionary, have: Dictionary) -> void:
	var name := str(have["name"])
	var question := "The pack goes to the recycle bin. %s Zenith uses the next pack that has a model." % Ui.BIN_NOTE if is_pack else uninstall_question(app, have)
	if is_pack and (e["latest"] as Dictionary).is_empty():
		question += "\n\nIt can't be installed again from the launcher yet."
	if await app.call("confirm", "Uninstall %s?" % name, question, "Uninstall", "danger"):
		done.emit(str(part.call("remove" if is_pack else "uninstall", str(have["id"]))), "%s is uninstalled." % name)


## Whether an add-on's switch may be turned: asks before a program of somebody else's is switched on, and before one that
## others need is switched off. `m`: one of core/addons.gd list().
static func may_switch(to: Control, m: Dictionary, on: bool) -> bool:
	if on and not bool(m["models_only"]) and not bool((to.get("addons") as Object).call("is_team", m)):
		var by := "somebody the launcher doesn't know" if str(m["author"]) == "" else str(m["author"])
		return await to.call("confirm", "Switch on %s?" % str(m["name"]),
			"%s is a program made by %s. It runs with the same rights as Zenith: it can read and change your files and use the network. Switch it on only if you trust who made it." % [str(m["name"]), by],
			"Switch on", "normal")
	if not on and not (m["needed_by"] as Array).is_empty():
		return await to.call("confirm", "Switch off %s?" % str(m["name"]),
			"These add-ons need it and won't start without it: %s." % ", ".join(PackedStringArray(m["needed_by"])), "Switch off", "normal")
	return true


## What the question before an add-on is uninstalled says.
static func uninstall_question(to: Control, m: Dictionary) -> String:
	var said := "It goes to the recycle bin. " + Ui.BIN_NOTE
	var addons: Object = to.get("addons")
	var copies: PackedStringArray = addons.call("copies", str(m["id"]))
	if copies.size() > 1:
		said += "\n\nThere are %d copies, and all of them go: %s." % [copies.size(), ", ".join(copies)]
	if bool(m["bundled"]):
		said += " A new version of Zenith leaves it out too. To get it back, choose Install under Official."
	if bool(addons.call("in_other_versions", str(m["id"]))):
		said += " Other Zenith versions on this computer keep their copy, switched off."
	var catalog: Object = to.get("catalog")
	var e: Dictionary = catalog.call("entry", "addon", str(m["id"])) if catalog != null and not bool(m["bundled"]) else {}
	if not e.is_empty() and (e["latest"] as Dictionary).is_empty():
		said += "\n\nIt can't be installed again from the launcher yet."
	said += "\n\nYour worlds aren't touched." if bool(m["models_only"]) else "\n\nIts settings stay, and your worlds aren't touched."
	if not (m["needed_by"] as Array).is_empty():
		said += "\n\nThese add-ons need it and won't start without it: %s." % ", ".join(PackedStringArray(m["needed_by"]))
	return said
