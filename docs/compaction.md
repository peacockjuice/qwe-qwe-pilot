---
type: Reference
title: "History compaction in Pi"
description: "When Pi writes a summary, and how to set Recent history and Reserved space by hand."
tags: [qwe-qwe-pilot, pi, compaction, context]
sources:
  - resource: "qwe-qwe pilot 1.1, Sources/State.swift"
  - resource: "qwe-qwe pilot 1.1, Sources/pilot.py"
  - resource: "qwe-qwe pilot 1.1, Tests/long-context.mjs"
  - resource: "Pi 1.11.0, pi-coding-agent/dist/core/compaction/compaction.js"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T11:26:22Z"
---

# History compaction in Pi

Pi tracks how much space the conversation takes. When its estimate goes over the threshold, Pi can replace the early part of the conversation with a summary. The threshold is **Context window minus Reserved space**.

- **Recent history** sets roughly how much of the latest messages Pi keeps in full. The cut falls between messages, so one large message can push the actual amount higher.
- **Reserved space** leaves room for the work that follows. With the same window, a larger reserve means an earlier summary.

## Automatic calculation

When **Automatic compaction settings** is on, the panel recalculates both values each time the limits change.

1. It adds 8K to **Longest response** if the context is 64K or more, or 4K if the window is smaller. The result is the reserve.
2. For the history, it takes the smallest of three values: one eighth of the context, 16K, or what is left after subtracting the reserve and 8K. The automatic value never goes below 4K.
3. The panel checks that the chosen values fit in the window.

## Manual calculation

In **Advanced**, turn off **Automatic compaction settings**. The switch only unlocks the manual settings. Compaction itself stays on in Pi when you apply a profile.

- The reserve must be at least 4K larger than the longest response.
- After you subtract the history and the reserve, at least 8K must remain for instructions and tools.

For example, with a 64K window and a 16K response, you can choose a 24K reserve and 12K of history. The threshold is then 40K, and 28K remains after subtracting the history and the reserve. Check the hint, click **Done** and apply the settings.

To go back to the standard values, choose a [ready-made profile](./profiles.md).
