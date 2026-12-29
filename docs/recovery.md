---
type: Playbook
title: "Sync and restore"
description: "When to use Reset, Reload and Restore, and what to do when applying changes fails."
tags: [qwe-qwe-pilot, recovery, bb, pi, backup]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.2, Tests/test_pilot.py"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Sync and restore

Choose the action by what has already changed. **Reset** drops the edits on the screen. **Menu → Restore** loads the previously saved values for review. **Reload** sends the limits to bb again.

## The changes are not applied yet

- **Back** and Esc close a screen and keep your edits. **Reset** on the home screen drops all of them.
- If the screen says that the settings changed elsewhere, the saved values were changed outside the panel after you began to edit. The framed key writes your edits over them. To see the new values first, note your edits and press **Reset**.

## The profile is saved, but bb uses the old limits

When the limits change, the panel releases the loaded Pi process of each matching idle chat. The next message in the chat loads the settings again. The chat text and the chosen reasoning level are kept.

1. Open **Menu → Chats**. If it says **bb is unavailable**, restore the connection to bb and open the screen again.
2. If **bb needs the new limits** appears on the home screen, wait for the tasks to finish. Apply or reset any remaining edits.
3. Press **Reload**. Make sure the message is gone. Open the chat and check the next request.

If the server is off, the key is **Start**: it sends the limits too. The note **Limits saved. Use Reload Limits when bb is idle.** means the same key, **Reload**.

The message **Server and Pi limits differ** points to a different problem: the server or Pi does not have the saved limits. Press the framed key. **Sync** keeps the server running. **Restart** appears when Splash needs another context size.

## How to return to the previous profile

1. Choose **Menu → Restore**. The item is there only when it would change something. The previous values appear as edits, and nothing is saved yet.
2. Check the engine, the context and the response. In **Advanced**, also check **History**, **Reserve** and **Reasoning**.
3. Wait for Qwen to finish and press the framed key. If the server is off and you do not need to start it, choose **File → Save Only** in the macOS menu.

The panel keeps one restore point: the previous profile, engine and [model version](./model-versions.md). It does not include the levels of individual chats. A restore point from an earlier build has no version, so the current version stays.

## If applying the changes fails

- **Previous settings restored** means that the panel brought back the previous engine, model version and limits. Check the state on the home screen.
- **Recovery needs attention** means that the panel could not confirm the recovery. Check the [engine log](./diagnostics.md) and whether the previous profile is available. If the app files are damaged, find the [installation backup](./build-and-install.md).
- If the home screen says that other or **Unknown weights** are running, or that the version file is damaged, see [Model version](./model-versions.md).
- If a message says that another process is using port 8000, find out which service took it. The panel leaves the unknown process running.
