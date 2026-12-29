---
type: Playbook
title: "Long pauses and cut-off answers"
description: "How to tell a model that is still reading the context from a stopped task, and what to check in the log."
tags: [qwe-qwe-pilot, diagnostics, splash, omlx, bb]
sources:
  - resource: "qwe-qwe pilot 1.1, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/Panel.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.1, Tests/long-context.mjs"
  - resource: "Pi 1.11.0, pi-ai/dist/api/openai-completions.js"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T11:26:22Z"
---

# Long pauses and cut-off answers

First refresh the window with **⌘R**. Check three things: the engine state, the processing progress and the task status in bb. A ready server does not by itself mean that the task is finished.

## The model is silent

| In the window | What is happening | What to do |
| --- | --- | --- |
| **Standby** | The server is available, but the model is unloaded from memory. | Send a request and give the engine time to load the model. |
| **Loading** | The engine is loading or restoring the model. | Wait. If the state does not change, open the log. |
| **Reading** | Splash is reading the input tokens. | Refresh and compare the counters. If the number of tokens read is growing, the task is making progress. |
| **Generating** | The engine is processing the request. | Watch the number of generated tokens, if the engine reports it. |
| **Ready** and **Qwen is busy in bb** | The server is idle, but the bb task may still be waiting for a tool or for you. | Open the chat and check the last step and any pending approvals. |
| **Offline** or **Stopped** | The server is not accepting requests. | Check the selected engine and [start the server](./quick-start.md). |
| **Error** | The panel found a failure or could not read the state. | Read the message below the settings and check the log. |

**Speed** shows the average generation speed in tokens per second. It does not tell you how long you will wait for the first word. **Memory** shows the memory allocated by Splash or used by the model in oMLX. **Memory pressure** reflects the load on the Mac's memory. A dash means the value is not available.

## The answer was cut off

1. Compare the last result in bb with the original task. Check whether there is a final answer and whether every requested action was done.
2. If the request data includes `finish_reason` or `stopReason`, check it. The value `length` points to a length limit. With `stop`, check what the model actually returned.
3. If the response hit its limit, try raising [Longest response](./profiles.md) or ask for the result in parts. If the window is full, check [history compaction](./compaction.md).
4. To continue, name the last step you verified and ask the model to check its result first. This lowers the risk of repeating an action that is already done.

## Foreign words in a Russian answer

Both [model versions](./model-versions.md) insert Chinese characters and words that mix alphabets, and it happens more often in oMLX. The cause has not been found. An untested guess: in oMLX the model has no `top_k` set, so 0 applies, while the model's authors recommend 20.

## Where to find the details

Open **… → Show Engine Logs**. For Splash the panel opens `~/Library/Application Support/Qwen Switch/logs/`, and for oMLX it opens `~/.omlx/logs/`. Match the time of the request and the error with the last step in bb. If the server does not start after a settings change, go to [Sync and restore](./recovery.md).
