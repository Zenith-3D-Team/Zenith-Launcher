extends SceneTree
## A new world and its mods, without Factorio: a stand-in answers for it. What the switches say of mods that need each other, the
## controls that come from what there is, presets and changes, the preview, the file Zenith gets, and a world's own mods.
## (launcher/tools/worlds_live_check.py does it with the real Factorio.)
##   -s res://tests/new_world_test.gd -- --scratch=<dir> --python=<python> ...   (launcher/tools/check.py gives them)

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const ModList := preload("res://scripts/core/mod_list.gd")
const MapOptions := preload("res://scripts/core/map_options.gd")
const FactorioRun := preload("res://scripts/core/factorio_run.gd")
const WorldMods := preload("res://scripts/core/world_mods.gd")

## Factorio, as far as this needs it: writes down what it was started with, and what the real one writes.
const FAKE := """
import json, os, shutil, sys, time
a = sys.argv[1:]
top = os.path.dirname(a[a.index('--config') + 1])
mods = a[a.index('--mod-directory') + 1]
said = {'args': a, 'way': os.environ.get('https_proxy'), 'mods': json.load(open(mods + '/mod-list.json'))['mods'], 'files': sorted(os.listdir(mods))}
for n in ('map-gen-settings', 'map-settings'):
    if '--' + n in a:
        said[n] = json.load(open(a[a.index('--' + n) + 1]))
with open(top + '/said.jsonl', 'a') as f:
    f.write(json.dumps(said) + '\\n')
out = top + '/script-output'
os.makedirs(out, exist_ok=True)
log = ''
code = 0
if os.path.exists(top + '/slow'):
    time.sleep(60)
if os.path.exists(top + '/bad'):
    log = '   0.500 Error ModManager.cpp:1: Failed to load mod \"Broken\":\\n__broken__/data.lua:1: oops\\n   0.600 Goodbye\\n'
    code = 1
elif '--dump-data' in a:
    shutil.copy(top + '/../fake/data-raw-dump.json', out)
elif '--dump-prototype-locale' in a:
    for f in ('autoplace-control-locale.json', 'space-location-locale.json'):
        shutil.copy(top + '/../fake/' + f, out)
elif '--generate-map-preview' in a:
    shutil.copy(top + '/../fake/map.png', a[a.index('--generate-map-preview') + 1])
elif '--sync-mods' in a:
    json.dump({'mods': [{'name': 'base', 'enabled': True, 'version': '2.1.30'}, {'name': 'big', 'enabled': False, 'version': '1.0.0'}, {'name': 'lib', 'enabled': False, 'version': '2.0.0'}]
        + ([{'name': 'gone', 'enabled': False, 'version': '3.0.0'}] if 'Lost' in a[a.index('--sync-mods') + 1] else [])
        + [{'name': 'space-age', 'enabled': False}]}, open(mods + '/mod-list.json', 'w'))
open(top + '/factorio-current.log', 'w').write(log)
sys.exit(code)
"""

