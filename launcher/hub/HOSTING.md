# Hosting the catalogue

The built folder (`python hub.py build`, [README.md](README.md)) is plain files. Whatever serves files over HTTPS can
host it, and moving to another provider means copying the folder and changing one address.

You need a name of your own (`hub.<your domain>`), not the provider's: the address is built into launchers, and with
your own name it keeps working when the files move.

## What the host must do

| Path | `Content-Type` | `Cache-Control` |
| --- | --- | --- |
| `v1/catalog.json.sig` | `application/json` | `public, max-age=300` |
| `v1/catalog.json` | `application/json` | `public, max-age=300` |
| `v1/catalog-*.json` | `application/json` | `public, max-age=31536000, immutable` |
| `files/*` | `application/zip`, `image/png`, ... | `public, max-age=31536000, immutable` |
| `index.html` | `text/html; charset=utf-8` | `public, max-age=300` |

- HTTPS only, with a certificate that renews itself. The launcher refuses `http://`.
- `ETag`, so an unchanged catalogue costs almost nothing, and `Range`, so a broken download goes on where it stopped.
  Every object store and web server does both.
- No CORS headers: the launcher isn't a web page. No cookies, no redirects to a sign-in, no "checking your browser" page
  in front: the launcher can't answer one.
- No directory listing.

## Way 1: object storage and a CDN

The least work: nothing to keep up to date and it holds up under any number of players.

1. Make a bucket. Reading goes through the CDN only; writing needs a key that can write to this bucket and nothing else.
2. Put the provider's CDN in front, with your name and its certificate.
3. Upload the built folder with the headers above. Most providers speak the S3 protocol, so any S3 tool does it.
4. Leave the CDN's own analytics and any script it can add to pages switched off, and set log keeping to the shortest
   it allows.

You pay for the gigabytes stored and the gigabytes sent. The catalogue is a few dozen kilobytes; the zips are what
costs. Entries that point at their authors' own release pages cost you nothing but their pictures, which always come
from your host. If you carry model packs yourself,
look at the price of outgoing traffic first, since it differs most between providers, and set a budget alarm.

## Way 2: a small server

A VM or container host with a public address, if you would rather have one box you know. [deploy/](deploy/) has a Caddy
server that gets its certificate itself.

1. Point your name's DNS at the server. Open ports 80 and 443; SSH with a key only.
2. Copy `deploy/` there, and the built folder to `deploy/site/`.
3. `HUB_HOST=hub.example.org docker compose up -d`

The files are mounted read-only and nothing else runs in it. You do have to keep the system and the image updated
(`docker compose pull && docker compose up -d`). The smallest machine is enough; its monthly traffic allowance is what
to look at. A CDN can go in front of it later.

## Publishing an update

A launcher reads `v1/catalog.json.sig` first, then the catalogue named in it. So, in this order:

1. `files/`
2. `v1/catalog-<...>.json`
3. `v1/catalog.json` and `index.html`
4. `v1/catalog.json.sig`, last: from here on the new catalogue is the current one.

Never delete the earlier `catalog-<...>.json` in the same go: somebody may just have read the signature that names it,
and a CDN may hand that signature out for five minutes more. Remove old ones when they are a day old. Build into the
same output folder each time and they are still there.

On a server, `rsync -a site/files site/v1 site/index.html <server>:...` twice does it: once with
`--exclude catalog.json.sig`, once without. Caddy sends whatever is in the folder; no restart.

If a launcher still meets a half-finished update it waits a moment, tries once more, and otherwise keeps the list it
had. A broken upload never empties anybody's list.

## Taking something out

Remove the entry (or its bad version), raise `serial`, build, sign, upload; then delete the file under `files/`. New
installs stop within minutes. The launcher doesn't remove it from players who have it: say in a news item what it was
and what to do.

## What the server knows

A request holds the player's IP address, the time, the file and `Zenith-Launcher/<version>`; there is nothing else in it
to log. An IP address is personal data in many countries, so:

- Keep access logs for a few days at most, for finding faults and abuse, or don't keep them. `deploy/Caddyfile` writes
  none. A CDN or bucket may keep its own: look, and shorten it.
- Count downloads, if you must, from totals the provider shows, not from who asked.
- Say it in the launcher's documentation: "The host sees your IP address and which file you fetch, as with any
  download." If you keep logs, say for how long.

## Backups

The entries are in the repository and the output can be built again from them. Two things can't:

- the private key: one copy offline, somewhere other than the PC it is used on;
- the zips only your host has (`mirror:` entries): keep the `--files` folder, and put a copy where the server's account
  can't delete it.

## If something goes wrong

**The host is down or gone.** Launchers show the list they have. Put the folder up elsewhere and change the DNS.

**The provider's account is stolen.** Nobody can change what launchers install, because they don't have the key: a
changed catalogue is refused, an older one too, and a changed zip fails its SHA-256. They can take the site down, and
see the requests of players who ask meanwhile. Get the account back or move, change its keys, upload again.

**The key is lost.** Nothing breaks, but nothing new can be published. Make a new one, put its public half in
`launcher/app/data/catalog_key.pub`, release a launcher, and sign with the new key. Launchers from before keep the last
list they had.

**The key is stolen.** The one that matters: whoever has it and the host can offer players anything as reviewed.

1. Take `v1/catalog.json.sig` off the host and change the account's passwords and keys. Launchers then keep their list.
2. Make a new key. Release a launcher that has only the new public key, and tell players to update it: on GitHub, and
   wherever else Zenith is talked about, since the old launcher's news can no longer be believed.
3. Publish again under the new key.

Older launchers go on trusting the old key. If the thief could reach the host as well, use a new address for the new
launcher and leave the old one empty.

**Changing the key without a theft.** Release a launcher with both public keys in `catalog_key.pub`, one after the
other; when most players have it, sign with the new one; drop the old one in a later release.
