# How the launcher is built

The Zenith launcher starts, updates and sets up Zenith. It is a program of its own: a small Godot 4.8 project in
`launcher/app/`, with nothing shared with `client/` at run time. It works with released versions of Zenith (0.3.3 on)
through what they already offer: their command line, their settings file and their folders.

```
launcher/
  app/                the program (Godot 4.8, GDScript, Compatibility renderer)
    scripts/main.gd   the window: page list, Play, dialogs, messages, downloads; pages reach everything through it (`app`)
    scripts/ui/       ui.gd (the look and the pieces pages are made of), page.gd (what a page is), markdown.gd, guide_page.gd
    scripts/core/     the parts that do the work, none of them draws anything
    scripts/pages/    one script per page
    data/             the settings the Settings page offers, the guide's list and pages, the first catalogue
    tests/            headless tests, and shots.tscn (pictures of every page)
  player/             the program that shows a video in the News page (C++, Windows only)
  hub/                the community catalogue: its format, the tool that checks, signs and builds it, how to host it
  tools/              check.py (every launcher check), package_launcher.py (the download)
  docs/               the launcher's own documentation
```

## Colours

All of them are in `scripts/ui/ui.gd` (`TEXT` and its neighbours, `BOXES`, `BUTTONS`); pages have none of their own. The
launcher is dark and soft: dark greys instead of black, off-white text, Zenith's copper as a muted brown behind what is
chosen and as `ACCENT` for small things only (a switch that is on, a dot, the ring round what has the keyboard).

The light comes from above. What can be read or pressed stands out a little: `scripts/ui/raised.gd` is a box shaded from top
to bottom, with a thin line of light and a soft shadow. Fields, lists and tabs are let into the page instead.
`scripts/ui/ground.gd` draws what the pages stand on. All of it is drawn from plain shapes, again only when something changes
(the Play page's panel while its gears turn), and nothing is loaded for it but the small gradient `assets/glow.tres`.

What one chooses from in a list is a card: at rest, under the mouse, chosen (another ground and a bar at its left, so not told
by colour alone), with the keyboard's ring, switched off (flat and darker). `scripts/ui/item.gd` is one such card with its
title, the smaller print under it and what goes with that; `Ui.panel("card")` and `"card_off"` are for those with switches and
buttons of their own. A list of thousands stays a Godot list, and `scripts/ui/rows.gd` draws the cards behind the rows in sight.

`tests/colours_test.gd` holds that in both directions, with contrast as WCAG 2 counts it: text at least 4.5:1 on everything
it stands on, at the light end of a box and the dark one, rings, icons and what can't be pressed at least 3:1, and nothing
above 12:1; no box or button nearly black, glaring or strongly coloured; boxes close to the page they are on; good, warning
and bad in different hues; and no colour written in a page. The gears on the Play page aren't counted: they stay clear of the
words there (`WORDS` in `stage.gd`). The marks of Discord, GitHub and YouTube keep their owners' colours.

## Rules

1. **Everything sent is visible.** Every request goes through `core/net.gd`: a plain GET, no identifier, nothing uploaded.
   Nothing is asked on its own unless the player chose automatic checks. `core/request.gd` does the asking, on a thread that
   never waits for the server, so a server that goes silent can't hold up the window. A thread whose answer never comes to an
   end is left behind and writes nothing any more. A redirect is followed only to https, and with `same_host` only there.
2. **Nothing downloaded is used unchecked.** Every file has a SHA-256 published apart from it; the catalogue is signed.
3. **Add-ons stay off until the player switches them on.** They are programs with the player's rights. One with a
   `model_pack` and no entry is only models: Zenith runs nothing of it, so there is no question at its switch.
4. **Factorio's folders are only read.** A Zenith that plays a save as it is writes it back itself: the first time with a
   question and a backup, then without (see below). Any other Zenith gets a copy in its own folder, because it would write into what it is given.
5. **No change while Zenith runs.** It keeps its settings file in memory and writes all of it (`zenith.locked`).
6. **The player's files go to the recycle bin,** and only from folders the launcher knows. Where the system has none (a
   network or USB drive) or it is too small, Windows deletes them for good without asking. No world goes with a version:
   `core/removal.gd` looks through the whole folder first, and `installs.remove()` looks again before anything goes.
7. **None of Wube's files are in the launcher** or in anything the catalogue offers.
8. **It starts fast.** At start only the window, the parts and the Play page are made. What a page needs is loaded, read and
   asked for when that page is opened, and long work goes to a worker thread (`Content.off_thread`). `tests/start_test.gd`
   has the list of the scripts that may be there at start and fails when another one is.

## The parts

`main.gd` makes each part in the order of its `PARTS`, sets it as `app.<name>` and calls `setup(app)`. Those in `PARTS_LATER`
(`addons`, `packs`, `docs`, `bug_report`, `worlds`) are made when something first asks for them, on the main thread. A part that needs
the tree extends Node. Functions that wait are awaited. Paths use forward slashes.

