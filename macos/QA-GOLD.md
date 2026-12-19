# Gold theme QA

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build --filter GoldThemeTests
```

Swift 6.0.3 on x86-64 Linux built the theme model and store and reported 4 tests with zero failures. A subsequent full-package run with local loopback enabled passed all 43 tests, including the revised Gold persistence assertions.

| Check | Result |
| --- | --- |
| Accent and preview | PASS. Tests cover ASCII hex normalization, fallback for malformed input, Windows-compatible default and hover colors, derived hover color and 45% background opacity. |
| Foreground contrast | PASS. Tests check at least 4.5:1 against representative dark, light and saturated accents and their hover colors. |
| Lock, restore and image selection | PASS. Locked themes resolve to the defaults, unlocked themes restore the saved values, and missing, remote or non-file image locations fall back. The saved theme survives a lock. |
| Persistence | PASS. Tests cover an absent file, round trips, replacement, rejecting credential-bearing picture URLs without replacing the saved data, and reporting malformed or invalid persisted theme values. |

**NOT TESTED** on this host. Native SwiftUI preview and applied rendering, invalid image decoding, picture-picker behavior, Dock icon and wordmark.
