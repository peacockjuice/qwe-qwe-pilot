---
type: Reference
title: "How qwe-qwe pilot works"
description: "How SwiftUI, Python and the engines exchange data, and where the settings are stored."
tags: [qwe-qwe-pilot, architecture, swiftui, python, pi]
sources:
  - resource: "qwe-qwe pilot 1.1, Sources/App.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/Panel.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.1, Sources/engine.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T11:49:30Z"
---

# How qwe-qwe pilot works

The panel manages one local model, `omlx-local/Qwen4-35B-A3B-oQ4e-mtp`. Pi sends requests to `http://127.0.0.1:8000/v1`. Both engines use the same port, so the panel runs only one at a time. After a switch, bb still sees the same address and model ID.

## Where to find the logic

Source paths are relative to the project root.

| File | Responsibility |
| --- | --- |
| `Sources/App.swift` | The window, the macOS menu, and protection against quitting while settings are changing |
| `Sources/Panel.swift` | The window: header, lists of allowed values, Advanced and confirmations |
| `Sources/Theme.swift` | Light and dark theme colors, rows, switches and buttons |
| `Sources/Mark.swift` | The goose: app icon, window header and menu bar |
| `Sources/State.swift` | Profiles, the reserve calculation, form state, and starting the Python process through `Bridge.call` |
| `Sources/pilot.py` | The `snapshot`, `bb` and `change` commands, parameter checks, writes and rollback |
| `Sources/engine.py` | The port owner check, the local API, starting Splash through launchd and controlling oMLX through its CLI |

The project owner chose how the window looks: no status dots, "·" separators, borders, gradients or icons in rows, apart from the chevrons. `Sources/Theme.swift` explains what the colors mean.

## Where the values are stored

| File | What matters in it |
| --- | --- |
| `~/.pi/agent/models.json` | The provider address, and `contextWindow` and `maxTokens` for this model |
| `~/.pi/agent/settings.json` | The Pi-wide `defaultThinkingLevel`, whether compaction is on, and the Qwen4 parameters in `compaction.modelOverrides` |
| `~/.omlx/model_settings.json` | `max_context_window` and `max_tokens` for the model. Splash reads its context length from here at startup. |
| `~/Library/Application Support/qwe-qwe pilot/preferences.json` | The preferred engine and `reloadPending`, the flag for an unfinished limits update |
| `~/Library/Application Support/qwe-qwe pilot/previous.json` | The previous profile, engine and model version, used to restore them |
| `~/Library/Application Support/Qwen Switch/version.json` | The selected [model version](./model-versions.md). The panel, `qwen-switch` and the Splash launch service read it |
| `~/.omlx/settings.json` | The models folder and the cache folder of the current version. The panel changes only these fields, and only while neither engine is running |

The panel keeps the automatic calculation mode in the macOS user defaults under the key `automaticSizing`. The files do not tell you the level of a particular chat. For that, the panel asks bb for `executionOptions.reasoningLevel`.

## How a change is applied

1. SwiftUI sends Python a command with the profile and engine values it expects to find. The response comes back as JSON.
2. `change` takes `switch.lock`, compares the expected values with the current data, and checks whether the engine or any reachable Qwen4 chat is busy.
3. `commit` checks the port owner and the server state, then changes the files that need it. If oMLX is running, the new limits can go through the local API. When the engine changes, the panel stops the previous one first.
4. `verify` checks the model, version and context size of the running server. After a stop, it checks that the port is free. If something fails while a change is being applied, the code tries to bring back the original files, version and engine.
5. To update the limits, `sync_bb` checks once more that the matching chat is idle and calls `bb thread stop`. If bb is unavailable, the panel keeps the flag so that you can [repeat the update](./recovery.md).

A separate action of `change`, `copyReasoning`, does the [one-time copy of the level](./bb-reasoning.md). It compares the list of chats and their levels with the set you confirmed, and calls `bb thread update` only for the chats that need it.