| Part | What it offers |
| --- | --- |
| `config` | the launcher's settings: `get_value(section, key)`, `set_value(...)`, `library_dir()` |
| `zenith` | Zenith's `settings.cfg`: `get_value(section, key, fallback)`, `has_value`, `set_value -> bool`, `reset_value -> bool`, `set_values(changes) -> bool` (several in one write; null is the default), `locked` |
| `net` | `fetch(url, manual)`, `fetch_json(url, manual, accept)`, `kept_body(url)`, `download(url, path, size, sha256, title) -> Job` |
| `factorio` | `exe()`, `version()`, `data_dir()`, `fonts_dir()`, `saves_dir()` ("" when there is none), `problem()`, `game_settings()`, `look_again() -> String` (awaited), `choose(control)`, `use(path) -> String`; signal `changed` |
| `installs` | `list()`, `current()`, `select(dir)`, `add_folder(dir) -> String`, `forget(dir)`, `remove(dir, copy_worlds) -> String` (awaited), `rescan()`, `found_elsewhere()`; signal `changed` |
| `releases` | `refresh(manual)` (awaited), `list()`, `newest()`, `update() -> Dictionary`, `install(release) -> String` (awaited), `installing()`, `step`, `job` (its download), `error`; signal `changed` |
| `self_update` | the launcher's own update: `problem(newer)`, `get_ready(newer) -> String` (awaited), `swap(args, let_go, take_back) -> bool` (awaited), `back_to_place(args)`, `look_after()`, `step`, `version`, `error`; signal `changed`. Loaded only when there is a newer launcher or an update left something |
| `saves` | `list()`, `latest()`, `is_world(save)`, `preview(path)`, `backup(path)`, `duplicate`, `rename`, `trash`, `bring_in(path) -> String`, `backups(path)`, `restore(backup)`, `was_played(path)`, `under_way()`, `error`; `backup`, `restore`, `duplicate` and `bring_in` are awaited; signals `changed`, `preview_ready(path)` |
| `worlds` | which world each save is of: `look(saves, all)` (reads what isn't known), `knows(saves)`, `told(saves, joined)`, `small(path)` (a small picture, or null until `pictured`), static `group(saves, joined)`; signals `read`, `pictured(path)` |
| `game` | `start(args := []) -> bool`, `play_save(path)` (awaited), `safe_start()`, `safe_problem()`, `busy_problem()` (why no world can be started now), `new_world(name, preset, seed)`, `join(address)`, `running()`, `in_place()` (whether the version in use plays Factorio's saves as they are); signals `changed`, `ended(code)` |
| `catalog` | `refresh(manual)`, `entries(kind)`, `news()`, `launcher()`, `status()`; signal `changed` |
| `addons` | `list()`, `set_on(id, on)`, `install(entry) -> String`, `uninstall(id)`, `uninstalled()`, `settings()`; signal `changed` |
| `packs` | `list()`, `set_order(ids)`, `set_on(id, on)`, `install(entry) -> String`, `remove(id)`; signal `changed` |
| `docs` | `list()`, `page(id)` (one of Zenith's pages for the version in use, `{}` for a document), `text(id, manual) -> {ok, text, source, error}` (a document; awaited), `installed()`, `search(words)`, `important(words)`, `searchable()`, `url(id)`, `base_url(id)`, `resolve(id, link)` |
| `news` | `items()`, `refresh(manual)` (awaited), `open_videos()`, `unread()`, `is_unread(item)`, `mark_seen()`; signal `changed` |
| `bug_report` | `kinds()` (the logs by what wrote them, with their runs and what can't be read), `files()` (those that go into the zip), `text_of(file)` (as it will be sent), `redact(text)`, `make(details) -> String` (the zip; awaited), `problem`, `issue_url(details, zip_name)`, `issue(details, zip_name) -> {url, cut}` |

What a page can use of `main.gd` besides: `open_page(id, args)`, `ask(...)`, `toast(text, kind)`, `focus_page()` (the keyboard goes
to what the page's `first_focus()` names, else to its first control), `busy(words) -> Callable`, `show_jobs()`, `starting()`.

**One launcher at a time.** Two would undo each other's settings. `core/one_window.gd` listens on a port of `127.0.0.1` made from
the place of the settings file; a second launcher finds it, asks it to come forward and closes. Another program on that port
doesn't keep the launcher shut. `ui/window_place.gd` opens the window where it was closed, if that is still on a screen, and always with
its title bar on it. On X11 the scale is the desktop's (`GDK_SCALE`, `Xft.dpi`), not a sum with the monitor's millimetres.

**Text size.** Plus, minus and Ctrl+0 set `look/text_size`, a percentage of that scale (`ui/text_size.gd` knows the keys and the
steps, `main.gd` applies it). The smallest window grows with it, so a page never has less room than 960x620 at any size, and
sizes for which the screen has no room aren't offered. Plain plus and minus go to the page first: one that needs them takes
them as handled. With Ctrl they are the launcher's everywhere.

**Work off the main thread** goes through `core/work.gd` and nowhere else: `Installs.on_worker()` and `Content.off_thread()` are
its other names. It never uses low priority, because a program that ends while such a task waits for its turn never ends (Godot
4.8, on computers with few threads). `tests/end_test.gd` closes at such a moment, and `check.py` runs it and the suites in
`FEW_THREADS` a second time with four threads.

**Windows and Linux.** Both x64; the other builds are for whoever wants to try. What differs is in the parts themselves, and
takes the system as an argument where a test needs it (`tests/systems_test.gd` is Linux on any PC). On Linux:

- `factorio.gd` looks in the Steam of Flatpak and Snap too and never takes a `factorio.exe`, which Zenith does. So `game.gd` gives
  Zenith the one it found with `--factorio=`, unless the player chose one.
- `releases.gd` unpacks with `unzip` or `bsdtar`, else with Godot's reader, which holds each file in memory whole (Zenith's pack:
  half a GB). Then every program and script gets the right to run again (`give_rights`).
- Godot says that a program was started before the system has looked at it. `game.gd` gives a Zenith without the right to run that
  right, and tells one that was refused (`never_ran`: no log of this start) from one that crashed. Whether one runs is in `/proc`.
- Zenith can end with a code that isn't 0 after a normal end: it stops itself when that takes too long, and 0.3.3's library
  can bring it down at the very last. Zenith writes `[quit] <reason>` first, and an end after that line is no crash for the
  player (`was_asked_to_end`, on every system); `raw_code` still has what the system said.
- `core/menu_entry.gd` is the switch for the applications menu, only in the packed program.
- Godot opens links and folders with `xdg-open` and never hears whether it is there. Its windows are X11's, on Wayland too.

`tools/linux_trial.py` starts the package itself, then presses the buttons of a trial build: it puts `tests/linux_trial.gd` beside
that with an `override.cfg`. The launcher players get reads no such file (`config/disable_project_settings_override` in
`project.godot`), or a file beside it could put a script into it. `package_launcher.py --trial` builds the same source without that line.

**The launcher updates itself** (`core/self_update.gd`; the window's part is in `main.gd`). `releases.launcher()` is the newest one in
the launcher's own repository, `releases.gd` `LAUNCHER_REPO`: the only place that names it. It has something to update with only
when GitHub gives a SHA-256 for a file with exactly the right name and address. The download goes through `net.gd` as Zenith's
does. No script, no other program, no registry and no administrator rights: files are renamed, and the new program is started
with its arguments as a list. A program that runs can be renamed on Windows too, but not deleted.

Everything is in `Zenith-Launcher-update` (the "stage") in the launcher's folder. What is on the disk after each step, and what
happens when the computer goes off or the launcher is ended just then:

| After | In the launcher's folder | Started again |
| --- | --- | --- |
| the download | as it was; the zip is in the cache | the old one. The stage is cleared, the zip is used the next time |
| unpacking | as it was; `update.json` and the new files in the stage. Each file has been compared with `Zenith-Launcher-files.txt` | the same |
| the try | as it was. The new program ran in the stage with `--update-check`, without a window and with folders of its own | the same |
| moving the small files | some are the new ones, theirs before are in `old-version`; the program is the old one | the old one puts them back, and says so |
| moving the old program away | **nothing has the program's name**; the old one is `old-version/<program>` | the player has to start that one: it puts itself back and starts itself there. Two renames in a row, thousandths of a second unless something holds the new file |
| moving the new program there | the new one, whole; the old files in `old-version` | the new one, which goes on as if it had been started by the old one |
| starting it | the same. The old launcher waits up to two minutes for `started.txt`, which the new one writes once it is open; else it puts everything back | the new one |
| `started.txt` | the same; the old launcher has ended | the new one |
| a minute later | the stage goes: the old program first, `update.json` last. By then the new files are on the disk, not only in Windows' memory | the new one, which goes on clearing |

Of what is in the folder only the package's own files are touched: those that `Zenith-Launcher-files.txt` names and that are still
what it says, the program itself, and names nobody else has. A text of the player's with the name of one of them stays, and any
other such file stops the update before it began. Where the program was taken out of its folder there is no list: then only the
program is replaced. Nothing is done behind links and junctions (`is_itself`), and a file is never moved onto another one.

While the program's file is another one, nothing may be loaded out of `res://`, which is in it: `main.gd` stops everything and
covers the window. The port of `one_window.gd` is let go before the new one starts, or that would call the old one forward and end.

macOS, a launcher run from the sources, a folder that can't be written to and one that belongs to the system get **Get launcher**
or the reason, and the page. `tests/update_test.gd` cuts the update off after every step with files that are only said to be
programs; `tools/update_trial.py` does it with real programs, trial builds as `linux_trial.py`'s: the launcher players get has no option for another address.

What can't be put back at once (another program has it open) stays in `old-version`, and is named to the player. The next start
tries again, and until then nothing is cleared and no other update begins. `started.txt` of an earlier update is taken away
before a new one, and the new launcher writes it unless it says its own version already. The waiting counts rounds, not the clock:
a computer that slept hasn't used up the two minutes.

**Writing** the player's files goes through `Paths.write_file()` and `copy_file()`: a file counts as written once it has been
read back. Godot writes a small file only as it closes it and says OK on a full disk too, and then an empty file would take the
place of the good one. `tests/disk_test.gd` cuts files off after Godot has written them.

A power cut can still empty what was just written. So `launcher.cfg` and Zenith's `settings.cfg` keep the file of the last start
beside them (`.launcher-kept`) from the first change on. It is moved there, not copied, since what was written long ago is on the disk. The next start uses it
when the file is empty or can't be read (`Paths.take_kept()`), else deletes it. When Zenith's own spare copy is newer, Zenith does the
repair. A settings file without anything in it counts as damaged, as in Zenith (`Paths.good_cfg()`), and is never written to.

**What moves.** `ui/motion.gd` has every movement (150 to 250 ms; the control itself is in its place from the start, so a click
never waits) and says whether anything may move: not with "Reduce motion", not while the window is hidden or Zenith runs.
`ui/gear.gd` is the turning gear (the one on **Play** turns under the mouse too), `ui/waiting.gd` the gear with words beside it,
shown only after a third of a second, and `ui/stage.gd` the home page's gears. Each stops its `_process` when it has come to rest. `Nav.dot(button, on)` puts the dot for
something new at a page's name, and `Nav.flag()` the "New" of a newer Zenith, with a glow of three seconds every half minute.

**Is there a newer Zenith?** Only `releases.update()` says so, for every place that shows it: newer than the version in use.
`unnoticed()` is whether it may still draw the eye; `notice()` ("Not now", or the Versions page seen) ends that for this version
(`versions/noticed` in the launcher's settings).

Functions returning a String return "" when it went well, else a sentence for the player saying what went wrong and what
to do (`make` returns the zip's path; `bring_in` the path to play, or "" with the sentence in `saves.error`).
`saves.preview` answers null until the picture has been read on another thread; `preview_ready` says when to ask again.

`addons.settings()` (`core/addon_settings.gd`, made at its first use) says what each add-on lets the player set: `update(node)`
(awaited) reads the lists, `of(id, version)` gives `{version, settings, more, fits, in_zenith, puts_back}` or {}. The launcher runs no add-on's code: the
declarations come from the `addon-settings.json` Zenith writes in its user folder, else from `data/addon-settings.json`. They
are untrusted, and `read()` lets through only what a setting can be. `IN_ZENITH` and `PUTS_BACK` name the add-ons that a change
from outside doesn't suit. `ui/fields.gd` makes the rows of both the Settings page
and an add-on's settings.

**The Settings page follows Zenith's settings window.** `data/settings.json` says what each setting is, how far it goes and
what it depends on (its first line explains the words), and `tests/settings_test.gd` compares it with Zenith's scripts. With
`cap` a setting goes no further than another allows: the entity and decorative distances end at the view distance, 32 tiles a
chunk. They follow while it is dragged and are saved with it in one write. A value in the file that is over its limit is shown
as the limit and stays in the file until the view distance changes; a preset's values are saved as they are. `linked` has
the belt item distance, which the page doesn't show: it is lowered with the view distance too, unless Zenith sets it itself.

`news.open_videos()` (`core/videos.gd`, made at its first use, by the News page) has the videos of Zenith's playlist, from
YouTube's public feed or, until that was asked, from `data/videos.json`. The feed is untrusted: a video is an id of eleven
letters with a title, a day and words, and the addresses of its page and its picture are made from the id. While the feed is
out, YouTube's oEmbed names the playlist's newest video, one at a time. The page says that videos may be missing only when
neither has answered for days.

**A video in the News page** is shown by a program of its own, `player/`, because Godot has no browser in it and because what
goes wrong there must not reach the launcher. `core/video_player.gd`, loaded when the first video is pressed, starts
`Zenith-Launcher-Player.exe` with the video's id, the launcher's window and the place of the picture (`ui/video_place.gd`).
The program puts a window with Microsoft's WebView2 there. They talk in lines over its standard input and output: `place x y w
h`, `hide`, `show`, `stop` one way; `ready`, `playing`, `paused`, `ended`, `sound on`, `sound off`, `full on`, `full off`,
`failed <why>` the other.

- Its window lies over everything Godot draws. So the picture isn't in the scrolling text, and the video is hidden and paused
  while a dialog, a message or a menu is over it.
- It ends with its input, with the launcher's window, or when told to, and empties its folder in the cache. A browser part that
  won't end is ended after three seconds, because it holds the folder. When the video can't be stopped the program just goes
  after ten; when it has stopped, a busy computer gets up to a minute for the rest.
- Closing the launcher waits half a second for it at most (`main.gd leave()`, `core/player_program.gd end_all()`), then ends it:
  its window is a child of the launcher's, and Windows would hold the launcher's window back while it hangs. Whatever else
  closes the launcher has to go through `leave()` too.
- `--quiet` starts a video without sound: the first one ever, and one after a video whose sound was off (`news/sound` in the
  launcher's settings file).
- Programs that draw over others, RivaTuner's among them, get into the browser part too and sometimes bring it down in its
  first seconds: two seconds after its start that looks once which protected films it could show, loads Windows' HEVC decoder
  for a moment and with it `dxgi.dll`, and `RTSSHooks64.dll` still reaches into that when it is gone (8 of 190 starts on a
  computer with it). So a crash that early starts the video again, twice at most, with `--again`: without background tasks the
  look doesn't happen. That switch holds back much else, so the first start doesn't have it.
- Only YouTube's embedded player is shown, unchanged, in a page the program makes. That page can't go anywhere else, and hears
  and says only the few words the player needs. Keep it so: no address goes to the program, only an id, checked on both sides.
- When it can't show a video, the launcher says why and opens the browser; not when YouTube can't be reached, as the browser
  couldn't either. With `--offline` it asks before the browser opens.
- Its page has a made-up address that the program itself answers for; the browser part is told that there is no such host, or it
  would ask the DNS server for it. To see all it asks for, start it with `--log-net-log=<file>` in the variable
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`, and bring [PRIVACY.md](PRIVACY.md) up to date.
- `player/build.bat <folder of the unpacked NuGet package Microsoft.Web.WebView2>` builds it into `player/bin/`, with the kit's
  licence beside it; both are in the repository, the kit isn't. `build.bat box` builds a stand-in that asks nobody, for
  `tests/player_shots.tscn`. After a change: `python launcher/player/test_player.py` (no window, no internet), and
  `python tools/release/leak_scan.py launcher/player/bin --local-paths`.

**The home page** (`pages/play.gd`) shows one next step on its stage (`ui/stage.gd`); `_next()` names it. A download that its
stage shows isn't shown a second time in the corner (`shows(job)`).

**The Guide** (`pages/guide.gd`, `core/docs.gd`, `data/guide.json`) has pages and documents. A page is written once, in
`docs/systems/*.html`, which a browser shows too. `tools/guide_pages.py` turns them into `data/guide/*.json`, blocks of text,
tables, keys and figures, and the check "guide pages" fails when the two differ. After a change to a page run it once.

- The marks for the launcher in a page (`data-web`, `<template data-launcher>`, `data-until`, `data-go`, `data-anchor`) are
  explained at the top of the tool. It stops at what the launcher can't show, so nothing gets lost unseen.
- What only a newer Zenith has is marked "Coming in x.y.z" in the page. `docs.gd` leaves the mark out once that version is in
  use, and with it what the version ended (`data-until`).
- `ui/guide_page.gd` makes the controls, on top of `ui/markdown.gd`, which does the documents. `ui/keycap.gd` draws a key,
  `ui/text_table.gd` a table, `ui/guide_figure.gd` a figure (its shapes from the page's SVG, its words in our own typeface).
  A demo that can be tried is in `ui/guide_demos.gd`; the others have a still picture in the page.
- "What you see, and what to do" is made by the tool from every page's list of problems, so it isn't searched as well.
- A page that tells the same as a document takes its place: `also` in `data/guide.json`. Links to the document lead to it.
- `tests/guide_shots.gd` makes pictures of every page from top to bottom, and fails when something is wider than its page.

**Motion** is all in `ui/motion.gd`, and lasts 150 to 250 ms. Things only slide, grow or fade by the offsets Godot draws them
with, so their place and what a click hits never change, and nothing waits for a movement to end. It is off with **Reduce
motion** (by itself when the system asks for less), and while Zenith runs, when nothing in the launcher moves at all.
`ui/gear.gd` is the turning gear, `ui/waiting.gd` the gear with words, shown only when something takes longer than a third of
a second: `busy(words)` puts it into the page's header until the function it returns is called. The gear is the one of
Zenith's logo, by David (Vasillo) and not under the GPL (`assets/branding/README.md`); `tools/gear.py` makes it. Without the
file a plain ring is drawn. On the home page's stage they mesh: `APART` is worked out from its teeth.

**Factorio's saves as they are** (`core/in_place.gd`; Zenith's side is `docs/SAVES-IN-PLACE.md` of the repository). `InPlace.on` is the way back:
false, and every version gets a copy (the guide would have to say so). `applies()` says
yes only when the version can do it, Zenith's `save_mode` isn't `"copy"` and the player's start options name neither another mode
nor another settings file. A settings file that can't be read is a no. Whether a version can is known by its own files
(`able()`): the bridge's `save_back.lua`, and in `Zenith.pck` the file
`data/launcher.json` with `{"options": ["play-in-place"]}`. The pack is the one that counts: an older version unpacked over a newer
one leaves the rest lying there. Nothing is remembered: `game.play_save()` asks again and starts Zenith without waiting in
between, and `game.start()` refuses a save of Factorio's with any other option. The start options (`play_options()`, `new_world_options()`):

| | Played as it is | Copied |
| --- | --- | --- |
| One of Factorio's saves | `--play-in-place=<its own path>`, which a Zenith that doesn't know it ignores | `--menu-launch=<the copy's path>` |
| A new world | `--menu-new=... --new-worlds=factorio --save-mode=in-place` | `--menu-new=...`, and `--saves-dir=` before it when needed |

Both hold Zenith to what was decided here, whatever its settings say by the time it reads them. For that run the setting in
Zenith's own window does nothing. An option of the player's that leads to a world or a page (`WHERE_TO`) is left out when the
start has one of its own, because Zenith takes the first.

Only the folder Zenith itself takes for Factorio's counts (`factorios_dir()`): elsewhere it keeps no untouched copy before its
first write. The last world is the newest of three: a Zenith world's file, the launcher's note of a start, and `last` in Zenith's
`save-choices.json` with that file's time. The time of a file of Factorio's says nothing, because Factorio may have saved it.
`held()` reads what Zenith has in `playing` that may not be in a save. Started with the save's path, Zenith goes on with it or asks. `waits()` says whether Zenith
would still offer any of it: a save with such progress isn't renamed, because Zenith knows it by its place. Of all these files the launcher writes none, but for a renamed save in
Zenith's folder among Factorio's (below); `tests/in_place_test.gd`
compares them before and after everything it offers.

**Worlds that Zenith moved** (`core/moved.gd`; Zenith's side is in `docs/SAVES-IN-PLACE.md` of the repository, "Combining the worlds").
Zenith asks the player and moves its worlds into the folder `Zenith` among Factorio's saves. The launcher never does.

- Every save in that folder is Zenith's own, whatever version is chosen, once Zenith has moved something, was answered, or can do it
  (`combine-saves` in its pack). Before that it is a folder some player made. In `saves.list()` such a save has the source `zenith` and `moved`.
- The launcher's notes by path (played, copies, backups) mean the save that was at that path when they were written. `saves._noted()` finds
  where that one is now in Zenith's list of moves, `saves-moved.json`: the first move from there after the time of the note (`Moved.now_at()`).
  When nothing lies at the old place, it is the last move from there, whatever the times say; a move from later than now has no time.
  Another save that lies there since is another one; `since` in the launcher's settings says when it came. While the list can't be read, no
  note is dropped and no backup is too many.
- A backup is of the save it was noted for, whatever it is called. Only without such a save does its name count, and never for another world
  (the mark in its `level-init.dat`).
- A save renamed there takes along its entries in `save-choices.json`, that list and `zenith-backups.json`, else Zenith would take it for a new
  one. That is the one time the launcher writes them, with Zenith closed. When one can't be read or written the save keeps its name. The rename is
  written down first (`renaming` in the settings), and a launcher that was stopped in the middle ends it when it next reads the list.
- A copy, a restored backup and a rename never replace a file: `Paths.give_name()` has the system do it, which refuses. Godot's own rename
  deletes what has the name.
- `Moved.home()` says where copies and restored backups go. In the old folder they would make Zenith ask again.
- With Zenith's setting "Always play a copy" these worlds are still played themselves (`Moved.plays()`), as in Zenith: only Factorio's own are copied.
- `Moved.unfinished()`: Zenith was stopped while it moved. Nothing of its worlds is changed, and Play starts Zenith without a world.
- The folder `Zenith moved these to Factorio` in the old place has the files from before a copy to another drive. They aren't worlds.

**The Worlds page** (`pages/worlds.gd`; its dialogs are in `pages/world_forms.gd`) shows worlds, and every action means the one save
that is chosen.

- `core/worlds.gd` tells which world a save is of by the checksum of its `level-init.dat`, as Zenith does. It reads the list at
  the end of the zip and the preview picture, and nothing of Factorio's own files. Keep it so. The numbers in that list are
  claims: files, length and place have limits. It reads on a
  worker for 200 ms at a time and keeps the answers and small pictures in the cache folder, `worlds`, by path, time and size.
- Two worlds begun from the same scenario or the same seed and settings can have the same `level-init.dat`, and are one card then. What
  scenario a save is of stands only inside Factorio's own files, which nobody here opens, so they can't be told apart.
- Where Zenith plays Factorio's saves as they are (`game.in_place()`: see above) there is one list, and a world is one card wherever its saves
  lie, also while Zenith moves them. Else Zenith's and Factorio's are two groups, and a world can be in both.
- The first list waits 0.15 s for what is being read, then it has a card for each save. One that is there stays until the new one
  is known. A zip without its end that was changed in the last ten seconds is being written: it is left out and looked at again.
- A world has the name of its newest save that is no autosave. A closed card means its newest save. A chosen save that isn't the newest keeps its world open, so what is chosen can
  always be seen. The choice follows a save that was moved, else it goes to the next one of the world.
- `ui/world_list.gd` has nodes only for what is in sight, and keeps what has the keyboard, or is chosen, at its place on the screen
  when it is filled again. `ui/world_card.gd` is a card or a row, `ui/world_side.gd` the chosen save: its facts scroll, its
  buttons never do.
- `core/world_facts.gd` reads what Zenith notes of a world, `world-facts/<checksum>.json` in its user folder, for the chosen world
  and each time it is shown. Most worlds have no such file, and nothing hints at that. The names in it are anybody's words: plain
  labels only. `core/progress.gd` reads them for all cards, with the pictures of the science packs from the player's Factorio
  (`ui/pack_row.gd` draws them); a mod's packs have no picture and are only counted.
- Folders the player adds (`saves.gd` `folders()`, source "custom") are only read, always played as a copy, never what Continue
  takes, and looked through up to a limit. A zip without a `level-init.dat` in one isn't shown.

The home page takes one save of each world, by the same marks. It loads `core/worlds.gd` once it is on the screen, and only when
there is a world.

**After a crash** the launcher does nothing. Zenith 0.3.4 and newer keeps what its autosaves had and asks at its next start, however it
is started. 0.3.3 doesn't know `playing` and has its autosaves among the saves, where the Worlds page lists them. The launcher
never writes in `playing`.

**A new world, and the mods of one.** What there is to set, the preview and the mods of a save are asked of the player's Factorio, with
what it offers on its command line: `--dump-data`, `--dump-prototype-locale`, `--generate-map-preview`, `--sync-mods`.

- `core/factorio_run.gd` runs it: hidden, one at a time, never beside Zenith, with a config and a mods folder of its own in the cache
  folder, `factorio`. The mods there are hard links and junctions to the player's, taken away one by one, never a folder with what is
  in it. A mod on another drive gets a symbolic link, and where Windows doesn't allow that a copy: only when 1 GB stays free, and
  `tidy()` takes the copies away when the page closes and when the launcher ends or starts (`copies.json` names them). Of the player's Factorio nothing is written.
- Factorio asks the mod portal about a missing mod by itself. Each run gets `https_proxy=http://` for that one process, so nothing
  leaves the computer. The tests look at that.
- `core/map_options.gd` reads the dump in parts (30 MB and more) and makes the two files Factorio takes. The planets' own settings, the
  presets and map types are Factorio's; the settings every map has stand in `ENTRIES`, with Factorio's words and limits. What was
  read is kept by Factorio's version and the mods that are on.
- `core/mod_list.gd` reads each mod's `info.json` for the switches. Factorio has the last word: when it can't load the mods, its own
  sentence is shown.
- `pages/new_world.gd` is the page. Zenith makes the world: it gets one file, `--new-world-file=`, with the settings and the mods.
- `core/world_mods.gd` keeps what is changed for a world in Zenith's user folder, `world-mods/<checksum>.json`, after a backup of the save.
  Zenith does it at the next start of that very save (`docs/SAVES-IN-PLACE.md`). The launcher never writes into a save.
- Both need a Zenith that names `new-world-file` and `world-mods` in its pack.

`tools/worlds_live_check.py` proves it with the real Factorio and this repository's Zenith, without a window.

`tools/real_saves.py` proves how saves are played with the real programs, without a window: this Zenith, the released 0.3.3 and Factorio on made-up
saves, played, killed and taken from one version to the other. It is given the folders of both Zeniths.

**Zenith's own files** are left alone by every action: `*.zenith-part`, and `*.zenith-old`, which can be all there is of a world until
Zenith gives it its name back. While `saves-moving.json` in Zenith's user folder is less than two hours old and the Zenith it names
runs, no world is started, copied or changed and no version removed (`game.moving()`).

**What Zenith is started with** (`game.line_problem()`) is looked at as a whole, the player's own options too. `--menu-launch=`,
`--menu-host=` and `--menu-new=` are resolved as Zenith does, a bare name in the saves folder of that start, and Zenith isn't
started when they lead to Factorio's folder or can't be told, nor with `--play-in-place=` or `--new-worlds=factorio` while saves are
copied. When a setting, an option or an unknown settings file could make Zenith's saves folder Factorio's, `--saves-dir=` with
Zenith's own comes first. It isn't given at every start: it would win over a folder the player chose with an option, and Zenith's
own setting for it would do nothing while it runs.

**Factorio's folder by any name.** `saves.is_factorios()` compares real paths (`Installs.real_path()`), because Factorio's `saves` or
a folder in it can be a link to one that Zenith's setting names. `list()` asks once for each folder and has a file that is reached by two
names once, as Factorio's.

**Removing a version** (`core/removal.gd`, loaded by the Versions page). `look(app, dir)` finds the worlds in the version's
folder: every zip in `server/saves` and `server/data/saves`, where versions before 0.1.3 kept them, and in the folder the saves
setting names, and any zip elsewhere that Factorio saved. Folders are compared with links followed. It answers with a
`problem`, and nothing is removed, when a folder or a zip in there can't be read, when a start option, the server data setting or
anything in Zenith's own folder leads into the version, and when another version in the list is in the same folder. A folder that
may not be read looks empty to `DirAccess.get_files()`: use `listing()`. From the first look to the end `installs.removing()` is
true, and no Zenith is started and no version installed. `take_in()` copies the worlds and compares each copy with its world. A saves setting that points into the
version is put back to the usual folder, after the copying and before the removing. `tests/removal_test.gd` has every case.

**NVIDIA's files for DLSS** (`core/dlss.gd`; its dialog is `ui/dlss_view.gd`, opened by the Settings and the Versions page; only on
Windows x64). NVIDIA's licence doesn't clearly allow a launcher to fetch them, so the player's browser gets `DOWNLOAD`, `net.gd` is
never asked, and no folder is searched: the player chooses the zip. `take(dir, zip)` reads it only when its size and SHA-256 are
those of NVIDIA's release, and takes the files of `sums` out of `bin/x64`. All are written beside their places and checked first, then
get their names; when one can't, those before it go back, and what couldn't is said. The player's own `nvngx_dlss.dll` goes to the bin
first (`core/bin.gd`), or gets the name `.yours`. `Installs.hold_files()` keeps every start, install and removal away meanwhile. `needs()` are the files the version's manifest (`zenith-sl-manifest.txt`)
doesn't name as Zenith's own: three, or one with 0.3.2 and 0.3.3. When Zenith gets a newer Streamline, `RELEASE`, the sums and the
Player's Guide change together. An update copies the files along (`releases.carry_over()`), and `tip()` tells a player with an RTX
card of them once, after an install. `turn_on()` runs only from **Turn on DLSS**, under Zenith's
own question about NVIDIA's updater (`UPDATER`, compared with Zenith's text), and writes what Zenith writes: `dlss_consent` and
`upscaler`. `turn_off()` takes both back. `tests/dlss_test.gd` has
every refusal with a made-up zip; `--nvidia-zip=<file>` tries NVIDIA's own.

**Choosing a file or a folder** goes through `ui/picker.gd`, loaded at its first use. Without a desktop portal (Linux) Godot's own
dialog stands in, and there the folder is chosen instead of the program.

**An add-on's models** are a pack while the add-on is on: `core/packs.gd` lists it as `addon:<id>`, just above Factorio's
pictures until the player moves it, and keeps its place in the saved order while the add-on is off, as Zenith does. A pack in
the models folder that goes with a look (pack.json `"look": "<add-on>/<look>"`) is left out while that add-on is off or not
there, with a Zenith before 0.3.4 too, which lists it itself; but with that one's `look_packs` off a pack that is on is used all
the same, so it stays. Nothing is saved for that: `set_order()` keeps the hidden ones' places, `waiting()` names them for the
line under the lists, and `everything()` has them for the Community tab, each with the add-on it `waits_for`.

**The cards** (`ui/shelf.gd`: Official, Community, Mods) are a grid; an open entry is beside a list of the same entries, or
alone under `ROOMY`. The grid is hidden meanwhile, not made again, so it is where it was. `Ui.open_card()` lies a button under
the whole card: what is on it lets the mouse through, except its own buttons. Versions, state and buttons of an entry, for its
card and its details, come from `ui/entry_actions.gd`, and the questions before a switch or an uninstall too, which the
Installed list asks as well. `tests/shelf_test.gd` uses all of it with a made-up 0.3.3 and 0.3.4.

**Whose an add-on is** (`Shelf.kind_of()`): entries with `team` are under the Add-ons page's **Official**, the others under
**Community**. That tab, and the Model packs page's, have "(WIP)" after their name while nothing is in them.

**Models for Factorio's mods** are catalogue entries of model packs with `made_for`, shown by `ui/shelf.gd` as its kind "mod" in
the Model packs page's **Mods** tab and not among the community's packs. Keep each mod's name, author, licence and page as the
mod portal has them, and the line that the models are unofficial. Their pictures are the packs' own previews, in
`assets/mods/` (`tools/mod_pictures.py`), and are read when the tab is first opened. Their versions aren't in the catalogue: they
are those of the newest release of their one repository (`core/mod_models.gd`), added in `catalog.entries()`, so everything else
treats them as any pack. They need Zenith 0.3.4 (`SINCE`), or what the entry's `zenith_min` says when that is newer. GitHub's SHA-256 stands for them, and no signature of ours; so `packs.gd` `models_problem()` lets
nothing but models, pictures, sounds and text in. They were add-ons before their first release: installing one takes the add-on
of its id out, when that is a zip with models only (`addons.gd` `take_out_models()`), and a zip of the pack that was put in the
models folder by hand (`packs.gd` `_replace()`). A 404 (the repository is private until its first release) is "Not released
yet", never an error. `tests/mod_models_test.gd` has every case.
**New ones**: `catalog.new_mods()` are those that are out, fit, aren't there and were never shown (`packs/seen` in the launcher's
settings, written by `see_mods()` when the Mods tab shows them). It only reads what `mod_models.gd` knows, so it is never a reason
to ask GitHub. The dots at Model packs (`Nav.dot()`) and at its Mods tab and the card on the Play page follow `mods_to_see()`:
new ones, or a player who never opened that tab (`packs/looked`), which needs no answer from GitHub.
`core/game_mods.gd` tells which of the mods the player has, by file names alone.

**A limit for backups** (`saves.gd` `thin_backups()`): only files known by the launcher's own note or `zenith-backups.json` count, by
save file and world, and never the one just made nor those `first_backups()` names. With a backup dated later than now the dates can't be
trusted, and that save's all stay. `core/bin.gd` looks whether a file really went to the bin, and puts it back when it didn't. Its copy is
open while it is needed, so that a second launcher can't take it away; what a launcher that was stopped left gets its name back
when the backups are next listed. The folder also has saves that Zenith rescued, which can be all there is
of a world. `zenith-backups.json` is only read: Zenith drops what is gone from it itself.

**Kinds of bugs**: `bug_report.gd` `ABOUT` has them, each with the logs that tell something about it; `suits()` says whether a file
goes along. What the player ticked or unticked on the page comes before that, whatever kind they choose later.

**The logs on the bug page**: `pages/report_logs.gd` shows one of `bug_report.kinds()`, and always `text_of()`, the copy the zip
would hold; there is no way to the file as it is. Reading, cleaning, `core/log_text.gd` (which lines are errors, what repeats,
the filter, the search) are on a worker; `ui/log_view.gd` draws the rows in sight and nothing else, so a log of 30 MB opens
without holding the window up. Its colours are in `ui/ui.gd` like all others. The last run is looked at once a second while
its tab is open and at its end; a long one less often, so that reading takes a sixth of the time at most. Godot names an old
log after the moment the next run moved it away, so a run began at the time in the name of the one before. Zenith's log
reaches the disk when 4 KB are full or an error comes (`flush_stdout_on_print` is off there, on here), so its last line can be
half of one: that is shown, and is an error or part of a fold only once it is whole.

What repeats is folded by entries, a line or an error with its stack. Two are the same when they differ in nothing but numbers,
times and addresses; another line of a program's file (`main.gd:95`, `:96`) is another error. They are compared as text, not by
a hash. A fold is either a block of up to 32 lines that comes at least three times in a row, or a stretch with nothing in it but
up to eight entries, each there at least three times, in any order; anything else ends it and stays in sight. The steps are
counted and end at 16 for each entry, so a log made for it can't take longer: what is left then isn't folded. `rows()` gives
the page, with every row, its count, its fold and where it came last. A click is one line. A drag follows the mouse's own
events: asked where it is on each picture, it was often elsewhere already, and one click chose a screenful.

**A pack's own picture** on the Model packs page is found by Zenith's rules: `icon_image` in its pack.json, `pack.png` or
`icon.png`, a ground texture or decorative of a pack without models, else the model that stands for it (`icon`, or its first),
drawn once out of sight. `core/pack_pictures.gd` does it on a worker, and keeps what it found at 128 px in the cache folder,
`pack-pictures`, until the pack's file changes. A picture out of Factorio's folder is read anew each time and never kept. A pack only
names a picture: `file_picture()` opens nothing outside Factorio's data folder, `own_pictures()` nothing that isn't in the pack. The
page doesn't wait: `ui/pack_pictures.gd` loads what this needs on a thread, and what draws models only when one has to be drawn.

**The Screenshots page**: `core/captures.gd` finds the screenshots and recordings by the Cinematic camera add-on's two folder
settings and Zenith's own folders, `core/recording.gd` reads a recording's frames, `core/picture.gd` anybody's picture, its size
first. All of it on workers. Those folders are the player's: nothing is written there, no link or junction in them is followed (a
file in OneDrive is marked like a link too, but leads to itself), and in a folder the player chose only what Zenith named counts.

- `ui/card_grid.gd` has nodes for the cards in sight only, and the page makes small pictures for those only, two at a time. 150
  are kept in memory, and 600 in the cache folder, `captures`, by path, time and size.
- `ui/capture_view.gd` plays a recording: up to two frames are made ahead on workers, no larger than they are shown, and one
  that would come too late is left out. It stops when it can't be seen, for a dialog, and while Zenith runs.
- A video is read by the layout of the add-on's `avi_writer.gd`. Its index is used when it leads to frames; without one, as after
  a crash, the frames are gone through one by one. No number in it counts before the file is long enough for it. Numbered
  pictures don't say how fast they were taken, so their times do.
- A recording is deleted as its whole folder, and only when nothing else is in it.

**The model viewer**: `pages/packs.gd` loads `pages/model_viewer.gd` and its parts at their first use. `core/model_catalog.gd`
reads what the packs hold on a worker and is kept until a pack changes; `core/pck.gd` reads single files out of `Zenith.pck`
without mounting it. `core/model_loader.gd` makes a file into a scene, on a worker too. `core/model_choices.gd` has the game's
rules for which pack's model is in use, and writes the choices. The launcher can't load Zenith's scripts, so what it needs of
their tables is copied, and `tests/models_test.gd` compares the copies with `client/`.

**Its look** is that of Zenith's Model packs window for a machine that stands still. The light's numbers are in
`data/zenith_look.json` ("light", as `tools/zenith_models.gd` writes them out of the game: run it again when the game's light
changes). `ui/model_look.gd` makes a file's materials into Zenith's: painted metal or as the file says, tiers, belts, turrets.
`shaders/model.gdshader` does the light, sky and ground too, and gives all of it out in the sun's pass, because the
launcher's renderer adds that pass to the picture only after the colours are made ready for the screen. So there is one light
in the stage, colours reach the shader linear, and the environment has a linear tonemap and no light of its own.
Left out: patches of rust and dust, belts running, and how dark a belt is under its cover. `tests/look_test.gd` compares what
is copied from the game with `client/`.

`core/model_cache.gd` keeps going through the list quick. It loads one model at a time on workers; a click drops whatever else
was being loaded, and once the picked model is shown the next and the previous row are made ready. Pictures are told apart by
what is in them, so one that several models use is unpacked once. Shown models and their pictures are kept up to 256 MB, the
longest unused going first, and all of it goes with the viewer; only the model on show stays while Zenith runs.
`tests/speed_test.gd` counts what is read, unpacked and kept. Nothing is written to the disk for this.

A pack comes from anybody, so a model never goes to Godot's glTF reader as it is. `core/model_loader.gd` checks every number
in the file, reads the data and pictures that belong to the pack itself, and gives Godot one `.glb` that names no other
file, with each list of numbers in a view of its own: Godot copies the whole view for every list it reads. Keep it so.

### Every model whole

A model is **whole** when the viewer shows everything Zenith's own Model packs window shows of it, in the same place. A file
alone is often not enough:

- *How it stands.* Some parts stand right only in the first moment of their clip (a belt's rollers). The game folds a
  waiting turret's head, keeps lamps (`anim_lit_*`) dark, and reaches an inserter's arm out over its pickup.
- *Pieces in files of their own.* A belt, underground belt or splitter has a `-start` and an `-end`, a pipe the endings that
  close its open sides, one of Wube's inserters its arm. A `-wet` part comes with its machine.

`core/model_whole.gd` holds these rules, copied from the game's scripts it names; `core/model_work.gd` loads the pieces, each
through `core/model_loader.gd` like any model, and leaves out one that is missing or damaged. Moving parts switched off puts a
model back to how it stands. An inserter with bones always stands still: its own clip holds the arm straight up.
`data/zenith_look.json` has what only the game can say: where an idle arm's pieces are and their colours, how a turret folds,
and the light's numbers.

**The check** is `tools/check.py --only whole`. `tools/zenith_models.gd` runs in the game's client without a window and writes
down, for every model, its box, how many pieces it has, and which of 16 places along its longest side hold something.
`tests/whole_test.gd` puts each through the launcher's own loading and fails for a place that is empty, one too many, a
different box or number of pieces. It covers the built-in packs; `--packs <folder>` adds the packs in a folder. What the game
said is kept in the temp folder until its scripts, data, library or the packs change. It needs the client imported and says
so when it is skipped.

**When it fails:** the game has a new kind of piece or pose. Find what `client/scripts/ui/factorio/model_preview.gd` adds in
`_try`, and add the same rule to `model_whole.gd`. A piece the game adds outside `_try` must be added to
`tools/zenith_models.gd` first, or the check can't see it. When only `zenith_look.json` is out of date, run
`tools/check.py --sync-look`. A model that must differ goes into `EXCEPTIONS` in the test, with the reason; there is none now.
Not compared: colours, single triangles, and the covers the game's window puts on the open pipe ends of a wet drill, which the
launcher doesn't draw.

An **install** is `{dir, exe, version, channel, managed}`; `managed` ones are in the library folder and may be removed.
A **release** is `{version, title, notes, published (unix), url, prerelease, asset: {name, url, size, sha256}}`.
A **save** is `{path, name, title, modified, size, source: "zenith" | "factorio", under, played, started, in_place}`; `title` is what to
show, so an autosave says which world it is of, and `in_place` that Zenith plays this one of Factorio's as it is. `worlds.told()` adds
`{world, mark, inside, picture, writing}`.
A **catalogue entry** is as in [the catalogue's format](../hub/README.md), with `latest` its newest version that fits.

## The community catalogue

`hub/` turns a folder of reviewed entries into `catalog.json` and its signature. Any place that serves files over HTTPS
can host it. The launcher takes a catalogue from there only when it is signed with a key in `app/data/catalog_key.pub`, so
somebody who gets into the host can't change what players install. There is no key and no host yet. Until there are both,
the launcher refuses every online catalogue and shows the one it ships with.
