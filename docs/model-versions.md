---
type: Playbook
title: "Model version: Original and Uncensored"
description: "How to turn on Heretic v3, how the panel detects the running version, and what to do when it is not the one you selected."
tags: [qwe-qwe-pilot, uncensored, heretic, splash, omlx]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/engine.py"
  - resource: "qwe-qwe pilot 1.2, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, build_uncensored.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Model version: Original and Uncensored

The panel runs Qwen4 from one of two folders. **Original** is the regular model. **Uncensored** uses the Heretic v3 weights: 44 tensors differ, and the other files are identical byte for byte. The model name, the limits and the bb and Pi settings are the same for both versions.

Uncensored answers requests that the original refuses. Turn it on deliberately.

Measured on 2026-12-29: out of 40 harmful requests, Uncensored refused none and the original refused 38–39. Uncensored runs at 96% of the original's speed in Splash and at 101% in oMLX. On 400 MMLU questions in Russian, it gets 71% right and the original gets 73%, a difference within chance. These are the author's own measurements, and the scripts behind them are not in this repository.

## How to switch

1. Wait until the server and the Qwen chats in bb are idle.
2. Set the **Uncensored** row to **On**. The screen asks **Load Uncensored?**
3. Press **Switch**. The engine stops and starts again with the other weights. Without a restart, the previous model would stay in memory.
4. Check the line under the goose. It names the version that the server really loaded. While Uncensored is loaded, the goose has its beak open, in the window and in the menu bar.

If the Heretic files are missing, the row shows **No files** and cannot be turned on. The original version runs as before.

## How to rebuild the Uncensored folder

The ready-made Heretic GGUF works only with Splash. A folder built from the original version works with both engines.

You need the original version installed, both engines, and a download of about 400 MB. The script only reads the original model, and it does not overwrite an existing Uncensored folder.

```sh
/Applications/oMLX.app/Contents/Resources/Python/cpython-3.11/bin/python3 -I -B build_uncensored.py
```

The script makes an APFS clone of the original version, downloads the 44 tensors that Heretic v3 changed, and writes them in the same 8-bit format. The build takes a couple of minutes and adds about 0.2 GB on disk. To compare a new build with the installed one, add `--into <folder>`: the working folders stay unchanged.

## Where the selection is stored

| File | What it holds |
| --- | --- |
| `~/Library/Application Support/Qwen Switch/version.json` | The selected version and the previous value of `cache.ssd_cache_dir` from the oMLX settings. The panel, `qwen-switch` and the Splash launch service read it. |
| `~/.omlx/settings.json` | `model.model_dirs`, `model.model_dir` and `cache.ssd_cache_dir` for the selected version. The panel changes only these three fields, and only while neither engine is running. The oMLX menu app can stay open. |
| `~/.omlx/settings.json.pilot-backup` | A copy of the file from before the last such write. Only the latest copy is kept. |

Without `version.json`, the original version runs. If the file is damaged, the panel keeps working and says **The version file is damaged.** **Repair** writes the running version to the file and leaves the server alone. If the panel cannot tell what is running, the key is **Load**: it writes Original and restarts the server. If the server is off, **Start** repairs the file. To write the other version, choose it in the **Uncensored** row first.

For Original, the panel returns `cache.ssd_cache_dir` to the value it had before the switch, including "not set". It does this only if the file still holds the path that the panel wrote.

In `model_dirs`, the panel changes only its own entry: `~/.omlx/models` or `~/.omlx/models-uncensored`. Your folders and their order stay as they are. If the list has two of the panel's entries, one stays. If it has none, the panel adds its own entry first. The panel touches `model_dir` only when that field is empty or points to one of the panel's folders.

The oMLX settings follow the selection every time it changes, even if Splash starts next or the server shuts down. So when you start oMLX from its menu bar app, it loads the version you selected last, not the one you used before the switch.

The versions use separate cache folders. Original keeps the folder set in oMLX, normally `~/.omlx/cache`, and Uncensored uses `~/.omlx/cache-uncensored`. If they shared one, a request to one version would get cached blocks computed by the other, because both use the same model name. Splash keeps its cache only in memory and clears it on restart.

## Starting without the panel

The command `qwen-switch splash|omlx` takes the version from the same file and prints it next to the engine. The launchd service reads the same file when it starts Splash.

If oMLX was started from its menu bar app with a different models folder, the screen says which version runs and which one is set, and **Load** restarts the server with the one that is set. To keep the running version, choose it in the **Uncensored** row and press **Switch**: this restarts the server too. A saved setting does not count as proof: the panel checks Splash by its process arguments, and oMLX by `model_path` from its API.

If the server is running but its folder is neither of the panel's two, the screen says **Unknown weights on the server**, and **Load** replaces them with the selected version. `qwen-switch status` reports the same: `splash unknown`. The panel does not name the selected version instead, because the selection proves nothing.

## If the switch fails

A failure at any step brings back the previous engine, version and limits, and the panel then shows **Previous settings restored**. The message **Recovery needs attention** means that the previous state could not be restored: open the [engine log](./diagnostics.md) and check which version is running now.

[Restore](./recovery.md) brings back the profile, engine and version from the restore point.
