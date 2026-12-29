---
type: Playbook
title: "Checks before a release"
description: "Which tests to run, what they do not show, how to compare versions, and how to check the engines, long context and bb."
tags: [qwe-qwe-pilot, testing, acceptance, bb, pi]
sources:
  - resource: "qwe-qwe pilot 1.1, Tests/test_pilot.py"
  - resource: "qwe-qwe pilot 1.1, Tests/test_install.py"
  - resource: "qwe-qwe pilot 1.1, Tests/Render.swift"
  - resource: "qwe-qwe pilot 1.1, Tests/live.py"
  - resource: "qwe-qwe pilot 1.1, Tests/long-context.mjs"
generated:
  by: "claude-code/claude-opus-5-6"
  at: "2026-12-29T12:18:00Z"
---

# Checks before a release

Choose a check by the part of the project you changed. Run the commands from the project root.

## Without changing your live settings

```sh
/usr/bin/python3 -I -B Tests/test_pilot.py -v
/usr/bin/python3 -I -B Tests/test_install.py -v
build/Render --test
```

- **Python** checks settings in temporary files, rollback, protection of a busy server, and work with a simulated bb. Separate suites cover the [model version](./model-versions.md): writing the version file while the engine is stopped, restarting when the version changes, going back after a failure to the version that was running, and editing the oMLX settings without exposing the key. Another suite starts a real process with a space in its path and reads its arguments the same way the panel reads them from Splash. The tests passed if you see `OK`.
- **Installer** runs `install.py` in a temporary home folder, with a tiny signed app in place of the build. It checks a first install, an update with its backup, the return to the previous state after a late failure, and the stop before any change when the `Qwen Switch` folder or the build is missing. It takes about half a minute. The tests passed if you see `OK`.
- **Swift** checks three profiles with four reasoning levels, manual limits, reset, the pending reload flag and the Uncensored switch. This includes a mismatch with the version that is really running, and a damaged version file that must leave the panel usable. The tests passed if you see `PASS`. After you edit Swift code, [rebuild the project](./build-and-install.md) first.

Without arguments, `build/Render` saves snapshots of the window states to `build`: from normal work to loading, an error and a version mismatch, and also the Advanced window. The main states are in both the light and dark themes, the others in one. The readings on them are sample values. `build/Render --readme` creates the README images: it composes them from the same panel and puts them in `docs/images`.

### What these checks do not show

- **Stubs hide bugs.** 55 tests passed even though Splash would not have started because of a space in the path. Test the code that reads processes and engine responses against a real process. A test for a fixed bug must fail on the old code.
- **Snapshots do not test clicks.** The states in `Tests/Render.swift` are set by hand. Set the fields the way `pilot.py` does: when the versions differ, it also turns on `drift`, and without it the snapshot has no main button.
- **The installer tests never open an app.** They do not show that an update quits the running panel, and the late failure in them is simulated. Check the quit by hand: run `install.py` again while the panel is open.
- **The README images depend on the header height.** If the header height changes, adjust `settings` in `Tests/Showcase.swift`.

## Comparing versions and engines

- Measure **speed** on AC power, not right after a build, with the same requests and in the order A → B → A. On a Mac with a drained battery it dropped by half, and different requests in Splash give from 76 to 183 tokens per second.
- Compare **quality** on hundreds of questions with known answers. Even two identical models usually fail a threshold of "worse in no more than 3 pairs out of 10".

## On a live Mac

Both scripts use the local model. Run them one at a time, when the server and the chats are idle. They expect Splash, Balance and **Pi default reasoning** set to High at the start. If the current settings differ, note them, apply these through the panel, and put the old ones back at the end: the tests return only to the state they started from.

### Switching engines

```sh
/usr/bin/python3 -I -B Tests/live.py --run-on-idle-mac
```

The test uses the Python module from the **installed app**. It talks to bb, changes your live limits, and switches and restarts the servers. The files `preferences.json` and `previous.json` can change: compare them with the originals after the last server stop. Before you run the test, check that the right version is installed and bb is available.

If the check succeeds, both engines answered, the three Pi and oMLX files have their original contents again, and the chat levels are unchanged. The output should end with `bb levels preserved`. After a failure, check the [state and restore it](./recovery.md).

### Long context in Pi

```sh
node Tests/long-context.mjs --run-on-idle-mac
```

The script uses the libraries of the installed Pi version and an artificial conversation kept in memory. It checks the answer to a request longer than 68,000 tokens, then crosses the compaction threshold. The script triggers the compaction itself and checks whether the model remembers the control values from both parts of the conversation. The expected output is `PASS`. If an answer does not match, read it before you blame the app: the wording varies between runs, and an ambiguous question once failed this test although the model remembered everything.

## A separate check through bb

The long Pi test does not use the bb interface. To check the whole chain, use a dedicated Qwen4 test chat.

1. Ask the model to run two commands in sequence: read the name of the installed app from `Info.plist`, then verify the signature of the app with that name.
2. Check both commands, their results and the final answer in the history. A finished status alone does not confirm both steps.
3. To check syncing, write down the levels of two idle test chats. Apply another profile, check the levels and return to the original profile.

A successful short scenario confirms that tools work. Judge a long autonomous task in bb separately, by its final result.
