extends VBoxContainer
## A page of the launcher. A page script extends this and fills in build() and shown(); main.gd makes it the first time
## it is opened and keeps it. The header (title, subtitle, buttons on the right) is main.gd's, from these.

const Ui := preload("res://scripts/ui/ui.gd")

## main.gd: its config, net, zenith (settings), installs, game, catalog..., and open_page, toast, confirm, message.
var app: Control
var title := ""
var subtitle := "":
	set(value):
		subtitle = value
		if app != null and app.has_method("refresh_header"):
			app.refresh_header(self)


## Once, before the page is first shown.
func build() -> void:
	pass


## Each time the page is opened; `args` from app.open_page(id, args).
func shown(_args: Dictionary = {}) -> void:
	pass


## The gear in the header turns, with these words, until what this returns is called.
func busy(words: String) -> Callable:
	return app.busy(words) if app.has_method("busy") else func() -> void: pass


## Buttons for the right of the header, made once.
func header_actions() -> Array[Control]:
	return []
