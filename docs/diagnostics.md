---
type: Playbook
title: "Long pauses and cut-off answers"
description: "How to tell a model that is still reading the context from a stopped task, and what to check in the log."
tags: [qwe-qwe-pilot, diagnostics, splash, omlx, bb]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.2, Tests/long-context.mjs"
  - resource: "Pi 1.11.0, pi-ai/dist/api/openai-completions.js"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Long pauses and cut-off answers

Check three things: the engine state, the processing progress and the task status in bb. The panel reads the server every few seconds while its window is open, and **⌘R** reads it at once. A ready server does not by itself mean that the task is finished.

## The model is silent

The title of the home screen names the state.

| On the screen | What is happening | What to do |
| --- | --- | --- |
| **Checking** | The first reading has not come yet. | Wait. |
| **Standby** | The server is available, but the model is unloaded from memory. | Send a request and give the engine time to load the model. |
| **Loading** | The engine is loading or restoring the model. | Wait. If the state does not change, open the log. |
| **Reading** | Splash is reading the input tokens. The bar under the goose shows how much is done. | If the bar is growing, the task is making progress. |
| **Generating** | The engine is processing the request. | Watch the number of tokens under the goose. oMLX does not report it. |
| **Ready** with **Busy in bb** under the goose | The server is idle, but the bb task may still be waiting for a tool or for you. | Open the chat and check the last step and any pending approvals. |
| **Offline** | No server is running. | Check the selected engine and [start the server](./quick-start.md). |
| **Stopped** | The server is off, but the oMLX menu app or the Splash service still runs. | The same. To quit the engine too, choose **Menu → Stop**. |
| **Error** with the text **The server reports a fault.** | The engine runs, but reports that it is not healthy. | Restart it with **Menu → Restart**, or read the log. |
| **Error** with **Retry** | The panel could not read the state. | Read the message, check the log and press **Retry**. |

When something needs you, a short message takes the place of the goose. Click a warning to read it in full.

## Speed and memory

The scale on the left is speed, in tokens per second. It is full at 120. During an answer on Splash, it is the speed of that answer: the new tokens between two readings. Otherwise, and always on oMLX, it is the average of the server. Hover over the scale to see which one it is. The speed does not tell you how long you will wait for the first word.

The scale on the right is memory: allocated by Splash, or used by the model in oMLX. It is full at the memory of this Mac. When the memory pressure on this Mac rises, the scale blinks and **Memory is low** appears. Hover over the scale for the level of the pressure.

A dash means that there is no value, for example before the first answer after a start.

## The answer was cut off

1. Compare the last result in bb with the original task. Check whether there is a final answer and whether every requested action was done.
2. If the request data includes `finish_reason` or `stopReason`, check it. The value `length` points to a length limit. With `stop`, check what the model actually returned.
3. If the response hit its limit, try raising [Response](./profiles.md) or ask for the result in parts. If the window is full, check [history compaction](./compaction.md).
4. To continue, name the last step you verified and ask the model to check its result first. This lowers the risk of repeating an action that is already done.

## Foreign words in a Russian answer

Both [model versions](./model-versions.md) insert Chinese characters and words that mix alphabets, and it happens more often in oMLX. The cause has not been found. An untested guess: in oMLX the model has no `top_k` set, so 0 applies, while the model's authors recommend 20.

## Where to find the details

Choose **Menu → Logs**. For Splash the panel opens `~/Library/Application Support/Qwen Switch/logs/`, and for oMLX it opens `~/.omlx/logs/`. Match the time of the request and the error with the last step in bb. If the server does not start after a settings change, go to [Sync and restore](./recovery.md).
