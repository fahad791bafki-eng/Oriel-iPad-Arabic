# Oriel iPad Arabic Edition (experimental)

Source: https://github.com/Ventspew/openoriel/tree/v1.0.0-71 (upstream Apache-2.0 license and notices retained in the cloned source).
This repository contains build scripts and localization changes, not the complete upstream source.

The workflow clones upstream Build 71, adds an adaptive launch storyboard and 141 Arabic UI strings, and builds an unsigned IPA with Xcode 26 or newer. Original bundle ID and extension engine are preserved. No credentials or paid AI services are required.

GitHub Actions: download the IPA artifact from a successful run and sign it separately. For local macOS builds, install XcodeGen and run bash build.sh.

The fullscreen fix is experimental; it has not been validated on an iPad. Arabic resource availability does not guarantee complete runtime translation; hardcoded and extension UI strings may remain English. Test in both orientations, verify TWP and back up browser data before reinstalling.
