---
type: Playbook
title: "Start and switch engines"
description: "How to start Qwen4, switch between Splash and oMLX, or free up memory."
tags: [qwe-qwe-pilot, splash, omlx, macos]
sources:
  - resource: "qwe-qwe pilot 1.1, Sources/App.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/Panel.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/State.swift"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T11:49:30Z"
---

# Start and switch engines

For everyday work, start with **Splash** and **Balance**. You can keep the reasoning level you already chose in bb.

## First request

1. Open `~/Applications/qwe-qwe pilot.app`. If the app is already running, click the goose in the menu bar and choose **Show qwe-qwe pilot**.
2. Choose an engine in **Engine** and a [profile](./profiles.md) in **Profile**. The line under the Qwen4 name shows which [weights](./model-versions.md) are loaded now, and on which engine. Hover over the name to see the actual context size. Your selection is marked in green, and the **Uncensored** switch in brass.
3. To start the server or apply your edits, use the main button at the bottom right. It is hidden when there is nothing to apply. Wait for **Ready**. If the server is already **Ready** or **Standby** and you have no edits, go straight to the request.
4. In bb, select the local Qwen4 through Pi. Send a short request: "What is 25 + 17? Answer with one number." The expected answer is `42`.

## What the main button does

| Label | Action |
| --- | --- |
| **Start Server** | Starts the selected engine with the saved settings. |
| **Save & Start** | Saves the changes and starts the server. To leave it off, choose **… → Save Only**. |
| **Apply Changes** | Saves the changes without restarting the server. |
| **Apply & Restart** | Restarts Splash with the new context size. |
| **Switch Engine** | Stops the current engine and starts the selected one. |
| **Switch Version** | Restarts the engine with the weights of the selected [model version](./model-versions.md). If the version file is damaged, it also rewrites the file. The engine then restarts only if it runs another version. |

Before you switch engines, wait until all Qwen requests and tasks in bb have finished. Select **Splash** (DFlash 2) or **oMLX** (MTP) and click **Switch Engine**. Wait for the line under Qwen4 to update. The provider name in bb may contain oMLX even while Splash is running.

## Quit or stop

Closing the window leaves the app in the menu bar. **Quit qwe-qwe pilot** closes the panel, and the server keeps running. To unload the model, click **Stop** and confirm.

If the server is not ready for a request, see [what each state and error means](./diagnostics.md).
