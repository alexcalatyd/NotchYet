<p align="center">
  <img src="docs/banner.svg" alt="Notch Yet" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS-0e0e10?style=flat-square&labelColor=0e0e10&color=f7854f">
  <img src="https://img.shields.io/badge/swift-5-0e0e10?style=flat-square&labelColor=0e0e10&color=f7854f">
  <img src="https://img.shields.io/badge/Claude_Code-plugin-0e0e10?style=flat-square&labelColor=0e0e10&color=f7854f">
  <img src="https://img.shields.io/badge/permissions-none-0e0e10?style=flat-square&labelColor=0e0e10&color=f7854f">
  <img src="https://img.shields.io/badge/license-MIT-0e0e10?style=flat-square&labelColor=0e0e10&color=f7854f">
</p>

Claude Code in your MacBook's notch. While Claude works, the notch widens a
little and Clawd types, reads or searches along with it. When Claude wants to
use a tool, you **allow or deny it right there**. And when it finishes, the
notch grows and Clawd hops out: **Claude is done**. Touch the mouse, the
trackpad or a key and it tucks back in.

Nothing stays running once Claude stops. No app in the menu bar, no Dock
icon: a Claude Code hook starts it and it quits when there's nothing left to
show.

<p align="center">
  <img src="docs/demo.gif" alt="The notch grows to say 'Claude is done', tucks back in, then grows again to say 'Claude needs you · Permission to use Bash'" width="560">
</p>

## Index

