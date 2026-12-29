# Sending in an add-on or a model pack

The Zenith launcher can show your work to every player. A person looks at each entry and each update first, so it takes
a while; there is no account to make.

How to write one: [add-ons](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/ADDONS.md), [model packs](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/MODELLERS.md) and their
[standard](https://github.com/Zenith-3D-Team/Zenith/blob/main/docs/MODEL-PACK-STANDARD.md).

## What is accepted

Everything:

- A licence that lets us and others pass it on, written in the zip (a `LICENSE` file; for a pack also `licence` in
  `pack.json`). Add-ons are open source: the GPL-3.0, as Zenith, or one that fits with it. Models, pictures and sounds
  can have a Creative Commons licence, also a non-commercial one.
- Your own work, or work whose licence allows it, with its authors named.
- **None of Wube's files.** No picture, sound or model out of Factorio, as it is or changed. A model you made yourself
  to look like the game's is fine. Zenith reads the game's own files from each player's install, and refuses a pack that
  holds a copy of one.
- Free. Nothing behind a payment, and no advertisements in it.

Add-ons are programs and can do whatever the player can, so also:

- Code that can be read: no minified, encoded or compiled scripts. No programs or libraries in the zip.
- No starting other programs, no loading code from the internet, no files outside Zenith's user folder.
- **Say what you send.** If it uses the network at all, the description says what for, where to and what is in it, and it
  waits for the player to agree. No tracking and no collecting.
- No help with cheating in multiplayer games.

Packs hold models, pictures and sounds only: no scripts, scenes or programs.

## The zip

- An add-on: `<id>_<version>.zip` with `addon.json` at its top or one folder down.
- A pack: any name, with `pack.json` at its top or one folder down and at least `name`, `version`, `author` and
  `licence` in it. The version goes up with every release.
- Put it where it stays and never changes, such as a release on your GitHub page. A new version is a new file.

You can run our first look yourself: `python launcher/hub/hub.py inspect <zip> --factorio <Factorio's folder>`.
A pack should also reach the standard's level Standard:
`python tools/models/validate_pack.py <zip> --level standard --factorio <Factorio's folder>`.

## Sending it

[Open an issue](https://github.com/Zenith-3D-Team/Zenith/issues/new) on Zenith-3D-Team/Zenith, titled
"Community add-on: <name>" or "Community model pack: <name>", with:

- the zip's link, and the source's (an add-on's repository, for example)
- the name you want shown as the author
- one line saying what it is, and a longer text
- the oldest Zenith it works with
- a few pictures from Zenith, if you have them (PNG, JPEG or WebP, at most 4 MB each), put into the issue; we keep a
  copy of them beside the catalogue, so say so if somebody else took them
- for an add-on: what it sends over the network, or "nothing"

If something has to change, the answer is in the issue.

**An update:** a comment in the same issue, or a new one, with the new zip's link and what changed. It is read again.

**Taking it out:** ask, any time. It leaves the catalogue with the next build; players who installed it keep it.

We take something out ourselves when it breaks these rules, harms players, or no longer works with Zenith and nobody
looks after it; its author is told in the issue.

## Something wrong with one?

In the launcher, open it and press "Report this add-on" or "Report this pack": that opens an issue on GitHub in your
browser. If it does harm (it deletes files, sends things it doesn't mention), switch it off first and say so in the
title. For somebody else's work in a pack, say where the original is.
