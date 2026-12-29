---
type: Playbook
title: "Start and switch engines"
description: "How to start Qwen4, switch between Splash and oMLX, or free up memory."
tags: [qwe-qwe-pilot, splash, omlx, macos]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/Pilot.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Start and switch engines

For everyday work, start with **Splash** and **Balance**. You can keep the reasoning level you already chose in bb.

## First request

1. Open `~/Applications/qwe-qwe pilot.app`. If the app is already running, click the goose in the menu bar and choose **Show qwe-qwe pilot**.
2. Choose an engine in the **Engine** row and a [profile](./profiles.md) in the **Profile** row. An edited row gets an asterisk. The line under the goose names the [weights](./model-versions.md) that are loaded now and the engine, for example **Original, Splash**. Hover over it to see the actual context size.
3. Press the framed key at the bottom: it starts the server or applies your edits. Without a frame there is nothing to settle. Wait for **Ready**. If the server is already **Ready** or **Standby** and you have no edits, go straight to the request.
4. In bb, select the local Qwen4 through Pi. Send a short request: "What is 25 + 17? Answer with one number." The expected answer is `42`.

## Keyboard and mouse

What looks solid is what Return acts on: a row or a key.

| Key | What it does |
| --- | --- |
| Up, Down | Move the cursor. After the last row it goes to the keys at the bottom. |
| Left, Right | Change the value in a row, or choose between the two keys. |
| Return | Opens the list of a row, or presses the solid key. Return on a row never touches the server. |
| Command-Return | Presses the framed key from any row. |
| Esc | Closes the screen. Edits stay: only **Reset** drops them. |
| Command-R | **Refresh**: reads the server again. |
| Command-S | **Save Only**: saves the edits and leaves the server off. It works only while the server is off. |
| Command-C | **Copy Message**: copies the message on the screen in full. |

The mouse does the same: click a row, an arrow, a list item or a key. The wheel moves through a list. Hover over a row, a scale or a key for an explanation. The window moves by its top strip.

## What the keys at the bottom do

The key names the step that fits the current state. Before **Switch**, **Load** or **Restart** interrupts a running server, the screen says so.

| Key | Action | Stops a running server |
| --- | --- | --- |
| **Start** | Starts the selected engine with the settings on the screen. | It is off |
| **Apply** | Saves the edits. | No |
| **Switch** | Starts the other engine, or the same one with the other [weights](./model-versions.md). | Yes |
| **Restart** | Starts Splash again with another context size. | Yes |
| **Load** | Replaces weights that do not match your selection. | Yes |
| **Sync** | Puts the saved limits on the server and in Pi. | No |
| **Repair** | Writes a damaged version file again. | No |
| **Reload** | [Sends the new limits to bb](./recovery.md). | No |
| **Stop** | Stops the server and frees its memory. It asks first. | Yes |

While Qwen is busy, you can change the rows, but not apply them: **Wait for Qwen** appears instead of the key.

Before you switch engines, wait until all Qwen requests and tasks in bb have finished. Select **Splash** (DFlash 2) or **oMLX** (MTP) and press **Switch**. A snake crawls while the engine loads. Then **Done** names the engine that runs. The provider name in bb may contain oMLX even while Splash is running.

## Quit or stop

Closing the window leaves the app in the menu bar. **Quit qwe-qwe pilot** closes the panel, and the server keeps running. During a change the app does not quit.

To unload the model, press **Stop**, and press **Stop** again to confirm. If another key has taken its place, open **Menu → Stop**. There is no menu while you have unsaved edits: apply or reset them first. **Menu → Restart** starts the engine again with the same settings.

If the server is not ready for a request, see [what each state and error means](./diagnostics.md).