var passed := 0
var failed := 0
var scratch := ""
var main: Control


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _until(what: Callable, seconds := 30.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not what.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _file(path: String, text := "x") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		z.write_file(str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


func _mod(name: String, version: String, needs: Array, of := "2.1") -> void:
	_zip(_theirs().path_join("%s_%s.zip" % [name, version]), {"%s_%s/info.json" % [name, version]: JSON.stringify({"name": name, "version": version, "title": name.capitalize(), "author": "Somebody", "factorio_version": of, "dependencies": needs})})


func _theirs() -> String:
	return scratch.path_join("appdata/Factorio/mods") if OS.get_name() == "Windows" else scratch.path_join("home/.factorio/mods")


func _said() -> Array:
	var out: Array = []
	for line in FileAccess.get_file_as_string(main.factorio_run.dir().path_join("said.jsonl")).split("\n", false):
		out.append(JSON.parse_string(line))
	return out


func _run() -> void:
	scratch = Args.value("--scratch=").replace("\\", "/").trim_suffix("/")
	OS.set_environment("APPDATA", scratch.path_join("appdata"))
	OS.set_environment("HOME", scratch.path_join("home"))
	_mods()
	_settings()
	_setup()
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	root.size = Vector2i(960, 620)
	await _frames()
	while main.dialog_open():
		main.close_dialog()
		await _frames()
	main.factorio_run.start = func(_exe: String, line: PackedStringArray) -> int:
		return OS.create_process(Args.value("--python="), PackedStringArray([scratch.path_join("fake.py")]) + line)
	await _page()
	await _world()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


# --- what the switches go by -------------------------------------------------------------------------------------------

func _some(needs: Dictionary) -> Dictionary:
	var out := {"base": {"version": "2.1.30", "title": "Base", "for": "", "needs": [], "game": true, "fits": true, "stamp": ""}}
	for name: String in needs:
		out[name] = {"version": "1.0.0", "title": name.to_upper(), "for": "2.1", "needs": (needs[name] as Array).map(func(t: String) -> Dictionary: return ModList.parse(t)), "game": false, "fits": true, "stamp": ""}
	return out


func _mods() -> void:
	check(ModList.parse("? some mod >= 1.2.3") == {"name": "some mod", "kind": "may", "op": ">=", "version": "1.2.3"}, "a dependency is read, with a space in the name", ModList.parse("? some mod >= 1.2.3"))
	check(ModList.parse("!x")["kind"] == "clash" and ModList.parse("(?) x")["kind"] == "may" and ModList.parse("~ x")["kind"] == "need" and ModList.parse("+ x")["kind"] == "may", "and its marks")
	check(ModList.newer("1.10.0", "1.9.9") and not ModList.newer("1.0.0", "1.0"), "versions are numbers")
	var mods := _some({"a": ["base >= 2.1", "b", "? c > 1.0.0"], "b": ["d"], "c": ["! d"], "d": [], "e": ["zzz"], "f": ["b >= 2.0"]})
	var on := {"base": true}
	var made: Array = ModList.with("a", on, mods)
	check(made[0].has_all(["base", "a", "b", "d"]) and made[1].size() == 2 and not made[0].has("c"), "what a mod needs goes on with it, all the way", made)
	made = ModList.without("d", made[0], mods)
	check(made[0] == {"base": true} and made[1].size() == 2, "what needs a mod goes off with it", made)
	check(ModList.trouble("c", {"c": true, "d": true}, mods) == "can't run together with D", "a clash is named", ModList.trouble("c", {"c": true, "d": true}, mods))
	check(ModList.trouble("e", {"e": true}, mods).contains("zzz, which isn't in your mods folder"), "one that is missing is named")
	check(ModList.trouble("f", {"f": true, "b": true, "d": true}, mods).contains(">= 2.0, and yours is 1.0.0"), "and a version that is too old")
	check(ModList.trouble("a", {"base": true, "a": true, "b": true, "c": true}, mods).contains("wants > 1.0.0"), "also of an optional one that is on")
	made = ModList.fitting({"base": true, "a": true, "b": true, "d": true, "e": true, "f": true}, mods)
	check(made[0].size() == 4 and made[1].size() == 2, "those that can't run are left out, and only those", made)


# --- the settings ------------------------------------------------------------------------------------------------------

func _settings() -> void:
	var options := {"gen": {"width": 0, "property_expression_names": {}, "autoplace_controls": {"coal": {"size": 1.0}, "tin": {"size": 1.0}}}, "map": {"pollution": {"enabled": true}},
		"presets": [{"name": "default", "gen": {}, "map": {}}, {"name": "rich", "gen": {"autoplace_controls": {"coal": {"size": 2.0}}}, "map": {}}]}
	var rich := MapOptions.preset(options, "rich")
	check(MapOptions.value(rich, "gen/autoplace_controls/coal/size") == 2.0 and MapOptions.value(rich, "gen/autoplace_controls/tin/size") == 1.0, "a preset fills its values over the usual ones")
	var mine := rich.duplicate(true)
	MapOptions.put(mine, "gen/autoplace_controls/tin/size", 3.0)
	MapOptions.put(mine, "gen/width", 500)
	MapOptions.put(mine, MapOptions.MAP_TYPE, "elevation_lakes")
	check(MapOptions.changed(mine, rich).size() == 3, "what was changed is known", MapOptions.changed(mine, rich))
	check(options["gen"]["width"] == 0 and MapOptions.changed(MapOptions.preset(options, "rich"), rich).is_empty(), "and the preset stays as it is")
	var less := rich.duplicate(true)
	less["gen"]["autoplace_controls"].erase("tin")
	var kept := MapOptions.carried(mine, rich, less)
	check(MapOptions.value(kept, "gen/width") == 500 and MapOptions.value(kept, "gen/autoplace_controls/tin") == null and MapOptions.value(kept, MapOptions.MAP_TYPE) == "elevation_lakes", "with other mods the changes stay, but for a resource that is gone", kept)
	for e: Array in MapOptions.ENTRIES:
		if e[4] in ["number", "over"]:
			var mid := (float(e[6]) + float(e[7])) / 2.0
			if absf(MapOptions.shown(e, MapOptions.meant(e, mid)) - mid) > 0.02 * maxf(1.0, mid):
				check(false, "%s goes there and back" % e[3], [mid, MapOptions.shown(e, MapOptions.meant(e, mid))])
	check(MapOptions.exchange(" >>>eNp\n jabc==<<< ") == ">>>eNpjabc==<<<" and MapOptions.exchange("hello") == "", "an exchange string is known by its ends")
	check(FactorioRun.said("   1.000 Info x.cpp:1: hi\n   1.100 Error Util.cpp:5: Bad [color=red]thing[/color]\nmore of it\n   1.200 Goodbye") == "Factorio says: Bad thing\nmore of it", "what Factorio complains about is found in its log",
		FactorioRun.said("   1.000 Info x.cpp:1: hi\n   1.100 Error Util.cpp:5: Bad [color=red]thing[/color]\nmore of it\n   1.200 Goodbye"))


# --- the page ----------------------------------------------------------------------------------------------------------

func _setup() -> void:
	_file(scratch.path_join("fake.py"), FAKE)
	var game := scratch.path_join("factorio")
	_file(game.path_join("bin/x64").path_join("factorio.exe" if OS.get_name() == "Windows" else "factorio"))
	_file(game.path_join("data/base/info.json"), JSON.stringify({"name": "base", "version": "2.1.30", "title": "Base mod"}))
	_file(game.path_join("data/space-age/info.json"), JSON.stringify({"name": "space-age", "version": "2.1.30", "title": "Space Age", "dependencies": ["base >= 2.1.0"]}))
	DirAccess.make_dir_recursive_absolute(game.path_join("data/base/graphics/icons"))
	_file(game.path_join("data/base/locale/en/base.cfg"), "[map-gen-preset-name]\ndefault=Default\nrich=Rich resources\n[map-gen-preset-description]\nrich=Much of everything.\n")
	_file(game.path_join("data/map-gen-settings.example.json"), JSON.stringify({"_comment": "x", "width": 0, "height": 0, "starting_area": 1, "peaceful_mode": false, "autoplace_controls": {"coal": {"size": 1}}, "property_expression_names": {}, "seed": null}))
	_file(game.path_join("data/map-settings.example.json"), JSON.stringify({"pollution": {"enabled": true, "diffusion_ratio": 0.02}, "enemy_expansion": {"enabled": true, "min_expansion_cooldown": 14400, "max_expansion_cooldown": 216000}, "enemy_evolution": {"enabled": true, "time_factor": 0.000004}, "difficulty_settings": {"technology_price_multiplier": 1}}))
	var dump := {"autoplace-control": {"coal": {"category": "resource", "richness": true, "order": "a"}, "unobtainium": {"category": "resource", "richness": true, "order": "b"}, "trees": {"category": "terrain", "order": "c", "can_be_disabled": false}, "enemy-base": {"category": "enemy", "order": "d"}},
		"map-gen-presets": {"default": {"default": {"order": "a", "default": true}, "rich": {"order": "b", "basic_settings": {"autoplace_controls": {"coal": {"size": "very-big"}}}, "advanced_settings": {"pollution": {"enabled": false}}}, "type": "map-gen-presets"}},
		"map-settings": {"map-settings": {"pollution": {"enabled": true}}}, "junk": {"x": {"y": [1, 2]}},
		"noise-expression": {"elevation": {"intended_property": "elevation"}, "elevation_lakes": {"intended_property": "elevation"}, "other": {}},
		"planet": {"nauvis": {"order": "a", "map_gen_settings": {"autoplace_controls": {"coal": {}, "trees": {}, "enemy-base": {}}}}, "vulcanus": {"order": "b", "map_gen_settings": {"autoplace_controls": {"unobtainium": {}}}}}}
	_file(scratch.path_join("cache/fake/data-raw-dump.json"), JSON.stringify(dump, "  ").replace("\": {", "\":\n  {").replace("\n  \"", "\n  \""))
	_file(scratch.path_join("cache/fake/autoplace-control-locale.json"), JSON.stringify({"names": {"coal": "[item=coal] Coal", "unobtainium": "Unobtainium ore", "trees": "Trees", "enemy-base": "Enemy bases"}}))
	_file(scratch.path_join("cache/fake/space-location-locale.json"), JSON.stringify({"names": {"nauvis": "Nauvis", "vulcanus": "Vulcanus"}}))
	var image := Image.create(64, 64, false, Image.FORMAT_RGB8)
	image.fill(Color.ORANGE)
	image.save_png(scratch.path_join("cache/fake/map.png"))
	_mod("lib", "2.0.0", ["base"])
	_mod("lib", "1.0.0", ["base"])
	_mod("big", "1.0.0", ["base", "lib >= 1.5"])
	_mod("old", "1.0.0", ["base"], "2.0")
	_mod("off", "1.0.0", ["base"])
	_file(_theirs().path_join("mod-list.json"), JSON.stringify({"mods": [{"name": "base", "enabled": true}, {"name": "space-age", "enabled": false}, {"name": "off", "enabled": false}]}))
	_file(_theirs().path_join("mod-settings.dat"), "settings")
	_file(Paths.zenith_settings_file(), "[factorio]\n\nexecutable=\"%s\"\n" % game)
	_file(Paths.default_library_dir().path_join("0.3.4").path_join(Paths.program_name()))
	_file(Paths.default_library_dir().path_join("0.3.4/BUILD.json"), JSON.stringify({"version": "0.3.4", "channel": "public"}))
	_file(Paths.default_library_dir().path_join("0.3.4").path_join(Installs.MARKER))
	_file(Paths.default_library_dir().path_join("0.3.4").path_join(InPlace.PART))
	var pack := PCKPacker.new()
	pack.pck_start(Paths.default_library_dir().path_join("0.3.4/Zenith.pck"))
	pack.add_file_from_buffer("res://" + InPlace.SIGN, JSON.stringify({"options": [InPlace.OPTION, InPlace.NEW_WORLD_FILE, InPlace.WORLD_MODS]}).to_utf8_buffer())
	pack.flush()


func _named(under: Node, what: String) -> Control:
	for c: Control in under.find_children("*", "Control", true, false):
		if c.accessibility_name == what and c.is_visible_in_tree():
			return c
	return null


func _page() -> void:
	var list := FileAccess.get_file_as_string(_theirs().path_join("mod-list.json"))
	var had_way := OS.has_environment("https_proxy")  # a computer behind a proxy has one
	var way := OS.get_environment("https_proxy")
	main.open_page("worlds", {"do": "new"})
	await _frames()
	var page: Control = main._pages["worlds"][0]
	var form: Variant = page.get("_form")
	if form == null:
		check(false, "New world opens the page")
		return
	check(await _until(func() -> bool: return form._loading == 0 and (not (form.options as Dictionary).is_empty() or form._wrong != "")), "New world opens the page, and Factorio says what there is", form._wrong)
	check(form._wrong == "", "without a complaint", form._wrong)
	var said := _said()
	check(said.size() == 2, "Factorio is asked once for each of the two lists", said.size())
	var with: Array = said[0]["mods"].filter(func(m: Dictionary) -> bool: return m["enabled"]).map(func(m: Dictionary) -> String: return m["name"])
	with.sort()
	check(with == ["base", "big", "lib"], "the mods that are on in the player's Factorio and can run are the ones it runs with", with)
	check(said[0]["files"].has("big_1.0.0.zip") and said[0]["files"].has("lib_2.0.0.zip") and said[0]["files"].has("mod-settings.dat") and not said[0]["files"].has("off_1.0.0.zip"), "in a folder of the launcher's own", said[0]["files"])
	check(said[0]["way"] == FactorioRun.NO_WAY and OS.has_environment("https_proxy") == had_way and OS.get_environment("https_proxy") == way, "with no way to the internet, for that program only")
	check(FileAccess.get_file_as_string(_theirs().path_join("mod-list.json")) == list, "the player's own list stays as it is")
	check(form._switches._said.text.contains("Old") and form._switches._said.text.contains("2.0"), "one that can't run is named", form._switches._said.text)
	check(_named(form, "Unobtainium ore, Richness") is HSlider, "a mod's resource has its sliders", [form.options.get("controls"), form._list.get_child_count(), form._list.find_children("*", "HSlider", true, false).map(func(x: Control) -> String: return x.accessibility_name)])
	check(_named(form, "Coal, Size").min_value == 0, "and can be left out")
	form.open_tab("Terrain")
	await _frames()
	check(_named(form, "Trees, Coverage").min_value == 1, "what Factorio doesn't leave out can't be left out here")
	check(_named(form, "Map type").item_count == 2, "the map types are Factorio's")
	for tab: String in form._tabs:
		form.open_tab(tab)
		await _frames()
		var over: float = page.get_global_rect().end.y - form._create.get_global_rect().end.y
		check(over >= 0.0 and form.get_combined_minimum_size().x <= page.size.x and form._list.get_global_rect().end.x <= page.get_global_rect().end.x + 1.0, "%s fits into the smallest window" % tab, [over, form.get_combined_minimum_size(), page.size])
	main.saves.changed.emit()
	await _frames(20)
	check(page.get_children().filter(func(c: Node) -> bool: return c is Control and c.visible) == [form], "the worlds don't come up beside it when they are read again")
	form.open_tab("Resources")
	form.choose_preset("rich")
	check(MapOptions.value(form.settings, "gen/autoplace_controls/coal/size") == 2.0 and MapOptions.value(form.settings, "map/pollution/enabled") == false, "a preset fills the values")
	check(form._about.text == "Much of everything.", "and says what it is")
	await _frames()
	_named(form, "Unobtainium ore, Size").value = 0
	check(MapOptions.value(form.settings, "gen/autoplace_controls/unobtainium/size") == 0.0 and form._reset.text == "Reset 1", "a slider changes its setting", form._reset.text)
	form._reset.pressed.emit()
	check(MapOptions.value(form.settings, "gen/autoplace_controls/unobtainium/size") == 1.0 and MapOptions.value(form.settings, "gen/autoplace_controls/coal/size") == 2.0, "Reset goes back to the preset")
	form.open_tab("Advanced")
	await _frames()
	(_named(form, "Map, Width").get_parent() as SpinBox).value = 300
	check(int(MapOptions.value(form.settings, "gen/width")) == 300, "a number changes its setting")
	form.open_tab("Enemy")
	await _frames()
	var far := _named(form, "Enemy expansion, Minimum cooldown").get_parent() as SpinBox
	far.value = 500
	check(far.value == 60.0 and int(MapOptions.value(form.settings, "map/enemy_expansion/min_expansion_cooldown")) == 216000, "a number over the limit is shown as what the world gets", [far.value, MapOptions.value(form.settings, "map/enemy_expansion/min_expansion_cooldown")])
	far.value = 4
	form.open_tab("Advanced")
	await _frames()

	form._seed.text = "5000000000"
	form._seed.text_changed.emit("")
	check(form._create.disabled and form._show_it.disabled and form._why.text.contains("4294967295"), "a seed that isn't one is said")
	form._seed.text = "77"
	form._touched()
	check(await form.preview(), "the preview is made")
	var last: Dictionary = _said()[-1]
	check(last["map-gen-settings"]["width"] == 300.0 and last["map-gen-settings"]["autoplace_controls"]["coal"]["size"] == 2.0 and last["map-settings"]["pollution"]["enabled"] == false
		and last["args"][last["args"].find("--map-gen-seed") + 1] == "77", "with the settings and the seed the world gets")
	check(last["mods"].any(func(m: Dictionary) -> bool: return m["name"] == "big" and m["enabled"]), "and its mods")
	check(form._picture.texture != null and not FileAccess.file_exists(main.factorio_run.dir().path_join("preview.png")) and form._over.text.begins_with("This is"), "it is shown, and no file stays", form._over.text)
	(_named(form, "Map, Width").get_parent() as SpinBox).value = 400
	check(form._over.text.begins_with("Outdated"), "after a change it is outdated", form._over.text)
	form._seed.text = ""
	form._touched()
	check(form._over.text.begins_with("Outdated"), "also with another seed")

	var slow: String = main.factorio_run.dir().path_join("slow")
	_file(slow)
	form._show_it.pressed.emit()
	await _until(func() -> bool: return main.factorio_run._pid > 0)
	var pid: int = main.factorio_run._pid
	check(form._drawing and form._show_it.text == "Cancel" and pid > 0, "while it is made it can be stopped")
	form._show_it.pressed.emit()
	check(await _until(func() -> bool: return not form._drawing and not OS.is_process_running(pid), 10.0), "Cancel ends Factorio")
	form._show_it.pressed.emit()
	await _until(func() -> bool: return main.factorio_run._pid > 0 and main.factorio_run._pid != pid)
	pid = main.factorio_run._pid
	main.open_page("guide")
	check(await _until(func() -> bool: return not OS.is_process_running(pid), 10.0), "and so does another page")
	DirAccess.remove_absolute(slow)
	main.open_page("worlds")
	await _frames()
	check(page.get("_form") == form and int(MapOptions.value(form.settings, "gen/width")) == 400, "back on the page everything is as it was")

	form.open_tab("Mods")
	await _frames()
	(_named(form, "Lib") as BaseButton).button_pressed = false
	check(not form.on.has("lib") and not form.on.has("big") and form._mode.selected == 2, "a switch turns off what needs the mod too, and it is the player's own choice then", form.on)
	(_named(form, "Big") as BaseButton).button_pressed = true
	check(form.on.has("lib") and form._switches._said.text == "Switched on with it: Lib.", "and on what it needs", form._switches._said.text)
	check((_named(form, "Zenith's bridge") as BaseButton).disabled and (_named(form, "Zenith's bridge") as BaseButton).button_pressed, "Zenith's bridge is on and stays on")
	check((_named(form, "Old") as BaseButton).disabled, "a mod for another Factorio can't be turned on")
	await _other_drive(form)
	form._mode.select(1)
	form._mode.item_selected.emit(1)
	check(form.on == {"base": true, "space-age": true}, "None is Factorio and Space Age only", form.on)
	_file(main.factorio_run.dir().path_join("bad"))
	form.open_tab("Resources")
	check(await _until(func() -> bool: return form._wrong != "" and form._loading == 0) and form._wrong.contains("oops") and form._create != null, "mods that Factorio can't load: its own words", form._wrong)
	DirAccess.remove_absolute(main.factorio_run.dir().path_join("bad"))
	check(await form.load_options() and int(MapOptions.value(form.settings, "gen/width")) == 400, "tried again, with the changes kept")

	var ran: Array = []
	main.game.run = func(exe: String, line: PackedStringArray) -> int:
		ran.append([exe] + Array(line))
		return -1
	form._name.text = "My world"
	form._mode.select(2)
	form.on = {"base": true, "big": true, "lib": true}
	form._switches.fill(form.mods, form.on)
	await form.create()
	await _frames()
	var line: Array = ran[0] if not ran.is_empty() else []
	var file: Array = line.filter(func(a: String) -> bool: return a.begins_with("--new-world-file="))
	check(line.any(func(a: String) -> bool: return a.begins_with("--menu-new=My world:default:")) and file.size() == 1, "Create and play starts Zenith with the new world and its file", line)
	if file.size() == 1:
		var got: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(file[0]).get_slice("=", 1)))
		check(got["settings"]["gen"]["width"] == 400.0 and got["settings"]["gen"]["autoplace_controls"]["coal"]["size"] == 2.0 and got["mods"] == {"big": true, "lib": true} and got["exchange"] == "", "in it the settings and exactly these mods", got["mods"])
	if page.get("_form") != null:
		form.close()
	await _frames(12)
	check(page.get("_form") == null and page.get("_new").visible, "after it the worlds are there again")