- [Why](#why)
- [Installation](#installation)
- [Usage](#usage)
- [Settings](#settings)
- [Tested on](#tested-on)
- [How it fits together](#how-it-fits-together)
- [Known limitations](#known-limitations)
- [License](#license)

## Why

You send Claude off on a long task, switch to the browser, and forget about
it. Ten minutes later you come back to find it's been waiting for a
permission since minute two. Notifications get lost among all the others,
and sounds get lost if you're wearing headphones for something else.

The notch is right in the middle of where you're looking, and it's the one
spot on the screen nothing else uses:

- **Hard to miss, easy to dismiss.** It stays until you touch something,
  so you see it when you come back. Move the mouse and it's gone.
- **Answer without switching windows.** You see the exact command or edit,
  and Allow or Deny it from the notch. The terminal asks at the same time:
  answer wherever you like.
- **A glance is enough.** Clawd shows what kind of thing Claude is doing,
  and next to it, how long it's been at it.
- **Costs nothing while idle.** It lives as long as Claude's turn, and quits.
- **No permissions.** It doesn't need Accessibility, Input Monitoring or
  anything else: it only asks macOS how long ago the last input was.

## Installation

### As a Claude Code plugin (recommended)

Inside Claude Code:

```text
/plugin marketplace add alexcalatyd/NotchYet
/plugin install notch-yet@notch-yet
```

You need Claude Code 2.1.335 or later. That's all: the plugin brings the hooks with it, and a ready-built
universal binary (Apple Silicon and Intel). New sessions will use it. To
remove it, `/plugin uninstall notch-yet`.

### With Homebrew

```sh
brew tap alexcalatyd/tap
brew trust alexcalatyd/tap   # Homebrew asks you to trust third-party taps once
brew install alexcalatyd/tap/notch-yet
notch-yet install-hooks
```

`install-hooks` adds the hooks to `~/.claude/settings.json` (it keeps a
copy in `settings.json.bak`). `notch-yet uninstall-hooks` takes them out.

### From source

You need the Xcode command line tools (`xcode-select --install`):

```sh
git clone https://github.com/alexcalatyd/NotchYet.git
cd NotchYet
./build.sh --install
```

That builds `bin/notch-yet`, copies it to `~/.local/bin` and adds the hooks.

## Usage

There's nothing to do: keep using Claude Code as usual.

| When | You see |
|---|---|
| Claude is working | A slightly wider notch: Clawd thinking, typing, reading or searching, and the time since you asked |
| Claude asks for a permission | **Claude wants to use Bash**, the whole command, and **Deny** / **Allow** |
| Claude has a question or a plan | **Claude has a question**, with Clawd waving: answer it in the terminal |
| Claude finishes its turn | **Claude is done** and the project's folder, with Clawd hopping |

**Permissions** stay until you answer them, here or in the terminal. If there
are several they queue up, oldest first. The buttons take 0.7 s to wake up, so
you can't allow something by accident because it appeared under your cursor.
If you start typing in Claude's terminal, the panel shrinks out of the way;
click it to bring it back. Runs with nobody watching (`claude -p`) are never
left waiting for a click.

**Notices** hide when you move the mouse, click, scroll or press a key. Anything
during the first 0.8 s doesn't count, so it won't vanish just because you
were already moving. With several sessions open, permissions go first,
then notices, then whoever is working.

You can also show it yourself, which is handy for scripts:

```sh
notch-yet done                  # "Claude is done"
notch-yet need                  # "Claude needs you"
notch-yet done "Build finished" # any title you like
```

The text follows your system's language (English or Spanish).

## Settings

Set them as environment variables, for example in the `env` block of
`~/.claude/settings.json`:

```json
{
  "env": {
    "NOTCH_YET_SOUND": "Glass"
  }
}
```

| Variable | Default | What it does |
|---|---|---|
| `NOTCH_YET_LANG` | your system's | `en` or `es` |
| `NOTCH_YET_SOUND` | off | Plays a system sound, any name from `/System/Library/Sounds` (`Glass`, `Pop`, `Hero`…) |
| `NOTCH_YET_TIMEOUT` | `3600` | Seconds before it hides by itself if you're away |
| `NOTCH_YET_WORKING` | on | `off`: don't show Clawd while Claude works |
| `NOTCH_YET_ASK` | on | `off`: answer permissions only in the terminal |

## Tested on

> [!IMPORTANT]
> Notch Yet has only been tested on **one Mac**: a **MacBook Air 13" with
> M4 (2025), on macOS 27**. It works there. It should work on any Mac with
> a notch, and on Macs without one (it shows as a black tab hanging from
> the top of the screen), on Intel and on external displays, but I can't
> promise it, because I haven't been able to try it. If it looks wrong on
> yours, please [open an issue](https://github.com/alexcalatyd/NotchYet/issues)
> with your model and a screenshot.

## How it fits together

```mermaid
flowchart TD
    CC([Claude Code]) -->|"hooks\nJSON on stdin"| H["notch-yet hook"]
    H -->|"writes what each session is doing"| F[("private temp folder")]
    H -->|"starts it if it isn't there"| UI["notch-yet --ui\nNSPanel over the notch"]
    F --> UI
    UI -->|"Allow / Deny"| F
    F -->|"decision, to the hook that's waiting"| CC
    UI -->|"nothing left to show"| Q([Quits])

    classDef brand fill:#0e0e10,stroke:#f7854f,color:#ffd9c7
    class H,UI brand
```

- `Sources/main.swift` — settings, commands and the hook installer.
- `Sources/Hook.swift` — what each hook does, and the permission that waits.
- `Sources/Store.swift` — the files hooks and notch share.
- `Sources/Notch.swift` — the panel, its shape and what it shows when.
- `Sources/Clawd.swift` — Clawd and its props, pixel by pixel.
- `bin/notch-yet` — the ready-built universal binary the plugin uses.
- `hooks/hooks.json` and `.claude-plugin/` — the plugin: the hooks and
  its manifest.
- `build.sh` — builds `bin/notch-yet` with `swiftc`, no Xcode project;
  `--install` also copies it to `~/.local/bin` and adds the hooks.
- `tools/` — `icon.swift` draws the plugin icon; `demo-backdrop.swift`
  covers the top of the screen with a neutral background to record the
  demo.

<details>
<summary><b>Why it doesn't slow Claude down</b></summary>
<br>

The hooks that run on every tool are `async`: Claude Code doesn't wait for
them, and each one takes about 10 ms to write a small file and quit. The
notch is a separate process that reads those files. Only a permission blocks,
and there Claude was going to wait for you anyway.

</details>

<details>
<summary><b>How it knows you touched something, without permissions</b></summary>
<br>

Watching the mouse or the keyboard directly needs Accessibility or Input
Monitoring. Notch Yet doesn't watch them: while a notice is up it asks
`CGEventSource.secondsSinceLastEventType` how long ago the last input of
any kind was. If that's more recent than when the notch appeared, you're
back.

</details>

<details>
<summary><b>How it fits the notch</b></summary>
<br>

macOS reports the area on each side of the notch
(`auxiliaryTopLeftArea` and `auxiliaryTopRightArea`) and its height
(`safeAreaInsets.top`). The panel starts at exactly that size, in pure
black, and grows with a spring. A soft black halo around it hides the
seam between the screen's black and the notch itself.

</details>

## Known limitations

- **Tested on a single Mac** (see [Tested on](#tested-on)).
- On LCD screens, like the MacBook Air's, the screen's black is never as
  deep as the notch's: the backlight is always on. On mini-LED (MacBook Pro)
  it blends in better.
- It shows on the screen with the notch, or on the main screen if there
  isn't one; not on every display at once.
- It also shows for non-interactive runs (`claude -p`), since those fire
  the same hook.

## License

MIT — see [LICENSE](LICENSE).

Clawd and Claude are Anthropic's. Notch Yet is a personal project and
isn't affiliated with or endorsed by Anthropic.
