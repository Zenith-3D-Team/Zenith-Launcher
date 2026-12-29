# The packed launcher on a real Linux

**System**: cloud computer, Ubuntu 24.04.5, glibc 2.39, kernel 6.18, 4 processors, 16 GB, no graphics card (Mesa llvmpipe), a screen of its own (Xvfb), no window manager; an ordinary user, not root.
**Commit**: first `2e2fb466e` as expected, the final run `82321a7a` with the repairs below. Launcher 0.3.0, Zenith 0.2.2 and 0.3.3, Factorio 2.1.28 (free server build), Godot 4.8. The package was built here, not on Windows.
**Result**: 108 passed, 5 failed, 2 not run (`linux_trial.py --setup`). The five are checks that want something this computer hasn't got (see "Left"); no step of the packed program failed. The first run, before the repairs: 85 passed, 14 failed, then stopped by hand.

| Step | Result | |
| --- | --- | --- |
| The launcher's checks | 52 of 57 passed | red: `home_test`, two sizes of the guide's pictures, `whole` (735 of 736), `core_test` (300 of 301, green in three repeats) |
| Started from `Zenith Launcher ü/` | passed | window after 0.4 s; a second start hands over to the first; the window's X ends it, code 0 |
| Every page at 1280x800 and 960x620, packed | passed | 20 pictures looked at: no text cut off, no icon missing, one font |
| Dialogs and other states, from the sources | passed after a repair | "Update launcher" was cut off: `linux-trial/update-button-before.png`, `-after.png` |
| Factorio found | passed | in a second Steam library, spaces and an umlaut in its path |
| Zenith 0.2.2 installed, updated to 0.3.3, 0.2.2 removed | passed | the first without any unpacking program; every file as in the download; the old one is in the trash |
| A new world made, played, closed | passed | made after 23 s, in the game after 264 s, closed with code 0, saved. A picture of the drawn world is from the run before (15 minutes); in the final one Zenith still prepared models |
| The launcher's update of itself (`update_trial.py`) | passed, 65 of 65 | killed after each of 13 steps, a new one that ends at once or can't start, a broken download, a folder without write rights, no list (404: nothing is said). Two updates in a row too |
| The update in a window, then a start through the menu entry | passed | the new one opens in the same place, the entry stays valid and starts it: `gio`, `gtk-launch` (GNOME), `kioclient` (KDE), `dex`. Done by hand with a script that isn't in the repository |
| Bug report | passed | neither the user's nor the computer's name nor the home folder in it |
| GitHub's list, asked by the launcher itself | NOT RUN | GitHub's API is closed here for other repositories |
| Zenith's zips against GitHub's published SHA-256 | NOT RUN | the same. Measured, to be compared once: 0.2.2 `793dec41165fc0949073d1886846d8ae82d2f98e6b79ddcf3e90af3ce4ab5fd3`, 0.3.3 `901a81a4693f1b0f62c52959e111c7ad6ea7d5c0fc96fea136e1a64627bd3649` |
| Zenith's own clean end from its menu | NOT RUN | over 8 s without a graphics card, so its own guard ends it (code 9); the launcher rightly calls it no crash |
| A Linux with glibc 2.34 to 2.38 | NOT RUN | none here; the newest function the program wants is of 2.34, as the guide says |

## Repaired on this branch, one commit each

In the launcher, **for Windows too**, each with a test that failed before:

1. **The guide could end the launcher** (signal 11): a page with a figure, just as high as the window, was laid out with and without its scroll bar without end. 4 of 11 tries at 1920x1080, now 0 of 12. The bar's room is always kept (`ui/markdown.gd`).
2. **"Continue" could play an older save**, pressed in the moment between reading the saves and drawing the page (`pages/play.gd`).
3. "Update launcher" and "Restart launcher" were cut off where Factorio's font isn't found: 5 px less beside the words of these two buttons (`ui/ui.gd`, `main.gd`).
4. Factorio's server download has had folders `graphics` since 2.1.28 at the latest and passed for the full game: now `graphics/icons` decides (`core/factorio.gd`).

Only Linux: 5. the menu entry did nothing from a folder with `%` in its name on GNOME and KDE (`core/menu_entry.gd`).

In the trials and tests: Xvfb died in 2 of 4 starts; Zenith filled 13 GB because one of its two shader warm-ups stayed on; "in the game" was read far too late; Zenith's own guard counted as a crash; root and the folder without write rights; `https_proxy` in `new_world_test`; a Windows constant in `test_trial.py`.

## Left, only described

- **Without Factorio's font** Godot's wider one is there: lines under titles take two lines in the smallest window, the guide's first page is 12 px too wide (`linux-trial/fallback-font-title.png`, `-guide.png`). Nothing is lost, but `home_test` and the guide's pictures are red wherever no Factorio is found; on Linux always, because the checks have a home folder of their own. With Factorio's font both are green here. Shipping Titillium Web (OFL) with the launcher would settle it: `app/scripts/ui/ui.gd:160`. The owner decides.
- `whole`: the light in `app/data/zenith_look.json` can only be compared where Factorio's colour tables are, not with the server download (`client/scripts/world/looks.gd:803`).
- Two tests want a worker to take longer than a frame and fail now and then: `core_test.gd:687`, and `worlds_test.gd` "nothing is known yet, and the list waits a moment for it".
- Zenith 0.3.3 showed its loading box half outside a 960x540 window; perhaps only without a window manager.

## Still needs a real desktop with a graphics card

Once by hand, best GNOME and KDE or SteamOS: moving, sizing and minimising the window, Wayland, scaling and a second monitor, the file dialogs, the menu entry with its icon, a video in the browser, Zenith at normal speed with the full game, and one real look for updates at GitHub.