## Mods that can't be linked: copied when there is room, with a word, and taken away again.
func _other_drive(form: Variant) -> void:
	var run: Node = main.factorio_run
	var mods: String = run.dir().path_join("mods")
	for file in DirAccess.get_files_at(mods):
		DirAccess.remove_absolute(mods.path_join(file))
	FactorioRun.can_link = false
	var words: Array = []
	var listen := func(w: String) -> void: words.append(w)
	run.preparing.connect(listen)
	var room: Callable = FactorioRun.free_room
	FactorioRun.free_room = func(_d: String) -> int: return 1024 * 1024 * 1024
	var got: Dictionary = await run.run(["--sync-mods", "x"], form.on, form.mods)
	check(str(got["why"]).contains("another drive") and str(got["why"]).contains("1.1 GB free") and words.is_empty() and not FileAccess.file_exists(mods.path_join("big_1.0.0.zip")), "without the room nothing is copied, and it is said", got["why"])
	FactorioRun.free_room = room
	got = await run.run(["--generate-map-preview", run.dir().path_join("preview.png")], form.on, form.mods)
	check(got["why"] == "" and words.size() == 2 and words[0].contains("Copying your mods") and FileAccess.get_md5(mods.path_join("big_1.0.0.zip")) == FileAccess.get_md5(_theirs().path_join("big_1.0.0.zip")), "with it they are, with a word", [got["why"], words])
	got = await run.run(["--generate-map-preview", run.dir().path_join("preview.png")], form.on, form.mods)
	check(got["why"] == "" and words.size() == 2, "only once", words)
	await run.tidy()
	check(not FileAccess.file_exists(mods.path_join("big_1.0.0.zip")) and not FileAccess.file_exists(run.dir().path_join("copies.json")) and FileAccess.file_exists(_theirs().path_join("big_1.0.0.zip")), "afterwards the copies are gone, and the player's mods aren't")
	run.stop()
	var stopped: Array = []
	var stop := func(_w: String) -> void:
		stopped.append(1)
		run.stop()
	run.preparing.connect(stop)
	got = await run.run(["--generate-map-preview", run.dir().path_join("preview.png")], form.on, form.mods)
	check(got["why"] == FactorioRun.STOPPED and not FileAccess.file_exists(mods.path_join("big_1.0.0.zip")), "Cancel ends the copying", got["why"])
	run.preparing.disconnect(stop)
	run.preparing.disconnect(listen)
	await run.tidy()
	FactorioRun.can_link = true


