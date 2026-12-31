# Making a release of the launcher

The launcher has its own version and its own releases, apart from the game's. A new Zenith needs no new launcher.

## The version

`config/version` in `app/project.godot`: three numbers. The last goes up for fixes, the middle one for new things, the
first when an older launcher can no longer be used. The launcher shows it at the bottom left, under Zenith's, and sends it
in its `User-Agent`.

## Build and check

1. Raise the version. Update [USER-GUIDE.md](USER-GUIDE.md) and [PRIVACY.md](PRIVACY.md) where something changed, then
   run `python launcher/tools/check.py --sync-guide`.
2. `python launcher/tools/videos.py`: the list of videos the launcher comes with. After changing an add-on's version in
   `app/data/catalog.json`, also `python launcher/tools/addon_settings.py --clones <folder>`, with the folder that has the
   add-ons' repositories; `addon_settings_test` fails until you do.
   YouTube's feed has only the first 15 videos of the playlist, so the playlist must stay sorted with the newest first.
   `player/bin/` has the Windows package's video player and Microsoft's licence. Only after a change in `player/`:
   build it again ([ARCHITECTURE.md](ARCHITECTURE.md), "A video in the News page") and scan it.
3. `python launcher/tools/check.py` must pass.
4. `python launcher/tools/check.py --shots <dir>` and look at every page and question.
5. `python launcher/tools/package_launcher.py --platform supported`. It needs Godot 4.8 and its export templates,
   and stops when the video player isn't in `player/bin/`. `--without-player` builds the Windows package without it, for
   trying things out: videos open in the browser there, and the last line says so.

The build writes two zips for each system into `launcher/out/` and prints each SHA-256:

- `Zenith-Launcher-<version>-<platform>.zip`, with the folder `Zenith-Launcher-<version>`: what launchers take when they
  update themselves;
- `Zenith-Launcher-<platform>.zip`, the same files in a folder `Zenith-Launcher`: what new players download. An update leaves
  the folder's name as it is, so it has no number to go stale.

It scans the sources and the finished zips for private paths with `tools/release/leak_scan.py`; a hit stops it and deletes
the zip. `--plain <zip> ...` makes only the second kind, from a zip that is there, a published one too.

6. Unpack the Windows zip in an empty folder on a computer that hasn't had the launcher, start it, install a version of
   Zenith and play a world.
7. Do the same with the Linux zip on a Linux computer: `python3 launcher/tools/linux_trial.py --setup` does all of it on a clean
   Ubuntu, also one without a screen, and says what passed. `--kit <file>` here makes the one file such a computer needs;
   it wants the two trial builds of `python launcher/tools/update_trial.py --out <dir> --build linux`, with `--trials <dir>/zips`.
   Then start it once by hand on a real desktop: pictures don't show how a window behaves.

8. The update from the last public version, each time: on Windows, and on Linux when that zip comes too.
   The launcher players get takes no script from outside, so this is done with trial builds of the same sources:
   - in a checkout of the last public version: `python launcher/tools/package_launcher.py --trial <folder>`
   - here: the same, into the same folder
   - `python launcher/tools/update_trial.py --out <new folder> --old <the older zip> --new <the newer zip>
     --public launcher/out/Zenith-Launcher-<version>-windows.zip`

   It lets the old launcher update itself to this one from this computer, without a window, and does the same with everything going
   wrong that can. It also starts the public zip once, and sees that a file beside it changes nothing. `--window` opens the old one, to
   press the button oneself. It must pass before anything is published: a launcher that can't be updated to can't be repaired
   from afar. Before the first release there is no older one: give only `--out`, and it builds all it needs.
   A trial build has `-trial` in its name and "(trial build)" beside its version, and isn't built into `launcher/out/`. Never publish one.

The build refuses a zip that players couldn't use: a program without the right to run, Windows' line ends or files in the
Linux one, or a Godot that needs a newer glibc than the guide says (`GLIBC` in `package_launcher.py`).

`linux-arm64-unsupported`, `windows-arm64-unsupported` and `macos-unsupported` can be built with `--platform`, but
nobody has tried them; they aren't published until somebody has.

