<img src="docs/images/hero.png" alt="The qwe-qwe pilot goose in flying goggles, and the panel in light and dark">

# Your Mac runs a 35B model. This is its cockpit.

Pick an engine, a version and a profile, then click once. The panel restarts the server, checks which weights it really loaded, and brings back the previous setup if the start fails.

**It needs a setup that already works.** The installer puts the panel on your Mac, but not the engines, the weights or the settings. Qwen4 and [Splash, oMLX, Pi and bb](#already-on-board) must already be there and [set up for the panel](docs/build-and-install.md). A from-scratch setup on another Mac has not been tried.

<table>
  <tr>
    <td width="50%"><img src="docs/images/engines.png" alt="Splash at 105.7 and oMLX at 77.8 tokens per second"></td>
    <td>
      <h3>Two engines, one click</h3>
      <b>Splash</b> is the fast one: 106 tokens per second.<br>
      <b>oMLX</b> is the light one: 78 tokens per second, about 3 GiB less memory.<br><br>
      Changing engines takes about 15 seconds.
    </td>
  </tr>
  <tr>
    <td><img src="docs/images/versions.png" alt="The goose keeps quiet on Original and honks on Uncensored"></td>
    <td>
      <h3>Original or Uncensored</h3>
      The same Qwen4 with Heretic v3 weights, for the questions the original refuses.<br><br>
      Off until you turn it on. The header names the weights that are really loaded, and the goose honks when they are Uncensored. Keep the original for everyday work.
    </td>
  </tr>
  <tr>
    <td><img src="docs/images/profiles.png" alt="Speed, Balance and Quality profiles with token limits"></td>
    <td>
      <h3>Three profiles</h3>
      <b>Speed</b>: 64K context, 8K response<br>
      <b>Balance</b>: 128K context, 16K response<br>
      <b>Quality</b>: 128K context, 24K response, experimental<br><br>
      Or set every limit yourself.
    </td>
  </tr>
</table>

<sub>Median speed on an M4 Pro with 48 GB, original weights.</sub>

## Calm by design

- **It waits for you.** A busy Qwen chat in bb blocks the restart.
- **It can undo.** A failed start returns the previous engine, version and limits.
- **It leaves your chats alone.** bb and Pi see the same model name, whatever you switch.
- **It stays out of the way.** The goose sits in the menu bar. Close the window or quit, and the model keeps running.

## Already on board

The panel runs on top of these four:

- [Splash](https://github.com/incoai/splash): a local inference engine for Apple silicon.
- [oMLX](https://github.com/jundot/omlx): an LLM inference server for Apple silicon, managed from the menu bar.
- [Pi](https://github.com/earendil-works/pi): an agent toolkit with a coding agent CLI.
- [bb](https://github.com/get-bb/bb): an IDE for coding agents.

You also need the Qwen4 weights. [Where each part comes from](docs/build-and-install.md).

## Take off

Open **qwe-qwe pilot** with Spotlight and press **Start Server**. When the panel says **Ready**, pick the local Qwen4 in bb.

<details>
<summary><b>Build and install</b></summary>
<br>

The build needs Apple silicon and the Command Line Tools with the macOS 26.5 SDK.

```sh
./build.sh &&
/usr/bin/python3 -I -B Tests/test_pilot.py &&
build/Render --test &&
/usr/bin/python3 -I -B install.py &&
open "$HOME/Applications/qwe-qwe pilot.app"
```

The installer first backs up your settings and any earlier copy of the app. Keep that backup private: it can contain API keys.

The Uncensored weights are built from your own copy of the original with `build_uncensored.py`. [How to run it](docs/model-versions.md).

After a visible change, run `build/Render --readme` to refresh the images on this page.

</details>

## Learn more

| Use it | Fix it | Build it |
| --- | --- | --- |
| [Start and switch](docs/quick-start.md) | [Slow or cut-off answers](docs/diagnostics.md) | [How it works](docs/architecture.md) |
| [Original and Uncensored](docs/model-versions.md) | [Sync and restore](docs/recovery.md) | [Build and install](docs/build-and-install.md) |
| [Profiles and limits](docs/profiles.md) | | [Tests](docs/testing.md) |
| [Reasoning in bb chats](docs/bb-reasoning.md) | | |
| [History compaction](docs/compaction.md) | | |

## License

This project is under the [MIT license](LICENSE). The engines and the model weights are not part of this repository and have their own licenses.
