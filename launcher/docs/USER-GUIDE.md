# The Zenith launcher

The launcher installs Zenith, keeps it up to date and starts it, with your worlds, add-ons, model packs and settings in
one window. Zenith is a 3D client for Factorio 2.1. You need your own copy of Factorio.

## Installing

1. Download `Zenith-Launcher-windows.zip` (or `-linux.zip`) from
   [the launcher's page](https://github.com/Zenith-3D-Team/Zenith-Launcher/releases/latest). Zenith's own releases have it too.
2. Unpack it anywhere you like.
3. Run `Zenith-Launcher.exe`, or `Zenith-Launcher.x86_64` on Linux.

Windows may say that it doesn't know the program, because it isn't signed. Choose **More info**, then **Run anyway**. The
SHA-256 of each zip is on the release's page if you want to check yours.

It is for 64 bit PCs with an Intel or AMD processor:

- **Windows 10 or 11.** It has been tried on Windows 11.
- **Linux** with glibc 2.34 or newer, as Zenith itself: Ubuntu 22.04, Debian 12, Fedora 35, SteamOS 3 and later ones. The Linux
  version has been tried less than the Windows one.

On Linux, **Settings, Launcher, Show in the applications menu** puts the launcher beside your other programs.

## The first start

The launcher asks once whether it may check for updates by itself. Whatever you choose, nothing about you is sent, and
nothing is installed until you press a button. You can change it later in **Settings, Launcher**.

Then press **Install** on the **Play** page. The launcher downloads the newest version (about 1 GB), checks that the file is
the one that was published, and unpacks it. It needs about 2.5 GB free while it installs.

If the launcher has found an older Zenith, press **Update to** with the new number: your worlds and settings stay, the model packs
and add-ons you put into the old folder are copied along, and that folder stays as it is. **Keep** goes on with the old one. When
yours is the newest already, press **Use that one**. When the launcher hasn't found it, press **I have it already** and choose the
folder you unpacked it into. Zenith stays there, and the launcher never removes it. Installing or removing a model pack does change the `models` folder in
it, as that is where Zenith looks for packs. An older version is on the **Versions** page. **Add an existing folder** there adds
a copy of Zenith that you unpacked yourself.

Zenith finds Factorio by itself in most cases. When it doesn't, the **Play** page says so: press **Choose Factorio** there
and choose Factorio's program: `factorio.exe` in its `bin\x64` folder, on Linux `factorio` in `bin/x64`. Folders that begin
with a dot, such as Steam's, are hidden there: Ctrl+H shows them. It can be changed later in
**Settings, Factorio and saves, Factorio install**. When the launcher couldn't use your Factorio, it looks again when you come
back to its window.

On Linux the launcher looks in Steam's libraries, also those of a Steam from Flatpak or Snap, and in the usual folders for
Factorio's own download. Zenith needs Factorio for Linux: one for Windows that Steam runs through Proton can't be used.

## Play

The green **Play** button at the bottom left starts Zenith at its main menu, from any page. The **Play** page has the
quicker ways:

- **Continue** goes straight into the world you played last.
- **New world** makes one, with everything Factorio's own map generator has, a preview and the mods you want in it. See
  [New worlds](#new-worlds).
- **Factorio saves** lists the saves of your own Factorio.
- **Connect to address** joins a Factorio server on another computer that runs Zenith's relay, a small helper program. A
  friend's game is joined another way: see [Play with friends](#play-with-friends).

**Safe start** on the **Report a bug** page starts Zenith without add-ons and without any pack from its `models` folder,
for finding out whether one of them causes a problem. The Zenith model pack is left out too, so many things look simpler.
Nothing is switched off for good. It needs Zenith 0.3.2 or newer. When Zenith closed unexpectedly, the **Play** page offers
it too.

While Zenith runs, the launcher can't change its settings, add-ons or worlds, because Zenith would write over the changes.
Close Zenith first.

## Play with friends

One of you hosts the game from Zenith, and the others join it from Factorio:

1. Press **Play**, then choose **Multiplayer**, **Host new game** or **Host saved game** in Zenith.
2. Your friends start their own Factorio and choose **Multiplayer**, **Connect to address**. They write your computer's
   address and the port shown, normally `34197`.
3. They need the same mods as you, **Zenith Bridge** among them. [Playing with others](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/USER-GUIDE.md#play-with-friends)
   says how they get it, and what to try when they can't connect.

Set a password when you host for friends outside your home. Without one anybody who finds the port can join.

**Connect to address** on the **Worlds** page is for something else: a Factorio server on another computer that runs Zenith's
relay beside it, normally at port `34200`. [Playing with others](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/RUNNING.md#server-on-another-pc) says how to set one up.
It works in your home network and over a VPN such as Tailscale. It isn't encrypted, so don't use it over the internet: for an
address there the launcher warns you each time and asks whether you want to go on.

## Worlds

**Worlds** has one card for each of your worlds, the one saved last on top, however many saves you have of it: its picture, its name,
and how many saves there are. The name is that of its newest save that isn't an autosave. Two saves are of the same world when
they began as the same map, whatever they are called.

- Choose a world to see more of it and what you can do. That is about its newest save, and **Play** says which one it is.
- Press it again, or press the arrow at its right, to see all its saves, and choose another one. With the keyboard, Right opens a
  world, Left closes it, and Enter does what a click does.
- The search looks through the names of the saves too, and opens the world a save is in.
- At the right is what is known for sure: how many saves the world has and the date of the oldest one that is left. When Zenith has noted more about a world, such as the time played, that is there as well, with the
  day it is from.
- From Zenith 0.3.4 on, a world you have played in Zenith also shows its science packs: those that something was researched with
  are on its card, and beside it all there are, the others faint. Achievements aren't shown, because Factorio tells no mod which
  ones you have.

Everything you do is done to the one save you chose, never to all saves of a world.

To know which saves belong together, the launcher reads the list of files in each save and its preview picture, and nothing else
of it. The first time that takes a moment when there are hundreds. A save that is being written shows once it is whole.

**Zenith** and **Factorio** beside the search show the saves of one of the two: Zenith's are in `saves` in
[Zenith's folder](#where-the-files-are), and in the folder `Zenith` among Factorio's [once Zenith has moved them](#when-zenith-has-moved-your-worlds); the others are Factorio's own.

**Save folders** adds other folders with Factorio saves, for instance one with backups. Their saves are in the list too, and under
**Custom**, which is there once you have added a folder. The launcher only reads these folders, and Zenith plays a copy of a save in
there. It looks three folders deep. A folder on a drive that isn't connected stays on the list.

From Zenith 0.3.4 on, a Factorio save is played as that world:

- Saving in Zenith goes back into the same save. Before the first time Zenith keeps a copy of the save as it was, under
  **Backups**. For a Factorio save it tells you so once; for a world from an older Zenith it doesn't ask. After that Save just saves. The launcher itself never changes a Factorio save.
- Zenith still asks when something would be lost: when the save was changed outside Zenith while you played, or when another
  world is in its place. If you want a question and a backup at each save, set **Back up before saving** to **Every time** in Zenith's
  Settings, Factorio install.
- Don't have the same save open in Factorio and Zenith at the same time. Whoever saves last overwrites the other.
- One of Factorio's own autosaves stays as it is: saving asks for a name.
- **New world** makes the world among Factorio's saves, so you find it in Factorio too.
- A copy you played before, with an older Zenith or launcher, stays a save of its own among Zenith's.

With Zenith 0.3.3 a Factorio save is never changed: the launcher copies it into Zenith's folder, Zenith plays the copy, and the
button says **Play a copy**. Zenith's saves come first in the list then, and Factorio's under them. A world made with Zenith 0.3.4
is played as a copy too: from then on the two go on separately, and the page says so. It is the same in a newer Zenith when
**Factorio's saves** in its Settings, Factorio install, is set to **Always play a copy**, or with the start option `--save-mode=copy`.
Your worlds in the folder Zenith among Factorio's saves are played themselves then too: only Factorio's own saves are copied.
A few saves are copied with every version: those of a Factorio unpacked from a zip, which keeps them in its own folder, and on
Linux those of a Steam from Flatpak or Snap.

If Zenith ends unexpectedly while you play, what you had last is in its newest autosave. Zenith 0.3.4 and newer offers it the next
time you go on with that world. With Zenith 0.3.3 you find the newest autosave in the list on the **Worlds** page.
With Zenith 0.3.4 and newer, until you have taken that offer, such a world can't be renamed: Zenith finds what it kept by the
save's name. Start Zenith once with that world first, also before you delete it.

What you can do with a save:

- **Back up** puts a copy beside your worlds, in the `save-backups` folder. **Backups** lists them, those of saves you
  deleted too, and **Restore as a new save** brings one back. It gets a name of its own, so no save is written over.
  **Remove** puts a backup in the recycle bin. **Keep every backup** can be changed to the newest 3, 5, 10 or 20 of each save: older ones
  then go to the recycle bin after each new backup and when Zenith closes. The copy from before Zenith first wrote to a save
  always stays. Where there is no recycle bin nothing goes by itself, and **Remove** says so and asks before it deletes one for
  good. A backup stays too when the launcher can't tell where it is from, such as one you put there or made with an older launcher. The
  backups Zenith makes are in the same list, and Factorio's saves have both buttons too where Zenith plays them as they are.
- **Duplicate** makes a second save to try things in, and **Rename** gives one another name.
- **Delete** moves that save to the recycle bin; the other saves of its world stay. **Duplicate**, **Rename** and **Delete**
  are for Zenith's saves: those in its own folder and those in the folder `Zenith` among Factorio's. A world made in Zenith that lies
  elsewhere in Factorio's folder can be duplicated too, and the second save is among Zenith's then; it isn't renamed or deleted from here. Make a backup first if it is on a network or USB drive: see
  [the recycle bin](#the-recycle-bin).
- **Open folder** shows where the save is.
- **Mods** shows the mods of that world and turns them on or off for it: see [Mods of a world](#mods-of-a-world).

### When Zenith has moved your worlds

Zenith 0.3.4 asks in its main menu whether it may move the worlds from its own folder into a folder `Zenith` among Factorio's saves. The
launcher never does that by itself; until you have answered, a line under the list says that the question will come. Afterwards everything here is as before: a world keeps its card, its backups, its mods and when you
played it, and at the right stands where it is. Copies and backups you restore go into the new folder too.

- When Zenith was stopped in the middle, a world says **Open Zenith once to finish**, and nothing is changed until you have.
- Zenith 0.3.3 and older don't know the new folder. With one of them the launcher plays a copy, and says so.

### New worlds

**New world** on the **Worlds** and **Play** pages opens a page with everything Factorio's map generator lets you set. Your Factorio
says itself what there is, so the resources of your mods and the planets of Space Age are there too. The first time this takes a few
seconds, with many mods longer.

- **Preset** fills in all values. **Reset** brings them back after you changed some, and says how many those are.
- **Seed** is the number the map is made from. **Random** takes another one.
- **Resources**, **Terrain**, **Enemy** and **Advanced** have the settings, in Factorio's words.
- **Mods**: *As in my Factorio* takes the mods that are on in your Factorio. *None* is Factorio and Space Age only. Or use the switches: what
  a mod needs goes on with it, and a mod that can't run says why. Zenith's bridge is always on, because Zenith needs it. Your own list
  in Factorio stays as it is.
- **Preview** has Factorio draw the map, with the same settings, seed and mods. Choose the planet and how much of the map you want to see. After
  a change it says **Outdated** until you make it again. The preview shows what is out there, so leave it if you want to find out
  yourself.
- **Map exchange string**, under **Advanced**: paste one somebody gave you. It has all the settings and the seed. The launcher can't show
  what is in it, and can't make one.
- **Create and play** makes the world and starts Zenith with it.

When your mods are on another drive than Windows, the launcher may have to copy them for a moment. It says so, needs the room for
them, and takes the copies away again.

While Zenith runs there is no preview and no new world: close it first. This page needs a Zenith newer than 0.3.3. With an older
one New world asks for the name, the preset and the seed.

### Mods of a world

Each world keeps its own mods, whatever is on in your Factorio. **Mods** on a save shows them with a switch each, together with the
others in your mods folder. What you change happens the next time you play that save.

**Turning a mod off can delete things.** Everything it added disappears from the world: buildings, items, research. Turning it on again
doesn't bring that back. The launcher names the mods, asks first, and makes a backup of the save before it changes anything. Without
that backup nothing is changed, and the newest backup of this kind stays when older ones are thinned out.

When a mod of the world is missing in your mods folder, the list names it and its version. The launcher downloads no mods, because that needs your
Factorio account: get it in Factorio's own **Mods** window. Until then nothing can be changed here.

Changing mods needs a Zenith newer than 0.3.3. With an older one the list only shows them.

## Add-ons

Add-ons change how Zenith looks and behaves: weather, cameras, shaders. Several come with Zenith, and most of them are on.
The **Installed** list has a switch for each. **Official** are the add-ons the Zenith team makes. A new Zenith has most of them
already; the Cozy, Grim Industrial and Cell Shaded looks you install there. Coming from 0.3.3, only the one whose look
you picked in Zenith's **Settings > Graphics > Look** comes along; if it couldn't, the **Installed** list offers it with one
**Install** button.
**Community** is for add-ons by other players. It is still a work in progress, and there are none in it yet.

Each card under **Official** and **Community** says which version you have and where it is from, "0.8.0 is newer" when there
is a newer one, and whether it is on. It has the switch, and **Install**, **Update** or **Uninstall**. Click anywhere else on a
card to read more about it: the details open on the right, and the list stays beside them on the left. Up and Down go through
that list, and **Close** or Esc brings the cards back where you left them. In a small window the details have the page for
themselves, and **Back to the list** leads back. **Community** and **Mods** on the **Model packs** page work the same way.

An add-on is a program and runs with the same rights as Zenith. So:

- An add-on you install stays off until you switch it on. For one that isn't the Zenith team's, it asks first.
- Everything in these two lists was looked at before it was listed, and the launcher checks that the file it downloads
  is the one that was looked at. That isn't a promise that it has no faults.
- Only add one by hand, as a zip in the add-ons folder, when you trust where it is from.

**Uninstall** moves an add-on to the recycle bin, also one that came with Zenith, and asks first. Its settings stay, and
your worlds aren't touched. One that came with Zenith is left out of new versions too; **Install** under Official brings
it back. Other Zenith versions on the computer keep their copy, switched off. Close Zenith first.

Press **Settings** beside an add-on to change what it lets you set. Changes are kept at once and used the next time Zenith
starts; close Zenith first. For an add-on the launcher doesn't know, its settings show after Zenith 0.3.4 or newer has run
once with it on.

Some add-ons only hold 3D models for a Factorio mod, and say which mod they are made for. They have no settings and need
Zenith 0.3.4 or newer. While one is on, its models are a pack in the **Model packs** list too, and **View models** shows them.

## Model packs

A model pack replaces the 3D models. **Installed** has two lists, as in Zenith's **Model packs** window. **Selected** are the
packs in use: when two of them have a model for the same thing, the top one wins, and **Up** and **Down** change the order.
**Available** are the rest. A pack you switch on goes to the top of **Selected**. A pack that goes with an add-on's look, as
Cozy's and Grim Industrial's do, is in the lists only while that add-on is installed and on; a line at the end names those that
aren't. Their place and switch are kept meanwhile. With Zenith 0.3.3 and its setting **Model packs follow look** off, such a
pack stays in the list while it is on, because Zenith goes on using it. The packs for Factorio's mods are under a **Mods** button in each list,
closed until you press it. Opened, each is at its own place in the order; closed, **Up** and **Down** on another pack step
over all of them. **Community** is for packs that others
made. It is still a work in progress, and there are none yet. A pack there that you have, but whose add-on is off, says
"Installed, waits for its add-on". Packs belong to one Zenith version's folder; the launcher copies yours along when it installs a
newer version.

The picture on a pack's card is the one its maker gave it, the same as in Zenith. A pack without one shows a model of its own.
The button at a pack's name opens its maker's page in your browser: a website, a Patreon, a repository.

**View models** shows everything in a pack: its models in 3D, items, icons, ground tiles and decoratives. Drag to turn a
model, use the wheel to come closer. **Use this one** takes a model from that pack whatever the order is, **Always use this**
keeps the one in use when the order changes, and **Use the packs' order** gives it back. Under a model you see the versions
in the packs in use, and the one you are looking at. A model can be switched off too. With **PBR** on it has the metal and
gloss its maker gave it. With it off it is matt, like Factorio's pictures. Hold Ctrl or Shift to choose several at once. As
with the settings, close Zenith first.

**Mods** has models for popular Factorio mods, with a picture of each. They are unofficial placeholders that Zenith makes:
the mods' authors neither made nor approved them. Each names the mod, its author and the artists it credits, and the mod's
name opens its page on Factorio's mod portal. You get the mod itself there or in the game; the models hold nothing of it.
Everyone's names and the mod's licence are in the pack, and the source of each pack is beside it on GitHub. They need Zenith
0.3.4 or newer.

Each is a model pack like any other: it is on once it is installed, and has its place in the order under **Installed**. Each
says its version and size. **Install** puts it in the `models` folder of the Zenith you have chosen, and the switch beside it
turns it off and on. **Update** shows when there is a newer version, and keeps the switch and the place in the order as they
were. **Uninstall** moves it to the recycle bin and asks first. "Not released yet" means that there is nothing to install so
far. **Check for updates** asks GitHub, where all of them are with every credit; choose **Automatically** in Settings and the launcher does it when you open the page.

Until you have looked at this list once, and again when models come out that you haven't seen, **Model packs** in the list of
pages and its **Mods** tab have an orange dot, and the **Play** page has a card with **See the models**, which opens the list (after the one
about a newer Zenith, when there is one). New ones have **New** on them until you leave it. Once you have seen the list the dots are gone, and **Not now** takes them away too.
The launcher learns of new models when it looks for them, as said above, and keeps which ones you were shown in its own settings.

Those for mods you have come first and say "In your Factorio", and **Only my mods** hides the others. For that the launcher
looks at the names of the files in Factorio's `mods` folder. A mod counts when it is there, switched on or not.

Sending in a pack or an add-on you made isn't open yet.

## Screenshots and recordings

**Screenshots** shows the pictures and recordings you made in Zenith, the newest first. The tabs show only one kind. A
recording has a small play mark on it, with how long it is.

They are made with the **Cinematic camera** add-on, while you play: **F12** takes a screenshot, **Ctrl+Shift+F8** begins a
recording and ends it. The add-on's own settings say how large they are, and in which folder they go when you want another one.

Choose one to see it large. The arrow keys go from one to the next.

- **Play** shows a recording here, and the slider goes to any place in it. Recordings have no sound. On a slow computer some
  frames of a large one are left out. It stops when you open another page or start Zenith.
- **Open** opens it in the program your computer has for pictures or videos. **Show in folder** shows where the file is.
- **Delete** asks first, then moves the file to [the recycle bin](#the-recycle-bin); of a recording, its whole folder. If you
  put something else in that folder, the launcher leaves it alone and says so. To delete a recording, close Zenith first.

**Screenshots folder** and **Recordings folder** at the top open the folders. New files show when you come back to the
launcher's window.

## Updates, and going back

When a Zenith newer than the one you play is out, **Versions** in the list of pages is marked **New** and glows softly now and
then. The **Play** page says so, and every other page has a card under it with **What's new**, **Update** and **Not now**.
**Update** installs it beside the version you have. Your worlds and settings stay, and nothing is lost when a download is
interrupted: installing again goes on where it stopped. When the newer one is installed already and you play an older one, the
button is **Use** with its number, and nothing is downloaded.

**Not now**, or opening **Versions**, puts the card and the glow away until a still newer Zenith comes out; the **New** mark
stays. That also goes for going back to an older version: you aren't asked again and again. With **Reduce motion** nothing
glows. While the launcher can't reach GitHub it says nothing of a newer version, and test versions of Zenith are never offered
as one.

To go back, open **Versions** and press **Use** at the older one. All versions use the same settings and the same two folders for
worlds. But Zenith 0.3.3 and older play a world in Factorio's saves folder only as a copy: what you do there isn't in the world
itself. Your model packs and NVIDIA's files for DLSS are copied to a new one. A world that a newer Factorio has saved can't be opened by
an older Factorio, so make a backup before you change both.

**Remove** moves a version you no longer need to the recycle bin. The newer ones take about 1 to 2 GB each. Your worlds are
safe: they are in Factorio's saves folder and in Zenith's own, not in the version. Settings, and add-ons installed with the launcher, stay
too. What goes is everything in the version's folder: your model packs in `models`, and what you put there yourself.

Versions before 0.1.3 kept worlds in their own folder, and a setting can still put them there. The launcher looks before it
asks. When it finds worlds in the version, it says so first, with their names, and the button is **Copy it and remove** or
**Copy them and remove**:
they are copied into Zenith's worlds folder, under a new name where one is taken, and the version is removed only when every
copy is whole. When a folder can't be read or a zip is damaged, it can't be sure of that. Then it removes nothing and says
why.

Closing the launcher while it installs something, removes a version or copies a world asks first. A download goes on later
from where it stopped.

### A newer launcher

The launcher's own version is at the bottom left, under Zenith's. When there is a newer one, **Update launcher** appears under
the links there; with **Only when I ask**, after you have pressed **Check for updates**. **News** beside it says what is new.
Nothing happens until you press the button.

Then the launcher gets the new one, checks that it is the one that was published and that it starts, and opens it in place of
the old one, on the same page. Its folder and its name stay, so your shortcuts still work. Of the files in that folder it
replaces only its own. It asks for no administrator rights.

- While Zenith is running, or something is being installed or copied, the new launcher waits. Press **Restart launcher** when it suits you.
- **When it doesn't work**, the launcher says why and you keep the one you have. **Open its page** leads to the download, to
  unpack by hand. Your worlds, settings and versions of Zenith stay with that too. On Linux, switch **Show in the
  applications menu** on again in one that you unpacked by hand.
- The old launcher stays for a minute in the folder `Zenith-Launcher-update`, beside the new one. **If the launcher is gone
  or doesn't start**, for example because your computer went off in the middle, look into that folder: the program in its folder
  `old-version` is the old launcher. Start it, and it puts itself back in its place. If nothing is there, get the launcher from
  [its page](https://github.com/Zenith-3D-Team/Zenith-Launcher/releases/latest) and unpack it: your worlds,
  settings and versions of Zenith aren't in the launcher's folder.
- When you started the launcher with options, those after `--` are kept. One of Godot's own before it, such as `--rendering-driver opengl3`,
  counts again from the next time you start it with it.
- **Get launcher** in place of **Update launcher** means that this launcher can't replace itself with that one. It opens the page.
- Leave `Zenith-Launcher-files.txt` where it is: by it the launcher knows its own files. Without it, it replaces only its program.

## Settings

The launcher shows Zenith's most used settings, with a search over all of them. **Reset** puts one back to its default. For
what Zenith takes from Factorio, such as the volumes, that is what is set in Factorio. Zenith's own Settings has every
setting there is: **Open Zenith's settings** starts Zenith there.

**Entity distance** and **Decorative distance** never go past **View distance**: lower it, and they come down with it. The
number beside View distance and Distant horizon can be typed, for more than the slider has.

The **Launcher** group has the launcher's own settings: whether it looks for updates by itself, whether it stays open while
you play, extra start options, **Reduce motion** (pages, cards and gears stand still), and the folder new versions are
installed in. Versions you have stay in the old folder: remove those you don't need before you change it. On Linux also
whether it is in your applications menu. The window opens where you closed it.

**Text size** makes the launcher's text larger or smaller, and everything else in its window with it, from 80% to 150%. The
keys do the same on every page:

| Key | |
|---|---|
| + (or =) and - , also on the number pad | Larger, smaller |
| Ctrl with + or - | The same, also while you type in a field |
| Ctrl+0 | Back to 100% |

A window that is too small for the new size gets larger with it. A small screen has no room for the largest sizes: the ones
in the setting are those that fit yours. The launcher remembers the size.

### NVIDIA DLSS

On Windows, with an NVIDIA RTX card, DLSS can raise Zenith's frame rate. It needs files of NVIDIA's that don't come with Zenith. You
download them from NVIDIA, under [NVIDIA's licence](https://github.com/NVIDIA/DLSS/blob/v310.9.16/LICENSE.txt), and the launcher puts
them in their place:

1. Press **Get DLSS** in **Settings, Video**, under **Upscaling**, or at a version on the **Versions** page. In the window that opens,
   press **Get DLSS** again: your browser downloads `streamline-sdk-v2.14.16.zip` from NVIDIA (276 MB).
2. When it is done, press **Find** and choose that zip. The launcher puts the files in, and you can delete the zip.
3. Press **Turn on DLSS**, or **Not now**. The launcher asks because NVIDIA's driver then runs its own updater, which may connect to
   NVIDIA. Zenith must be closed for it. The first start with DLSS can stand still for up to a minute on the loading screen.

**Turn off DLSS** in the same window brings back the upscaler you had. With **Automatic** chosen it stays so,
without DLSS. In Zenith you can change it under **Upscaling** as well.

The launcher only takes that one zip of NVIDIA's, whole and unchanged. It copies `sl.common.dll`, `sl.dlss.dll` and `nvngx_dlss.dll`
with their licence into the `vendor\nvidia` folder of that version of Zenith, all of them or none. Another or an unfinished zip changes
nothing: press **Find** again when you have the right one. Zenith 0.3.2 and 0.3.3 need only `nvngx_dlss.dll`, and get only that.
A `nvngx_dlss.dll` of your own that it replaces goes to the recycle bin; without one it stays beside, as `nvngx_dlss.dll.yours`.

An update takes the files along. When another version on your computer has them, **Copy them** saves you the download.
**Remove NVIDIA's files** moves them to the recycle bin and turns DLSS off. "This download can't use it" means that this version came without
Zenith's own files for DLSS, so NVIDIA's wouldn't help.

NVIDIA and DLSS are trademarks of NVIDIA. Zenith is not made, sponsored or endorsed by NVIDIA.

## News and the guide

The **Play** page shows the three newest entries, and **All news** there opens **News**.

**News** has the notes of every release and the videos of Zenith's YouTube playlist. **Updates** and **Videos** over the list
show only those. A dot at **News** says that there is something new, and **New** marks what it is. **Check for updates** asks
for newer ones.

Press a video's picture to play it there, in YouTube's own player, which can also fill the whole screen. The first one starts
without sound: turn it on in the player, and the next ones start as you left it. **Close video** ends it; so do another page,
starting Zenith and minimising the launcher. **Watch on YouTube** opens it in your browser. On Linux, and where Windows has
no WebView2, pressing the picture does that too. When a video can't be shown, the launcher says why and opens your browser.
Without internet it only says so.

**Guide** has Zenith's pages: how to play, how to change what you see, what to do when something is wrong, and how it works.
They come with the launcher and need no internet. What only a newer Zenith has is marked with its version. The groups at the
end of the list are closed until you press them. The longer documents in them come with Zenith, or are downloaded the first
time you open one, and kept. With **Only when I ask** you press **Download it from GitHub** first.

The search looks through all of it that is on your computer, and marks what it found. Pressing the name of a setting in a
page opens it in **Settings**. Ctrl+F goes to the search. Alt with the left or right arrow, or the buttons at the side of a
mouse, goes back and forward. The Guide opens where you left it.

The icons at the bottom left open Zenith's Discord, its page on GitHub and its YouTube channel in your browser.

## Reporting a bug

1. Press **Look for known problems first** on the **Report a bug** page. Somebody may have reported it.
2. Choose what kind of bug it is. That ticks the logs that help with it, for instance only Zenith's last run when something
   looks wrong. After a crash it is chosen for you. Then write what happened, what you expected and how to make it happen.
3. Look through the list of files. **Look at it** opens one as it would be sent, to read and search. Untick the ones you
   want to keep to yourself: what you tick or untick stays that way, also when you choose another kind of bug. Without **Versions, system and graphics card** the report's text has none of that either.
4. Press **Save the logs and open GitHub**. The launcher writes one zip on your computer and opens GitHub's form in your
   browser with your text in it.
5. Drag the zip into the form and press **Submit** there. You need a GitHub account, which is free.

The launcher uploads nothing. But the report's text is in the address it opens: what you wrote, the versions, what your
computer is and the names of your add-ons. So GitHub gets that as soon as its form opens. The zip goes there only when you
drag it in, and others can read the report once you press **Submit**.

In the copies of the logs, your user name, your folder, your computer's name, passwords, and the internet addresses of
players and servers are replaced. Names of players in the game stay, so untick the server's logs if you don't want to share
those.

### Looking through the logs

The tabs beside **The report** hold the logs: **Zenith**, **Server** (Factorio while it runs your world for Zenith), **Your
Factorio**, **Launcher**, and **System** with your versions and what your computer is. The numbers on a tab are the errors
(red) and warnings (yellow) of its last run. Under the tabs are the runs, with the day and time each began or ended. A log
opens at its end.

- **Errors and warnings** hides all other lines. The arrows at the top right go from one error to the next, or from one
  warning to the next when there is no error.
- **Search this log** marks what it finds, and the arrows beside it go through it.
- Lines that differ only in their numbers are shown once, with how often they came: **×40**. So are errors and other blocks
  of lines that come again and again. Each is there once, with its own number and a line down its side. If the log has times,
  it says from when to when it came. Click the number to see them all, and again to close them. Without **Fold repeats**
  every line is there.
- While the game runs, the last run follows along at its end. Scrolling up stops that, scrolling to the end or **Follow
  along** goes on with it. Zenith writes its log in pieces, so a line can come a little later than it happened. Errors come
  at once. A line that is only half written counts as an error once it is whole.
- Click a line to choose it. Drag, or click with Shift, for more; a double click on an error takes all that belongs to it.
  **Add lines to the report** puts the chosen lines under **What happened**, 40 at most. **Copy** copies them, or the whole
  log when none is chosen. What is shown once goes in once, with how often it came.

You always see the copy that goes into the zip, with what is private taken out. Of a log over 8 MB that is its start and its
end. **Open the folder** shows the file itself, with nothing taken out.

| Key | What it does |
| --- | --- |
| Ctrl+F | Search. Enter goes to the next line, Shift+Enter to the one before |
| F3, Shift+F3 | The next line found, the one before |
| F8, Shift+F8 | The next error, the one before |
| Arrows, Page Up, Page Down, Home, End | Go through the lines; with Shift they choose them |
| Enter | Opens and closes lines that are shown once |
| Ctrl+A, Ctrl+C | Choose all, copy |

## Playing offline

Everything already on your computer works without a connection: playing, worlds, installed add-ons and packs, settings, and
the news and documents you opened before. With **Only when I ask** in **Settings, Launcher** it asks nothing by itself.
Started from a terminal as `Zenith-Launcher.exe -- --offline` (on Linux `./Zenith-Launcher.x86_64 -- --offline`) it asks
nothing at all, and can't install anything either. What it asks for otherwise is in
[What the launcher asks the internet for](PRIVACY.md).

Choosing **Automatically** there lets the launcher ask for its lists when it opens, and download a document or the
pictures of an entry when you open one that isn't on your computer yet. Opening **News** then asks YouTube for Zenith's
videos and their pictures.

## The recycle bin

Worlds, versions, add-ons and packs you delete go to the recycle bin, so you can take them back. Windows has none for
network drives and most USB sticks, and one that is too small for a big file: there, what you delete is gone at once.

On Linux it is your desktop's trash. What a drive has no trash for is moved to the one in your home folder, which can take a
while for a version of Zenith. It takes up room until you empty it.

## Where the files are

| What | Windows | Linux |
| --- | --- | --- |
| Zenith's versions | `%LOCALAPPDATA%\Zenith\versions` | `~/.local/share/Zenith/versions` |
| New worlds, and all of Factorio's (Factorio's saves folder) | `%APPDATA%\Factorio\saves` | `~/.factorio/saves` |
| Settings, your add-ons, backups and older worlds (Zenith's folder) | `%APPDATA%\Godot\app_userdata\Zenith` | `~/.local/share/godot/app_userdata/Zenith` |
| Screenshots | `Zenith` in your Pictures folder | the same |
| Recordings | `addons-data\cinematic-camera\recordings` in Zenith's folder above | the same |
| The launcher's settings, downloads and bug reports | `%APPDATA%\Godot\app_userdata\Zenith Launcher` | `~/.local/share/godot/app_userdata/Zenith Launcher` |

Where `XDG_DATA_HOME` is set, that folder takes the place of `~/.local/share`.

The launcher only reads Factorio's own folders, but for the folder `Zenith` in its `saves`, where Zenith's own worlds can be. When Zenith itself saves into Factorio's `saves` folder is under [Worlds](#worlds).

### Backing up, or moving to another computer

Your worlds are in two folders, so copy both. Close Zenith and Factorio first.

- **Factorio's saves folder** has the worlds you made with Zenith 0.3.4 or newer, those Zenith moved there (in the folder `Zenith`),
  and those of Factorio itself.
- **Zenith's folder** has everything else. `settings.cfg` holds your settings and keys, `addons` your add-ons. Worlds made with
  Zenith 0.3.3 or older are in `saves` until Zenith moves them, with the saves you duplicated or restored. Backups are in `save-backups`.

After a crash, what you played last may only be in `server-data/playing` in Zenith's folder. Start Zenith with that world and
save it before you copy anything.

On the other computer, put both folders in the same places. If you chose another **Saves folder** in the settings, copy that one
too.

## Uninstalling

1. On the **Versions** page, remove the versions of Zenith you installed. On Linux, switch **Show in the applications menu**
   off in **Settings, Launcher**.
2. Delete the folder you unpacked the launcher into, and the launcher's folder from the table above.
3. Zenith's folder in the same table stays. If you delete it, you lose your settings and keys, your add-ons, all backups, the
   worlds made with Zenith 0.3.3 or older, and what Zenith kept after a crash. Delete it only if you want none of that any more.
   The worlds in Factorio's saves folder stay either way.
4. On Windows, Zenith also keeps a small script in `C:\ProgramData\Zenith`, for Ctrl+F9 in Factorio, and the script it hands
   on to in Zenith's folder. If you put a line for either into Factorio's launch options in Steam, take that out first, then
   delete the `C:\ProgramData\Zenith` folder.

The launcher writes nothing to the registry and installs nothing that runs in the background. The entry in the applications
menu is the only thing it writes elsewhere, and only when you ask for it.

## When something doesn't work

- **The launcher doesn't start**: unpack the zip first, it doesn't run from inside it. It needs a graphics card and driver with
  OpenGL 3.3; on Windows it uses Direct3D 11 where that is missing. A newer driver helps most.
- **On Linux nothing happens, or "permission denied"**: some programs drop the right to run when they unpack. Give it back with
  `chmod +x Zenith-Launcher.x86_64`, or in the file's properties. Started in a terminal, the launcher says what is wrong:
  "GLIBC_2.34 not found" means that the system is too old.
- **"Linux refused to start ..."**: the library folder is on a disk that is mounted with `noexec`, as disks with the option
  `user` in `/etc/fstab` are. Choose another library folder in **Settings, Launcher** and install Zenith again, or add `exec`
  there.
- **On Linux links and folders don't open**: the launcher asks `xdg-open` to, which is in the package `xdg-utils`.
- **The launcher's own log** is `godot.log` in `%APPDATA%\Godot\app_userdata\Zenith Launcher\logs`, on Linux in
  `~/.local/share/godot/app_userdata/Zenith Launcher/logs`. The tab **Launcher** on the **Report a bug** page shows it.
- **"no connection"**: the launcher couldn't reach the server. Look at your internet connection, and whether a firewall keeps the launcher out. What you have keeps working.
- **"the server is limiting requests"**: GitHub answers a limited number of requests an hour for one internet connection. Wait
  an hour.
- **A download stops**: press **Install** again. It goes on where it stopped.
- **"the file isn't the published one"**: the download was damaged on the way and has been deleted. Try again. If it keeps
  happening, something between you and GitHub changes the file.
- **Zenith crashes or closes by itself**: try **Safe start** on the **Report a bug** page, then report it with the logs.
- **Zenith itself misbehaves**: [Problems with Zenith](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/TROUBLESHOOTING.md) lists common ones and what helps.
