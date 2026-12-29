---
type: Reference
title: "Profiles and response limits"
description: "How to choose Speed, Balance or Quality, and how much room each one leaves for the conversation."
tags: [qwe-qwe-pilot, profiles, context, max-tokens]
sources:
  - resource: "qwe-qwe pilot 1.2, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.2, Sources/Screens.swift"
  - resource: "qwe-qwe pilot 1.2, Tests/Checks.swift"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T14:30:04Z"
---

# Profiles and response limits

**Context** limits the instructions, messages, tool results and response taken together. **Response** limits a single model call, including its reasoning. A multi-step task can take several such calls.

## Choose by task

| Profile | When to choose it | Context | Response up to | History | Reserve | Compaction threshold |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **Speed** | Short edits and small requests | 64K | 8K | 8K | 16K | 48K |
| **Balance** | Everyday work with code and long chats | 128K | 16K | 16K | 24K | 104K |
| **Quality** | A long answer in one call, such as a detailed report | 128K | 24K | 16K | 32K | 96K |

Here 1K is 1,024 tokens. The thresholds follow [Pi's compaction rules](./compaction.md).

**Quality** is an experimental profile. It gives the response 8K more than Balance does, so Pi starts compacting the history 8K earlier. Switching to Quality does not by itself raise [Reasoning in bb](./bb-reasoning.md). Pi can reduce the response limit when the window is almost full.

## Your own limits

Choose a value in the **Context** or **Response** row. If your combination of limits, history and reserve matches none of the three profiles, **Profile** shows **Custom**. Then [apply the edits](./quick-start.md): the question on the screen says whether the server restarts.

When you choose a ready-made profile, the panel goes back to calculating the history and reserve automatically. To keep [manual values](./compaction.md), choose the profile first, then open **Advanced**.

The lists go up to 1M of context and a 128K response. Before you raise the limits, check the [memory pressure on your Mac](./diagnostics.md) with a typical request.
