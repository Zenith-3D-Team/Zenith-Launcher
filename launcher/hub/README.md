# The community catalogue

What the launcher's Add-ons, Model packs and News pages show: a list of reviewed entries, built from the files here into
one signed JSON file that any web host can carry. No accounts, no database, no program on the server.

```
entries/addons/<id>.json   an add-on           hub.py    checks, inspects, builds, signs
entries/packs/<id>.json    a model pack        sign.gd   the RSA for it (Godot's Crypto, run by hub.py)
entries/news/<nnn>-<words>.md                  test_hub.py
entries/meta.json          the serial          deploy/   a small web server for it
```

[SUBMITTING.md](SUBMITTING.md) is for authors, [HOSTING.md](HOSTING.md) for whoever runs the host.

## An entry

```json
{
  "id": "my-addon",
  "kind": "addon",
  "name": "My add-on",
  "author": "you",
  "team": false,
  "summary": "One line, at most 120 characters.",
  "description": "Markdown.",
  "licence": "GPL-3.0",
  "homepage": "https://...",
  "source": "https://...",
  "tags": ["camera"],
  "pictures": [{"url": "mirror:one.png", "sha256": "...", "width": 1280, "height": 720}],
  "versions": [
    {
      "version": "1.0.0",
      "url": "https://.../my-addon_1.0.0.zip",
      "sha256": "...",
      "size": 12345,
      "released": "YYYY-MM-DD",
      "zenith_min": "0.3.3",
      "zenith_max": "0.4.9",
      "api": 1.98,
      "changes": "What is new, in a sentence or two."
    }
  ]
}
```

- `id`: lower case letters, digits, `-` and `_`; the file's name. An add-on's is the one in its `addon.json`. A pack is
  installed as `<id>.zip`, so it can't take the name of one Zenith's downloads carry.
- `team`: true only for add-ons Zenith-3D-Team makes itself: `source` and every `url` are under its GitHub account. They are
  shown under **Official**, all others under **Community**.
