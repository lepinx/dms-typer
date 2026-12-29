# Typer

A monkeytype-style typing test for [Dux Modular Shell](https://duxlabs.dev)
(DMS): press a keybind and a floating panel opens with a three-line window of
random words typed against the clock, per-character feedback, a blinking caret,
and live WPM and accuracy. Results persist per day and language, and the bar
pill shows today's best WPM.

![Typer panel](./screenshot.png)

![Typer session](./demo.gif)

Port of the [Noctalia Typer plugin](https://noctalia.dev/plugins/community/typer).

## Features

- **Languages**: English and Spanish wordlists (1000 most frequent words each,
  [FrequencyWords](https://github.com/hermitdave/FrequencyWords) MIT).
- **Modes**: against the clock (15 / 30 / 60 s) or a fixed word count (15 / 25 /
  50 words).
- **Monkeytype rules**: the first keystroke starts the clock, space submits the
  word, a completed word waits for space, characters past the end of the target
  count as errors, no separate input field — typing goes straight into the word
  window.
- **Per-character feedback**: correct characters take the primary colour, wrong
  ones the error colour, and the caret blinks at the typing position.
- **Live stats**: remaining time (or word count), WPM and accuracy while typing.
- **Results**: WPM, accuracy, duration and today's best; `Enter` restarts.
- **Daily best**: the bar pill shows today's best WPM and updates when a session
  ends.
- **Follows the theme**: every colour, size and radius comes from DMS `Theme.*`,
  so the panel follows the wallpaper palette and light/dark mode.
- **No processes, no network**: the plugin only uses the plugin settings and
  state APIs.

## Install

**From the DMS store**: Settings → Plugins → scan for Typer and enable it.

**Declarative NixOS**:

```nix
programs.dux-shell.plugins.typer = {
  enable = true;
  src = pkgs.fetchFromGitHub {
    owner = "lepinx";
    repo = "dms-typer";
    rev = "<commit>";
    hash = "sha256-...";
  };
};
```

The plugin counts as enabled once `"typer": { "enabled": true }` sits in the
plugin settings (Settings → Plugins, or `~/.config/dms/plugin_settings.json`);
restart `dms` after editing the file by hand, since the running shell keeps
plugin settings in memory.

## Usage

Open the panel with the bar pill or from a compositor keybind:

```sh
dms ipc call typer toggle
```

For niri (`config.kdl`):

```kdl
Mod+Alt+T repeat=false hotkey-overlay-title="Typing Test" { spawn-sh "dms ipc call typer toggle"; }
```

Inside the panel:

| Key | Action |
| --- | --- |
| any printable key | types into the current word; the first one starts the clock |
| `Space` | submits the current word |
| `Backspace` | deletes the last typed character |
| `Enter` | restarts (on the results screen) |
| `Escape` | closes the panel |

The three selectors at the top pick language, mode and length; they reset the
session and are not persisted (the defaults come from the plugin settings).

`dms ipc call typer open` and `dms ipc call typer close` are also available.

## Settings

| Setting | Values | Default | Description |
| --- | --- | --- | --- |
| `language` | `en`, `es` | `en` | Word language for new sessions; the panel selector overrides it per session. |
| `mode` | `time`, `words` | `time` | Default session mode; the panel selector overrides it per session. |

Add the bar pill from Settings → Bar → Add widget → Typer.

## Data

Session results are stored through the plugin state API
(`~/.local/state/dms/plugins/typer_state.json`) with the Noctalia shape:
per day, per language, best WPM and test count; days older than 60 are pruned.
Only the plugin's own settings and state are touched.

## Development

The typing logic (scoring, per-character state, word queue, daily stats) lives
in `TyperEngine.js`; `TyperDaemon.qml` owns the session, the modal and the IPC,
`TyperPanel.qml` draws the panel and `TyperBarWidget.qml` is the bar pill.
Run the core tests with node:

```sh
node tests/engine.test.js
```

## Licence

MIT — see [LICENSE](./LICENSE).