## Publish

Nothing is pushed or published without the owner's yes, each time.

**Send in your pack** and the words about it are hidden while `SUBMITTING` in `app/scripts/ui/shelf.gd` is empty. Once
`hub/SUBMITTING.md` can be read by everybody, put its address there and the sentence about it back in `USER-GUIDE.md`.

The launcher has a public repository of its own, `Zenith-3D-Team/Zenith-Launcher`: its source, its documents and its releases.
Zenith's public repository hasn't got `launcher/`. Bug reports go to Zenith's issues.

Before it: the sources of this version have to be on that repository's `main`, because the notes, the README and the launcher
link to its documents there; open the notes' links once. A release for Windows alone has only that zip, and "Installing" in
[USER-GUIDE.md](USER-GUIDE.md) names only what there is.

The tag is `v<version>` there, on a commit that has these sources, and the release is marked as the latest one.

```
gh release create v<version> --repo Zenith-3D-Team/Zenith-Launcher --verify-tag --latest \
  --title "Zenith Launcher <version>" --notes-file <notes> \
  launcher/out/Zenith-Launcher-<version>-windows.zip launcher/out/Zenith-Launcher-<version>-linux.zip \
  launcher/out/Zenith-Launcher-windows.zip launcher/out/Zenith-Launcher-linux.zip
```

Each release of Zenith carries the newest launcher's zips too, all four under the same names
(`gh release download --repo Zenith-3D-Team/Zenith-Launcher --pattern "*.zip"`). A newer launcher in between isn't added to older
pages of Zenith: whoever gets an older one there is told at its first look for updates. Neither the launcher nor Zenith's own
update check takes such a zip for the game.

The notes are [RELEASE-NOTES.md](RELEASE-NOTES.md) without its title. Put the SHA-256 of each zip in them, and link new players to the zips
without a number. Keep them short: a line
for each thing a player notices.

## Tell players

Launchers find a newer one in the list of releases of `Zenith-Launcher` and offer **Update launcher**. That works only with what
the launchers out there look for, so **never change**:

- the repository's owner and name, `Zenith-3D-Team/Zenith-Launcher`. The address is in every launcher, and downloads are taken from
  there only. GitHub passes a renamed one on, but a launcher doesn't take a file from another address, and the old name can be taken
  by somebody else;
- the tag, `v` and three numbers, higher than the last one; no draft and no pre-release;
- the zip's name, `Zenith-Launcher-<version>-windows.zip` or `-linux.zip`, attached to that release. A system without a zip is told
  nothing. The zip without a number beside it is for new players only: launchers don't look at it;
- its SHA-256, which GitHub works out for every file it is given. Without it there is only **Get launcher**, which opens the page;
- one folder in the zip, `Zenith-Launcher-<version>`, without folders in it, and in it the program under its name and
  `Zenith-Launcher-files.txt`, which the build writes and checks;
- the option `--update-check=<file>`, and the folder `Zenith-Launcher-update` with its `started.txt`
  ([ARCHITECTURE.md](ARCHITECTURE.md), "The launcher updates itself").

Never replace a zip of a release that is out: raise the version. A release that must not be used any more is deleted, or a
higher one follows; launchers never go back to a lower one by themselves.

The catalogue's `launcher` entry (`hub/entries/meta.json`) can name one too, once the catalogue has a host; the newer of both
counts. Raise `serial` there and publish the catalogue, as
[the catalogue's document](../hub/README.md) describes, after the release is up.

## Signing

The Windows program isn't signed, so SmartScreen warns about it until enough people have run that exact file, and starts
over with each release. The ways to avoid that:

- **Azure Artifact Signing** (formerly Trusted Signing): a monthly fee and a check of the publisher's identity.
- **SignPath Foundation**: free for open source projects that qualify; the certificate carries the foundation's name, and
  the build has to run on a public build service.
- **An OV or EV certificate**: a yearly fee and an identity check. The certificate shows the owner's checked name, which
  matters to somebody who wants to stay anonymous.

With one of them, sign the exported program before it is zipped, with a time stamp so that it stays valid after the
certificate ends. macOS would need an Apple developer account and notarisation.
