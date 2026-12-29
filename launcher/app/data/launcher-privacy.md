# What the launcher asks the internet for

The launcher has no account, no identifier, no statistics and no advertising. It uploads nothing. Every request of its own
is made in one place, `app/scripts/core/net.gd`: a plain HTTPS GET with the header `User-Agent: Zenith-Launcher/<version>`
and nothing about you or your computer. Playing a video is different, and happens only when you press one:
[see below](#when-you-play-a-video).

## When

- **Only when I ask**: the launcher makes no request until you press a button that needs one, such as
  **Check for updates**, **Install** or **Download it from GitHub**.
- **Automatically**: it also asks for the lists below when it opens and when you open a page that shows them. Opening a
  document that isn't on your computer, or an add-on or pack in the community list, downloads that document or that entry's
  pictures. Opening **News** asks YouTube for the list of Zenith's videos, at most every half hour (every five minutes while
  YouTube doesn't answer).
- Started with `--offline`: never. When you press a video, the launcher asks whether your browser should open it.
- **Playing a video**: only when you press its picture, whichever of these you chose.

The launcher asks which you want at its first start, before it makes any request. Change it in **Settings, Launcher**.

## What, and from where

| What | From | When |
| --- | --- | --- |
| The list of Zenith's releases, with their notes | `api.github.com` | on its own when automatic, else **Check for updates** |
| The list of the launcher's own releases, which are in a place of their own | `api.github.com` | together with the one above |
| The list of the releases of our models for Factorio's mods, which are in a place of their own | `api.github.com` | when you open **Model packs** or **Add-ons**, at most every half hour (automatic), else **Check for updates** under **Mods** |
| The community catalogue and its signature | the catalogue's address; there is none yet | on its own when automatic, else when you press a button for it |
| The pictures of an add-on or model pack | the catalogue's own host, no other | when you open that entry (automatic), else when you press a button for it |
| The list of Zenith's videos (the public feed of its playlist; while that is out, the name of its newest video) | `www.youtube.com` | when you open **News** (automatic), else **Check for updates** there |
| The pictures of those videos | `i.ytimg.com`, YouTube's picture host | once each while the launcher is open, when **News** shows them (automatic), else after **Check for updates** there; kept after that |
| A longer document of the guide that isn't on your computer. Without Zenith installed also one that is, to see whether it changed | `raw.githubusercontent.com` | when you open it (automatic), else when you press **Download it from GitHub** |
| A Zenith version | `github.com`, which passes on to its file servers | only when you install or update one |
| A newer launcher | `github.com`, which passes on to its file servers | only when you press **Update launcher** |
| An add-on or model pack | the address in its catalogue entry, usually GitHub | only when you install or update one |

When a server passes the launcher on to another address, it follows only to https.

When you open **New world** or the mods of a world, the launcher runs your own Factorio without a window to ask it what there is. That
Factorio gets no way to the internet, so it asks the mod portal nothing.

No host for the catalogue is set yet, so the launcher shows the catalogue it came with and asks nobody for it.

A request that was made before also carries the `ETag` the server gave with its last answer, a mark of that answer's
version, so an unchanged list isn't sent twice. Everybody who has the same version of the list has the same mark.

Started a second time, the launcher asks the one that is open to come forward. The two talk on this computer only
(`127.0.0.1`): nothing goes out, and no other computer can reach it.

## What a host sees anyway

Any server you connect to sees your internet address, the time and what was asked for. That is so for every program and
web page. GitHub's handling of it is in
[GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).
Google's, for the videos, is in [its privacy policy](https://policies.google.com/privacy); the launcher's own requests send
YouTube no cookie.
Zenith's catalogue is a set of plain files; the launcher sends it nothing it could tell two players apart by except that
address.

## When you play a video

On Windows, pressing a video's picture in **News** plays it there. Until you press it, nothing of YouTube's player is
loaded. Then this happens:

- YouTube's own player loads from Google, as on any website with a YouTube video in it. Google sees your computer's internet
  address, the kind of browser, which video you watch and how far, and can show its advertising. The launcher uses YouTube's
  `youtube-nocookie.com` player with YouTube's script for it from `www.youtube.com`, and names itself to it as an app
  (`https://zenith-3d-team.zenith-launcher`), as YouTube asks.
- Microsoft's WebView2, the browser part that Windows has, shows it. It isn't part of the launcher, and Microsoft's
  [privacy statement](https://privacy.microsoft.com/privacystatement) is about it. As Edge does, it asks Microsoft whether the
  pages it opens are safe, and for the browser's own settings.
- It runs as in a private window: no account, nothing of your own browser, no saved passwords. What it keeps while it plays
  is in `cache\youtube-player` in [the launcher's folder](USER-GUIDE.md#where-the-files-are), and is deleted when you close
  the video. If the player was ended by force, the next video deletes it.
- A link to YouTube in the player opens in your browser. Other links, downloads and requests for your camera, microphone or
  place are refused.
- The launcher keeps one thing of it: whether the sound was on, for the next video.

**Watch on YouTube** opens the video in your browser instead. On Linux, and where WebView2 is missing, the picture does the
same.

## What opens in your browser

Links, the Discord, GitHub and YouTube icons, **Watch on YouTube**, a model pack's link, a mod's name, **Open its web page**,
**Report this add-on**, **Open on GitHub**, **Look for known problems first**, **Open its page** after a launcher update that
failed, **Get DLSS**, **NVIDIA's licence**, and the bug report open a page in your browser,
which then talks to that site under your own browser's settings. For the search, the first line you wrote is part of the
address that is opened. For the bug report it is the report's text: see below.

The launcher never downloads NVIDIA's files for DLSS: **Get DLSS** gives your browser the address of NVIDIA's zip on GitHub, and
**NVIDIA's licence** opens its text there. The launcher doesn't look for the zip. It reads only the one you choose with **Find**.

When DLSS is on, NVIDIA's driver runs NVIDIA's own updater (`nvngx_update.exe`) as Zenith starts, and that may connect to NVIDIA's
servers. The launcher asks you before it turns DLSS on, and **Turn off DLSS** stops it.

## Bug reports

**Report a bug** writes a zip on your computer and opens GitHub's form. You attach the zip and submit it yourself.

- **When you press Save the logs and open GitHub**, GitHub gets the report's text, because it is in the address of the form:
  what you wrote, the names of your add-ons, the versions, and your system, processor, memory size and graphics card.
- **When you drag the zip into the form**, GitHub gets the zip.
- **When you press Submit there**, the report is public.

Untick **Versions, system and graphics card** and they are in neither the text, the address nor the zip's own files about
them. Empty the field **Add-ons that are on** and the report doesn't name them. A log says such things too: untick it as well.

In the copies of the logs these are replaced: your user name, your user folder, your computer's name, passwords, the internet
addresses of players and servers, and the names of servers you connected Zenith to. The versions, what your computer is, the
names of your add-ons, the names of players in the game and addresses in your home network, such as `192.168.1.20`, stay in.
You can look at each file, and leave out any, before the zip is written. The zip always has `report.txt`, the report's text.

## Zenith and Factorio

This page is about the launcher. Zenith's own update check, and what Factorio does, are settings of those programs.
