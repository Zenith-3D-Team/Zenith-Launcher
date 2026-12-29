extends RefCounted
## Which mods the player's Factorio has, switched on there or not: by the names in its mods folder ("name_1.2.3.zip", or a
## folder with or without the version). Nothing in it is opened, and the names go nowhere.

const MOST := 5000


## {name: true}; {} without a mods folder.
static func names(factorio: Object) -> Dictionary:
	var out := {}
	for dir: String in factorio.call("write_dirs") if factorio != null and factorio.has_method("write_dirs") else []:
		var mods := dir.path_join("mods")
		if not DirAccess.dir_exists_absolute(mods):
			continue
		for file in DirAccess.get_files_at(mods).slice(0, MOST):
			if file.to_lower().ends_with(".zip") and name_of(file.left(-4)) != file.left(-4):
				out[name_of(file.left(-4))] = true
		for folder in DirAccess.get_directories_at(mods).slice(0, MOST):
			if FileAccess.file_exists(mods.path_join(folder).path_join("info.json")):
				out[name_of(folder)] = true
	return out


## "cargo-ships" of "cargo-ships_1.0.4"; a name can have a _ too.
static func name_of(file: String) -> String:
	var at := file.rfind("_")
	return file.left(at) if at > 0 and RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(file.substr(at + 1)) != null else file
