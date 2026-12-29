---
okf_version: "0.3"
title: "qwe-qwe pilot 1.1"
description: "A guide to running a local Qwen4 on a Mac and maintaining qwe-qwe pilot."
license: MIT
---

# qwe-qwe pilot 1.1

This panel manages a local Qwen4 35B-A3B on a Mac. Choose the engine and the shared limits in the panel. Set the reasoning level for each chat in bb.

## Settings

- [Start and switch engines](./quick-start.md) - How to start Qwen4, switch between Splash and oMLX, or free up memory.
- [Model version: Original and Uncensored](./model-versions.md) - How to turn on Heretic v3, how the panel detects the running version, and what to do when it is not the one you selected.
- [Profiles and response limits](./profiles.md) - How to choose Speed, Balance or Quality, and how much room each one leaves for the conversation.
- [Reasoning in bb chats](./bb-reasoning.md) - Where to set the level for one chat, and how to copy the Pi setting to several chats once.
- [History compaction in Pi](./compaction.md) - When Pi writes a summary, and how to set Recent history and Reserved space by hand.

## If something goes wrong

- [Long pauses and cut-off answers](./diagnostics.md) - How to tell a model that is still reading the context from a stopped task, and what to check in the log.
- [Sync and restore](./recovery.md) - When to use Reset, Reload Limits and Restore, and what to do when applying changes fails.

## Development and testing

- [How qwe-qwe pilot works](./architecture.md) - How SwiftUI, Python and the engines exchange data, and where the settings are stored.
- [Build and install on a Mac](./build-and-install.md) - What the build needs and where each part comes from, what an agent sandbox blocks, how to install or update the panel, and where to find the backup.
- [Checks before a release](./testing.md) - Which tests to run, what they do not show, how to compare versions, and how to check the engines, long context and bb.
