<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/switch-dark.gif">
    <img src="docs/images/switch.gif" width="345" alt="The panel asks whether to switch from Splash to oMLX. A snake crawls while the model loads, the goose reports that oMLX is running, and the panel is ready again.">
  </picture>
</p>

# Your Mac runs a 35B model. This is its cockpit.

Start a local Qwen4, switch its engine or weights, and stop it, all from one small screen. If a start fails, the previous setup comes back.

> **It needs a setup that already works.** The installer adds the panel, not the engines, the weights or the settings. [What must be in place](docs/build-and-install.md)

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/work-dark.gif">
        <img src="docs/images/work.gif" width="342" alt="Splash reads a request while a bar fills up, then writes the answer at 105.7 tokens per second.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/images/weights-dark.gif">
        <img src="docs/images/weights.gif" width="342" alt="The goose keeps its beak shut on Original and opens it on Uncensored.">
      </picture>
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>Splash</b> is the fast engine: 106 tokens per second.<br>
      <b>oMLX</b> is the light one: 78 tokens per second, about 3 GiB less memory.
    </td>
    <td valign="top">
      <b>Uncensored</b> is the same Qwen4 with Heretic v3 weights. The goose honks while they are loaded.
    </td>
  </tr>
</table>

<sub>Median speed on an M4 Pro with 48 GB, original weights. A switch takes about 15 seconds, sped up above.</sub>

Pick a profile, **Speed**, **Balance** or **Quality**, or [set your own limits](docs/profiles.md). The panel never restarts a busy server or interrupts a Qwen chat that bb reports as busy, and it keeps your chats. Quit the panel, and the model keeps running.

## Install

You need Apple silicon and the Command Line Tools with the macOS 26.5 SDK.

```sh
./build.sh &&
/usr/bin/python3 -I -B Tests/test_pilot.py &&
build/Render --test &&
/usr/bin/python3 -I -B install.py &&
open "$HOME/Applications/qwe-qwe pilot.app"
```

The installer backs up your settings first. Keep that backup private: it can contain API keys.

## Guides

**Use it:** [start and switch](docs/quick-start.md), [versions](docs/model-versions.md), [profiles](docs/profiles.md), [reasoning](docs/bb-reasoning.md), [compaction](docs/compaction.md)<br>
**Fix it:** [slow or cut-off answers](docs/diagnostics.md), [sync and restore](docs/recovery.md)<br>
**Build it:** [how it works](docs/architecture.md), [build and install](docs/build-and-install.md), [tests](docs/testing.md)

Built on [Splash](https://github.com/incoai/splash), [oMLX](https://github.com/jundot/omlx), [Pi](https://github.com/earendil-works/pi) and [bb](https://github.com/get-bb/bb). [MIT license](LICENSE); the engines and the weights have their own.
