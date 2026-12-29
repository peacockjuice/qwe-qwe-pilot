---
type: Playbook
title: "Sync and restore"
description: "When to use Reset, Reload Limits and Restore, and what to do when applying changes fails."
tags: [qwe-qwe-pilot, recovery, bb, pi, backup]
sources:
  - resource: "qwe-qwe pilot 1.1, Sources/Panel.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.1, Tests/test_pilot.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T11:49:30Z"
---

# Sync and restore

Choose the action by what has already changed. **Reset** discards the edits in the window. **Restore previous** loads the previously saved values for review. **Reload Limits** sends the limits to bb again.

## The changes are not applied yet

- **Cancel** in Advanced closes the advanced settings and drops the edits made there.
- **Done** carries them over to the main window. To save them, click the main button.
- If **Settings changed elsewhere** appears, note the edits you need, refresh the window with **⌘R** and click **Reset**. Check the current values before you make the edits again.

## The profile is saved, but bb uses the old limits

When the limits change, the panel releases the loaded Pi process of each matching idle chat. The next message in the chat loads the settings again. The chat text and the chosen reasoning level are kept.

1. If you see **bb unavailable**, restore the connection to bb and press **⌘R**.
2. If **bb needs to reload the limits** appears, wait for the tasks to finish. Apply or reset any remaining edits.
3. Click **Reload Limits**. Make sure the warning is gone. Open the chat and check the next request.

The message **The server and Pi limits differ** points to a different problem. Compare the limits in the main window and apply the values you need. On Splash, a context change requires a restart.

## How to return to the previous profile

1. Wait for Qwen to finish. Click **Restore previous** or **… → Restore Previous Settings…**.
2. Check the engine, the context and the response. In **Advanced**, also check the history, the reserve and **Pi default reasoning**.
3. Click the main button. If the server is off and you do not need to start it, choose **… → Save Only**.

The panel keeps one restore point: the previous profile, engine and [model version](./model-versions.md). It does not include the levels of individual chats. A restore point from an earlier build has no version, so the current version stays.

## If applying the changes fails

- **Previous settings restored** means that the panel brought back the previous engine, model version and limits. Refresh the window and check the state.
- A coral line under the model name usually means that the server is not running the selected version. Apply the selected version, or select the one that is running. The line is also coral in the next two cases and when the panel cannot read the status.
- The label **Unknown weights** means that the server loaded a folder the panel does not know. Apply the selected version to restart the engine with it.
- A message about an unreadable version file means that `version.json` is damaged. The panel keeps working: choose a version and click the main button to rewrite the file.
- **Recovery needs attention** means that the panel could not confirm the recovery. Check the [engine log](./diagnostics.md) and whether the previous profile is available. If the app files are damaged, find the [installation backup](./build-and-install.md).
- If a message says that another process is using port 8000, find out which service took it. The panel leaves the unknown process running.
