# Zenith launcher

Installs, updates and starts [Zenith](https://github.com/Zenith-3D-Team/Zenith): pick a world and play, switch add-ons and model packs, find ones the
community made, change settings, read the news and the guide, go back to an older version, report a bug.

It is a program of its own, apart from the game: its own folder, documents, version numbers and downloads. It works with
the released versions of Zenith from 0.3.3 on.

| Folder | What is in it |
| --- | --- |
| `app/` | the program, a Godot 4.8 project |
| `hub/` | the community catalogue: its entries, the tool that checks and signs it, how to host it |
| `tools/` | the checks and the build |
| `docs/` | the launcher's documents |

## Documents

- [Using the launcher](docs/USER-GUIDE.md), for players. The app has a copy, shown on its Guide page.
- [What it asks the internet for](docs/PRIVACY.md)
- [How it is built](docs/ARCHITECTURE.md)
- [Making a release](docs/RELEASING.md)
- [The community catalogue](hub/README.md)

## Run it from the source

With Godot 4.8 (the standard build, not .NET):

```
godot --path launcher/app --import
godot --path launcher/app
```

To try things without touching your own Zenith and launcher files, give it other folders after `--`:

```
godot --path launcher/app -- --zenith-user-dir=<dir> --library-dir=<dir> --config=<dir>/launcher.cfg --cache-dir=<dir> --offline
```

The same options keep a catalogue you host on this computer apart: `--catalog=http://127.0.0.1:<port>/v1/catalog.json` and
`--catalog-key=<file>`. Every option is described in `app/scripts/core/args.gd`.

## Check it

```
python launcher/tools/check.py
```

It compares the launcher with the game's own files, so it runs only where both are: in the repository Zenith is made in, not in
the launcher's own, which has what the build needs.

It runs every test, the catalogue's own, a parse of all scripts and a check that the app's copy of the guide is current.
`--only <words>` runs some of them. `--shots <dir>` also makes a picture of every page and every question, without showing a window.
After a change to `docs/USER-GUIDE.md`, `docs/PRIVACY.md` or one of the pages in `../docs/systems`, run it once with
`--sync-guide`: the app has its own form of them.

`python launcher/tools/trial.py --zip <a Zenith download for Windows> --out <dir>` tries the launcher with a real Zenith
and Factorio: it installs that zip, changes settings and add-ons, makes a world and plays it. Zenith opens on the screen
for about 10 minutes, muted. `--old <an older download>` installs that one first and updates it, and `--packaged` tries the
exported program in place of the sources. All programs get user folders of their own, so nothing of yours is used or changed.

`python3 launcher/tools/linux_trial.py` does it with the Linux package on a Linux, with or without a screen: `--setup` first
installs what a clean Ubuntu 24.04 lacks, `--kit <file>` packs all that such a computer needs into one zip.

## Build it

```
python launcher/tools/package_launcher.py --platform supported
```

The zips are written to `launcher/out/`. Publishing them is described in [Making a release](docs/RELEASING.md).

## Licence

GPL-3.0, as Zenith. The logo, its gear and the icon are by David (Vasillo), used with his permission and not under the GPL; see
[CREDITS.md](../CREDITS.md). Nothing of Factorio's is in the launcher: its typeface is read from the player's own install.
