# qwe-qwe pilot

A macOS panel, in SwiftUI and Python, that manages a local Qwen4. Start from [docs/index.md](docs/index.md): it lists the guide for each topic.

This repo is public. Commit with the owner's GitHub noreply address: a fresh clone does not set it. Keep keys and personal paths out of files and commits.

## Checks

```sh
./build.sh
/usr/bin/python3 -I -B Tests/test_pilot.py
/usr/bin/python3 -I -B Tests/test_install.py
build/Render --test
```

If `build.sh` fails in a sandbox, read why in [Build and install](docs/build-and-install.md). Before you trust a green run, read what these checks do not show in [Checks before a release](docs/testing.md).

## Only with the owner's consent

Ask before you run `install.py`, `Tests/live.py` or `Tests/long-context.mjs`. They work on the installed app and the live server, not on test copies. `Tests/test_install.py` needs no consent: it runs the installer in a temporary home folder.

## Docs

`docs/` is an [OKF v0.3](https://github.com/open-knowledge-format/open-knowledge-format/blob/main/SPEC.md) bundle in English. Each fact lives in one guide, and other places link to it.

- When you add or change a guide, update its entry in `docs/index.md`: same title and same description as in the guide's frontmatter.
- Check each label and behavior you describe against `Sources/`: the guides have drifted from the code before.
- When you change what a guide says, set `generated` to yourself and the current UTC time.
