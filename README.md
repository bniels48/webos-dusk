# Dusk

Night-shift / f.lux style warm color schedule for rooted LG webOS TVs, installable from Homebrew Channel.

- Three phases: **daytime**, **nighttime** (starts at sunset or a set time) and **bedtime** (set by you), each with its own warmth.
- Bedtime can also dim the backlight, down to the lowest setting.
- Location is set by ZIP code (US) so sunset/sunrise are computed on the TV.
- Works on every picture mode, per HDMI input. Originals are saved and restored when Dusk is turned off or removed.
- Press **yellow three times** on the remote to skip bedtime tonight (stays at nighttime until sunrise).
- Sliders preview for 10 seconds when you move them.

## Install

In Homebrew Channel add this repository URL:

    https://raw.githubusercontent.com/bniels48/webos-dusk/main/repo.json

Then install **Dusk** and open it. Requires a rooted TV with Homebrew Channel.

## Build

Pushing a tag `vX.Y.Z` runs the release workflow, which builds the IPK and attaches it and its manifest to a GitHub release.
