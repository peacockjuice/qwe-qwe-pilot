---
type: Reference
title: "How qwe-qwe pilot works"
description: "How the AppKit panel, Python and the engines exchange data, and where the settings are stored."
tags: [qwe-qwe-pilot, architecture, appkit, python, pi]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/Pilot.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/Panel.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/Lcd.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.2, Sources/engine.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T16:21:58Z"
---

# How qwe-qwe pilot works

The panel manages one local model, `omlx-local/Qwen4-35B-A3B-oQ4e-mtp`. Pi sends requests to `http://127.0.0.1:8000/v1`. Both engines use the same port, so the panel runs only one at a time. After a switch, bb still sees the same address and model ID.

## Where to find the logic

Source paths are relative to the project root.

| File | Responsibility |
| --- | --- |
| `Sources/App.swift` | Only `main`. The tests have their own, so it stands alone |
| `Sources/Pilot.swift` | The app: the window, the macOS menu, the menu bar item, how often the server is read, and protection against quitting while settings are changing |
| `Sources/Panel.swift` | The silver case, and `Glass`: the display with its drawing, mouse, keyboard, tooltips and VoiceOver |
| `Sources/Screens.swift` | Which screen is open, where the cursor is, and what every key and click does |
| `Sources/Lcd.swift` | The dots: letters, icons, the goose and the snake |
| `Sources/Theme.swift` | The colors of the light and dark themes |
| `Sources/Mark.swift` | The goose outside the window: app icon and menu bar |
| `Sources/State.swift` | Profiles, the reserve calculation, the edits, the live speed and the messages. `Bridge` holds everything outside the panel, and `Bridge.call` starts the Python process |
| `Sources/pilot.py` | The `snapshot`, `bb` and `change` commands, parameter checks, writes and rollback |
| `Sources/engine.py` | The port owner check, the local API, starting Splash through launchd and controlling oMLX through its CLI |

The window is plain AppKit. So the tests can [drive the real panel](./testing.md) with mouse and keyboard events in a window that is never shown.

There is no running clock. Every change of the picture sets the time of the next one, and a window that is still or that nobody can see sets none. The panel reads the server every 2.5 seconds in front and every 10 seconds behind other windows. A closed or minimized window reads nothing.

## How the window looks

The project owner chose the look. Keep to these rules when you change it:

- The display is a one-bit screen of 110 by 154 dots. A dot is ink or paper. The only shades are the slow fade between the two and the soft shadow in the light theme.
- Only what Return acts on is solid. A frame marks the key that Command-Return presses.
- The dark theme swaps ink and paper and darkens the case. There is no backlight.
- Nothing stops a running server before the screen has warned about it. The second click of a double click does nothing on a screen that the first one opened.
- The letters, the icons and the goose are the project's own, drawn in `Sources/Lcd.swift`.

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

1. The panel sends Python a command with the profile and engine values it expects to find. The response comes back as JSON.
2. `change` takes `switch.lock`, compares the expected values with the current data, and checks whether the engine or any reachable Qwen4 chat is busy.
3. `commit` checks the port owner and the server state, then changes the files that need it. If oMLX is running, the new limits can go through the local API. When the engine changes, the panel stops the previous one first.
4. `verify` checks the model, version and context size of the running server. After a stop, it checks that the port is free. If something fails while a change is being applied, the code tries to bring back the original files, version and engine.
5. To update the limits, `sync_bb` checks once more that the matching chat is idle and calls `bb thread stop`. If bb is unavailable, the panel keeps the flag so that you can [repeat the update](./recovery.md).

A separate action of `change`, `copyReasoning`, does the [one-time copy of the level](./bb-reasoning.md). It compares the list of chats and their levels with the set you confirmed, and calls `bb thread update` only for the chats that need it.