- `made_for` (optional, the team's model packs for a Factorio mod): the Factorio mods the models are for, the main one first, each
  `{"mod": "cargo-ships", "title": "Cargo Ships", "author": "...", "licence": "..."}` as on the
  [mod portal](https://mods.factorio.com); `mod` is the name in its address there. Such an entry is shown under **Model
  packs**, **Mods**, with a link to each mod, its author's name, and a line that the models are unofficial placeholders.
  Their `versions` stay `[]`: see [Models for Factorio's mods](#models-for-factorios-mods).
- `zenith_min` beside `made_for` (optional): the first Zenith the pack works with, the one in its `pack.json`, when that is newer
  than 0.3.4. An older Zenith's player sees what it needs and no Install. Without `made_for` it belongs into each version.
- `versions`: newest first. `zenith_min` and `zenith_max` (optional) are the first and last Zenith it works with; the
  launcher offers the newest one that fits. `api` is an add-on's, from its `addon.json`.
- `url`: https, or `mirror:<file name>` for a file only this catalogue's own host has (see Building).
- The zip's own version must be the entry's: `addon.json` for an add-on (its id too), `pack.json` for a pack. The
  launcher refuses a zip that says otherwise.
- `pictures`: PNG, JPEG or WebP, at most 4 MB each. The author's own, shot in Zenith. Always `mirror:`: the launcher
  shows a picture only from the catalogue's own host, so no third party learns who looks at an entry. The launcher's own
  copy of the catalogue has none.

A news item is markdown with three lines before it:

```
title: A short title
date: YYYY-MM-DD
url: https://... (optional)
---
The text.
```

`meta.json` holds `serial` (raise it by one for every catalogue you publish: a launcher never takes a lower one) and
`launcher`, the newest launcher as `{"version": "...", "url": "https://..."}` or `{}`.

### Models for Factorio's mods

All of them are in one repository,
[Zenith-Mod-Models](https://github.com/Zenith-3D-Team/Zenith-Mod-Models), and each of its releases holds the newest zip of every
pack. The launcher takes an entry's version, size and SHA-256 from the newest release there (`app/scripts/core/mod_models.gd`)
by the zip's name, `<id>_<version>.zip`, and installs only zips with nothing but models, pictures, sounds and text. So an
update, or a pack taken out, needs nothing here. A pack that is in no release says "Not released yet".

A new pack needs an entry, since the mod's name, authors and licence and the pack's description are only here:

1. `entries/packs/<id>.json`, with `made_for` and `"versions": []` (copy `ks-power-models.json`), and `zenith_min` if its
   `pack.json` names a newer Zenith than 0.3.4.
2. `python launcher/tools/mod_pictures.py --clones <the repository>/packs` for its pictures, and its part of the preview in
   `PARTS` there. It refuses a preview without the orange PLACEHOLDER bar, which `banner.py` in the repository puts on.
3. `serial` one up, `python hub.py check`, `python hub.py ship`.

It is then in the next launcher. Launchers that are out get it from an online catalogue, once there is one.

## How an entry gets in

1. The author opens an issue with the zip's link ([SUBMITTING.md](SUBMITTING.md)).
2. Look into it: `python hub.py inspect <zip> --factorio <Factorio's folder>`. Anything under REFUSED sends it back.
   Then go through the list below.
3. Write `entries/<kind>s/<id>.json`; `inspect` prints the version block to paste. An update is one more block on top.
4. `python hub.py check`, raise `serial`, build, sign, upload. For the launcher's own copy: `python hub.py ship`.

### Review

Both:

- [ ] The licence is in the zip and lets the files be passed on; the author may give it (their own work, or credited
      work under a licence that fits).
- [ ] Nothing of Wube's: `inspect --factorio` finds exact copies only, so look at pictures and listen to sounds that
      seem taken or redrawn from the game's files.
- [ ] No other company's trademarks, and nothing hateful or sexual.
- [ ] It runs in the Zenith version `zenith_min` names, and does what its text says.

Add-ons, which are programs with the player's rights, also:

- [ ] Every script has been read, not only the lines `inspect` shows. If it can't be followed, it isn't listed.
- [ ] No program or library in the zip without its source and a very good reason; none that only the author can build.
- [ ] It writes only through `api.storage` or under `user://`, and starts no other program.
- [ ] What it sends over the network, and where, is in its description. Nothing is sent before the player agrees, and
      nothing about the player at all unless the add-on can't work without it.
- [ ] No code loaded or built while it runs.
- [ ] An update has been compared with the version before it (`git diff --no-index`), not only tried.

## Building and signing

```
python hub.py build --out site --key <folder>/zenith-catalog-private.pem
```

writes

| File | |
| --- | --- |
| `v1/catalog-<first 16 of its SHA-256>.json` | the catalogue, under a name no other catalogue has |
| `v1/catalog.json.sig` | `{schema, file, sha256, signature}`: which catalogue is the current one, and its signature |
| `v1/catalog.json` | the same catalogue under a fixed name, for people and other programs |
| `files/<sha256>/<name>` | the zips and pictures this host carries itself (`--files`) |
| `index.html` | what this is |

A launcher asks for `catalog.json.sig`, then for the file it names. That way the signature and the catalogue it belongs
to are never from different moments, however long a cache keeps either.

`--files <folder> --base-url https://<host>` copies every zip and picture in that folder whose SHA-256 is in an entry
and points the entry at this host. Without it the entries point where the authors put their files; those are checked by
their SHA-256 all the same, but can disappear. `mirror:` files, so every picture, need it.

The same entries always give the same files. `generated` is the newest release's date, not the time of the build.

### The key

RSA-4096 over SHA-256. The owner makes it once, on their own PC, outside any repository:

```
python hub.py keygen <a folder outside the repository>
```

`catalog_key.pub` goes to `launcher/app/data/` and into the next launcher release. The private half stays on that PC
with one copy offline; it is never on the server, so a stolen server can't sign anything. A launcher without a public
key shows only the catalogue it ships with.

`catalog_key.pub` may hold several public keys, one after the other: that is how a key is changed
([HOSTING.md](HOSTING.md), "If the key is lost or stolen").

## Trying it

```
python hub.py keygen <scratch>/keys
python hub.py build --out <scratch>/site --key <scratch>/keys/zenith-catalog-private.pem
python hub.py serve <scratch>/site
```

and start the launcher with `-- --catalog=http://127.0.0.1:35590/v1/catalog.json --catalog-key=<scratch>/keys/catalog_key.pub`.
`--catalog-key` counts for this PC's own addresses only. Building with a key, `keygen` and the tests need Godot 4.8
(`--godot`, or `GODOT`): `python test_hub.py`.
