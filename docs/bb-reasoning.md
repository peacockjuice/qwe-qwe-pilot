---
type: Playbook
title: "Reasoning in bb chats"
description: "Where to set the level for one chat, and how to copy the Pi setting to several chats once."
tags: [qwe-qwe-pilot, bb, reasoning, pi]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.2, Tests/test_pilot.py"
  - resource: "Local Qwen4 configuration in Pi, reasoning level mapping for bb"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Reasoning in bb chats

For one chat, open the model picker in bb and set **Reasoning** for the local Qwen4. Check the level in a new chat too. bb can fill in its own value.

| In bb | In Pi | Example task |
| --- | --- | --- |
| **None** | **Off** | Format a finished text |
| **Low** | **Low** | Make a small edit |
| **High** | **High** | Find the cause of a bug and check the fix |
| **XHigh** | **XHigh** | Compare several complex solutions |

You can keep one shared [Balance profile](./profiles.md), and use Low for copyediting and High for programming. If you switch to Speed, both chats get the new limits and keep their own levels.

## The Pi default

**Advanced → Reasoning** sets the level for clients that do not send their own. Choose a level, go back to the home screen and [apply it](./quick-start.md). When bb sets a level for a chat, the level from bb applies.

## How to set one level for all chats once

The panel counts visible, unarchived Pi chats that use this local Qwen4. The command also changes matching chats in other projects. If you want to keep different levels, skip this step.

1. Save the **Reasoning** level you want. Wait until all matching chats are idle.
2. Open **Menu → Chats**. The key **Copy** appears when bb is connected, no changes are pending and at least one level differs.
3. Press **Copy**. Check the level and the number of chats in the question. Press **Copy** again, or **Back** to leave them alone.

If the chats or their levels change before you confirm, the panel reports it and copies nothing. Open **Menu → Chats** again and check the number. If only some levels were copied, check the level in each chat.

After the copy, you can set each level independently again. If bb missed a limits update, use [Reload](./recovery.md).
