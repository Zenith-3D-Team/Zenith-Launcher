extends SceneTree
## A pack that has only the list of what this repository's Zenith knows (client/data/launcher.json), for tools/worlds_live_check.py:
##   -s res://tests/worlds_live_pack.gd -- --out=<Zenith.pck> --sign=<launcher.json>

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")


func _initialize() -> void:
	var pack := PCKPacker.new()
	pack.pck_start(Args.value("--out="))
	pack.add_file_from_buffer("res://" + InPlace.SIGN, FileAccess.get_file_as_bytes(Args.value("--sign=")))
	pack.flush()
	quit()