# --- a world's mods ----------------------------------------------------------------------------------------------------

func _save(name: String) -> String:
	var path: String = main.saves.zenith_dir().path_join(name + ".zip")
	_zip(path, {name + "/level-init.dat": "world of " + name, name + "/level.dat0": "map"})
	return path


func _button(text: String) -> Button:
	for b: Button in main._dialogs.find_children("*", "Button", true, false):
		if b.text == text and b.is_visible_in_tree():
			return b
	return null


func _world() -> void:
	var path := _save("Mine")
	var lost := _save("Lost")
	main.saves.changed.emit()
	await _frames()
	var page: Control = main._pages["worlds"][0]
	var of: Dictionary = await WorldMods.read(main, path)
	check(of["why"] == "" and of["has"] == {"base": true, "big": true, "lib": true} and of["missing"].is_empty(), "a world's mods are read out of its save", of.get("has"))
	var last: Dictionary = _said()[-1]
	check(last["args"].has("--sync-mods") and last["way"] == FactorioRun.NO_WAY and not last["files"].any(func(f: String) -> bool: return f.ends_with(".zip")), "with an empty mods folder and no way to the internet", last["files"])
	var bad: Dictionary = await WorldMods.read(main, lost)
	check(bad["missing"].keys() == ["gone"], "a missing one is named", bad["missing"])

	var before := FileAccess.get_md5(path)
	var forms: Object = page.get("_forms")
	var save: Dictionary = main.saves.list().filter(func(s: Dictionary) -> bool: return s["path"] == path)[0]
	save["title"] = "Mine"
	forms.mods(save)
	check(await _until(func() -> bool: return main.dialog_open()), "Mods on a world shows them")
	var dialog: Node = main._dialogs.get_child(-1)
	check((_named(dialog, "Big") as BaseButton).button_pressed and not (_named(dialog, "Off") as BaseButton).button_pressed, "with what it uses now")
	(_named(dialog, "Big") as BaseButton).button_pressed = false
	check(forms._what_goes(["big"]) == "" and forms._what_goes(["space-age"]).contains("all planets but Nauvis") and forms._what_goes(["space-age"]).contains("platforms") and forms._what_goes(["quality", "elevated-rails"]).contains("rails"), "of Factorio's own mods it is said what goes")
	(_named(dialog, "Off") as BaseButton).button_pressed = true
	_button("Save").pressed.emit()
	check(await _until(func() -> bool: return _button("Back up and turn off") != null, 5.0), "turning one off is asked about first")
	var words := " ".join(main._dialogs.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(words.contains("Big will be off") and words.contains("disappears") and words.contains("backup"), "with its name and what goes", words)
	check(main.saves.backups(path).is_empty() and not FileAccess.file_exists(WorldMods.file_of(of["mark"])), "before the answer nothing is done")
	_button("Back up and turn off").pressed.emit()
	await _until(func() -> bool: return FileAccess.file_exists(WorldMods.file_of(of["mark"])), 10.0)
	check(main.saves.backups(path).size() == 1, "the save is backed up")
	var kept: String = main.saves.backups(path)[0]["path"]
	for i in 3:
		await main.saves.backup(path)
	var over: Array = await main.saves.over_limit(1)
	check(over.size() == 2 and not over.has(kept), "that backup stays when only the newest are kept", over)
	check(WorldMods.waiting(of["mark"], path) == {"big": false, "off": true}, "the change waits for the next start", WorldMods.waiting(of["mark"], path))
	check(FileAccess.get_md5(path) == before, "and the save itself is as it was")
	of = await WorldMods.read(main, path)
	check(of["on"] == {"base": true, "lib": true, "off": true}, "the list shows what waits", of["on"])
	var packs: Dictionary = InPlace._packs.duplicate()
	for key: String in packs:
		InPlace._packs[key] = [InPlace.OPTION]
	forms.show_mods(save, of)
	await _frames()
	dialog = main._dialogs.get_child(-1)
	check((_named(dialog, "Big") as BaseButton).button_pressed and not (_named(dialog, "Off") as BaseButton).button_pressed, "with an older Zenith, which doesn't do it, what the world has")
	main.close_dialog()
	InPlace._packs = packs
	await _frames(12)

	# Stopped by another page: nothing red.
	var toasts: int = main._toasts.get_child_count()
	_zip(path.get_base_dir().path_join("Slow.zip"), {"Slow/level-init.dat": "slow world", "Slow/level.dat0": "map"})
	_file(main.factorio_run.dir().path_join("slow"))
	forms.mods({"path": path.get_base_dir().path_join("Slow.zip"), "title": "Slow"})
	await _until(func() -> bool: return main.factorio_run._pid > 0)
	main.factorio_run.stop()
	await _until(func() -> bool: return not forms._reading)
	await _frames()
	check(main._toasts.get_child_count() == toasts and not main.dialog_open(), "when it is stopped nothing is said")
	DirAccess.remove_absolute(main.factorio_run.dir().path_join("slow"))

	await _frames(12)
	var to := path.get_base_dir().path_join("Renamed.zip")
	check(main.saves.rename(path, "Renamed") == "" and WorldMods.waiting(of["mark"], to) == {"big": false, "off": true}, "another name takes it along")
	of = await WorldMods.read(main, to)
	_zip(to, {"Mine/level-init.dat": "world of Mine", "Mine/level.dat0": "map, played on"})
	check(WorldMods.waiting(of["mark"], to).is_empty(), "a save written since is left alone")
	check((await WorldMods.save(main, to, of, {"base": true})).contains("was written"), "and no old list is put on it")

	# Zenith was ended while it played this save, and has more of it than the save: nothing changes.
	of = await WorldMods.read(main, to)
	var playing: String = InPlace.data_dir(main).path_join("playing")
	_file(playing.path_join("world.json"), JSON.stringify({"path": to, "began": int(Time.get_unix_time_from_system()) - 100}))
	_zip(playing.path_join("_autosave1.zip"), {"Mine/level-init.dat": "world of Mine", "Mine/level.dat0": "the evening"})
	var many: int = main.saves.backups(to).size()
	var held := FileAccess.get_file_as_string(WorldMods.file_of(of["mark"]))
	var newer: String = await WorldMods.save(main, to, of, {"base": true})
	check(newer.contains("newer progress") and main.saves.backups(to).size() == many and FileAccess.get_file_as_string(WorldMods.file_of(of["mark"])) == held, "with progress that isn't in the save yet nothing is changed", newer)
	DirAccess.remove_absolute(playing.path_join("_autosave1.zip"))
	DirAccess.remove_absolute(playing.path_join("world.json"))

	# A backup that can't be made: nothing changes.
	of = await WorldMods.read(main, to)
	var note := FileAccess.get_file_as_string(WorldMods.file_of(of["mark"]))
	var folder: String = main.saves.backups_dir()
	DirAccess.rename_absolute(folder, folder + "-away")
	_file(folder)
	var no: String = await WorldMods.save(main, to, of, {"base": true})
	check(no.contains("Nothing was changed") and FileAccess.get_file_as_string(WorldMods.file_of(of["mark"])) == note, "without a backup nothing is changed", no)
	DirAccess.remove_absolute(folder)
	DirAccess.rename_absolute(folder + "-away", folder)
