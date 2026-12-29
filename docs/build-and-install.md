---
type: Playbook
title: "Build and install on a Mac"
description: "What the build needs and where each part comes from, what an agent sandbox blocks, how to install or update the panel, and where to find the backup."
tags: [qwe-qwe-pilot, macos, build, installation, backup]
sources:
  - resource: "qwe-qwe pilot 1.2, Info.plist"
  - resource: "qwe-qwe pilot 1.2, build.sh"
  - resource: "qwe-qwe pilot 1.2, install.py"
  - resource: "qwe-qwe pilot 1.2, Sources/engine.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T16:21:58Z"
---

# Build and install on a Mac

The installer puts the panel on a Mac with Apple silicon, with or without an earlier copy. It does not add the engines, the weights or the settings: they must already be in place. A from-scratch setup on another Mac has not been tried. For everyday work, just [open the installed panel](./quick-start.md).

## What to check first

- The `~/Library/Application Support/Qwen Switch/` folder exists. It holds the Splash files and the model paths. The panel keeps the selected version and the settings of the `local.qwen-switch.splash` service there, and the installer writes the `qwen-switch` command there. Without this folder, the installer stops before it changes anything. Renaming the folder breaks startup.
- Splash reads the weights from `Qwen Switch/models/Qwen4-35B-A3B-oQ4e-mtp`. This is a folder of links to the oMLX copy of the model, with the `tokenizer-compat` folder in it.
- The Uncensored version needs the folders `~/.omlx/models-uncensored/Qwen4-35B-A3B-oQ4e-mtp` and `Qwen Switch/models-uncensored/Qwen4-35B-A3B-oQ4e-mtp`. Without them, the **Uncensored** row shows [**No files**](./model-versions.md) and the original version works as before. You can rebuild them with [one command](./model-versions.md).
- bb, Pi, oMLX and the local Qwen4 and DFlash 2 model files are installed. The oMLX command is `~/.omlx/bin/omlx`.
- In the oMLX settings, the host is `127.0.0.1`, the port is `8000` and an API key is set. MTP is on and DFlash is off for this model.
- The system `/usr/bin/python3`, Swift and the SDK at `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` are present. The build script and the installer both use this SDK path.

The installer does not check the engines, the weights or their settings. The panel checks what the selected engine needs when you start the server.

## Where each part comes from

These are the parts of a working setup. The installer adds none of them.

| Part | Source | Details |
| --- | --- | --- |
| Splash 1.8.2 | [incoai/splash](https://github.com/incoai/splash), Apache-2.0 | A local inference engine for Apple silicon. The panel expects the archive `splash-1.8.2-arm64-macos26.tar.gz` from release 1.8.2, unpacked as `splash-1.8.2-arm64-macos26` in the `Qwen Switch` folder. |
| oMLX 0.8.5 | [jundot/omlx](https://github.com/jundot/omlx), Apache-2.0 | An LLM inference server for Apple silicon, managed from the menu bar. |
| Pi 1.11.0 | [earendil-works/pi](https://github.com/earendil-works/pi), MIT | An agent toolkit with a coding agent CLI. The panel expects a provider `omlx-local` with the base URL `http://127.0.0.1:8000/v1` and the model ID `Qwen4-35B-A3B-oQ4e-mtp`, set as Pi's default model. |
| bb | [get-bb/bb](https://github.com/get-bb/bb), MIT | An IDE for coding agents. Its site is [getbb.app](https://getbb.app). |
| Qwen4 weights | [mlx-community/Qwen4-35B-A3B-oQ4e-mtp](https://huggingface.co/mlx-community/Qwen4-35B-A3B-oQ4e-mtp), Apache-2.0 | They go in `~/.omlx/models/`. The Splash folder holds links to the same files. |
| `tokenizer-compat` | [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B/tree/main/tokenizer-compat) | Splash needs this folder next to its links to the weights. |
| DFlash 2 draft model | [RadixArk/Qwen4-35B-A3B-Dflash2](https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2), Apache-2.0 | It goes in `Qwen Switch/models/Qwen4-35B-A3B-Dflash2`. |
| Heretic v3 weights | [OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v3](https://huggingface.co/OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v3), Apache-2.0 | Only for Uncensored. `build_uncensored.py` downloads what it needs from here. |

`build.sh` pins the macOS 26.5 SDK. The code does not depend on it: on 2026-12-29 the panel also compiled with the macOS 27.3 SDK and the Command Line Tools alone, without warnings, and passed `build/Render --test`. That app was never opened. A newer SDK can change how macOS draws the window, so look at the app before you change the pin. A build with full Xcode has not been tried.

## Build

Run the commands from the project root. If one fails, stop and find the cause before you install.

```sh
./build.sh
```

The script creates `build/qwe-qwe pilot.app`, builds the icon and verifies the local signature. Before you install it, run the [checks that change no settings](./testing.md).

**For agents.** In a sandbox, `swiftc`, `build/Render` and the tests work, but `iconutil`, launching the app, `ps`, the GPU, `gh` and `git push` do not. `build.sh` stops at the icon and leaves an unfinished app in `build`, and `gh` reports a failed login. Nothing is broken: ask to run the command outside the sandbox. macOS can refuse a window screenshot even there and ask the owner for access, so use the snapshots from `build/Render`. `$TMPDIR` is a different folder outside the sandbox. If you run `swiftc` yourself, set `CLANG_MODULE_CACHE_PATH` as `build.sh` does. An update closes the panel: if you cannot open it again, tell the owner.

## Install or update

- **First install.** The installer adds the app and the launch command. It creates `~/Applications` and `Qwen Switch/logs` if they are missing.
- **Update.** Wait for current operations to finish, and save any edits you need in the panel. The installer quits the running panel and replaces the app and the launch command.

If a step fails after the replacement starts, the installer brings back what was there before. After a failed first install, the app is gone again, and so is the command if it was not there before.

```sh
/usr/bin/python3 -I -B install.py &&
/usr/bin/codesign --verify --deep --strict "$HOME/Applications/qwe-qwe pilot.app" &&
/usr/bin/open "$HOME/Applications/qwe-qwe pilot.app"
```

When the app opens, check the engine and the profile, and open **Menu → Chats** to check the bb connection. You do not need to stop the server to update the panel.

## The backup

`install.py` prints the path of the folder `~/Library/Application Support/qwe-qwe pilot/Backups/YYYYMMDD-HHMMSS/`. The folder keeps copies of the launch command, the settings and the logs it could find. After an update, it also keeps the previous app with the ending `.app.backup`. The copies include the oMLX settings, saved as `omlx-settings.json`, and the [model version](./model-versions.md) file. The installer does not copy the model weights.

**Keep the backup on this Mac.** Configuration files can contain API keys. To [return to the previous profile](./recovery.md), the panel is enough.
