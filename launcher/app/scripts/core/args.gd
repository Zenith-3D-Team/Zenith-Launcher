extends RefCounted
## The launcher's own command line, after `--`. Tests and screenshots use these to stay away from the player's files:
##   --zenith-user-dir=<dir>   instead of Zenith's user folder (settings.cfg, saves, addons, logs)
##   --pictures-dir=<dir>      instead of the player's Pictures folder
##   --library-dir=<dir>       instead of the folder the launcher installs versions into
##   --config=<file>           instead of user://launcher.cfg
##   --cache-dir=<dir>         instead of user://cache
##   --catalog=<url>           instead of the catalogue address in the launcher's settings
##   --catalog-key=<file>      the public key to check it with, for a catalogue on this computer (http://127.0.0.1:) only
##   --page=<id>               the page to open first
##   --update-check=<file>     only writes its version there and ends: an older launcher asks so (self_update.gd)
##   --one-window              one launcher at a time also without a window
##   --offline                 no request is made, whatever the settings say


static func value(prefix: String, fallback := "") -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return fallback


static func has(flag: String) -> bool:
	return OS.get_cmdline_user_args().has(flag)
