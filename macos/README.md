# DeathlyLauncher for macOS

DeathlyLauncher is a fan-made launcher for Wizard101 and Pirate101. It is unaffiliated with KingsIsle Entertainment. The macOS build targets macOS 13 Ventura or later on Intel and Apple silicon. Install each game separately.

## Launching games

This development build supports the tested US standalone Wizard101 and Pirate101 wrappers. Install each official app separately and complete its initial setup first. Apple silicon requires Rosetta for the tested Intel Wine runtimes. See [the verified layouts](RESEARCH.md). EU and Steam launch remain unavailable.

In Settings, use the detected application or browse to the installed bundle and save. **Open for manual sign-in** starts a game without a saved account, including on local builds without Keychain entitlements. With saved accounts, tick accounts in launch order and choose Launch.

### Experimental Wizard101 US sign-in

Build 9 includes the optional helper. To build it locally, set DEATHLY_ZIG to the executable path for Zig 0.13.0 before running build-app.sh. Builds without the helper support manual login only.

Quit existing Wizard101 clients and launchers. In Settings choose **Enable automated login**, accept the account lockout warning and save. Select exactly one Wizard101 US account and click Launch. Keep the official launcher in front and leave the fields untouched. Complete any verification, updates and Play prompt yourself. Multiple selections and Pirate101 use manual login.

The helper makes at most one submission. A refusal, warning or uncertain result leaves that account on manual sign-in. Check Activity and use **Reveal password**. No live login has been tested.

Activity reports startup, unexpected exits and version checks. A confirmed revision mismatch closes only the newly verified game and opens the official updater. If no revision appears and the game requests an update, close it and open the official app yourself. DeathlyLauncher never patches game files. Close game and Close games apply only to sessions verified during this run. If a client cannot be identified safely, close it yourself and restart DeathlyLauncher before retrying.

## Install and use after a signed release

1. Open `DeathlyLauncher-macOS.dmg` from the project's GitHub release and drag the app to Applications. If Applications requires administrator access, copy the app to your own `~/Applications` directory in Finder.
2. Open DeathlyLauncher from the copied location. In Settings, select the installed official Wizard101 or Pirate101 app.
3. Open the selected game and sign in through the official game client. The launcher can keep account metadata locally and store passwords in the macOS Data Protection Keychain. Re-enter passwords for any accounts previously saved on Windows.

Keep Gatekeeper and System Integrity Protection enabled. Use a signed and notarized release for installation. See the [compatibility notes](RESEARCH.md) and [platform parity matrix](PARITY.md) for supported paths and current limitations.

## Build and test locally

Use a Mac with Xcode and its command-line tools selected, and run these commands from the repository root.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swift test --package-path macos
./macos/build-app.sh local 0.0.0 1
open macos/dist/local-v0.0.0-1/DeathlyLauncher.app
```

The local build produces an ad-hoc app and disk image for testing on the build Mac. It omits the release provisioning profile and Sparkle feed credentials. Update installation is disabled.

### Local password storage

Use the packaged local app, build 7 or later, on a Mac with a Secure Enclave. Older local builds could fail with missing entitlement `-34018`. Quit any older copy before opening the new one. If a save failed, add the account again or edit its password. Test with a dummy account first.

Local builds use a separate, non-synchronizing login Keychain service for game passwords and Discord refresh tokens. Each item is authenticated and encrypted with AES-GCM using a key derived with the Secure Enclave. The hardware key uses `WhenUnlockedThisDeviceOnly`. Only ciphertext, a public key and the hardware-wrapped key representation go in the Keychain. No credential file is created. Account display names, usernames, game selections and IDs remain in local metadata.

Without the required hardware, use Settings to open a game for manual sign-in. If the login Keychain is locked or access is denied, saving fails. A replacement ad-hoc build may trigger a Keychain permission prompt. Signed releases use the provisioned Data Protection Keychain. The two stores do not share passwords or refresh tokens. Expect to re-enter passwords and reconnect Discord when switching builds. A failed operation never switches stores.

See [Apple’s Mac Keychain overview](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) and [Secure Enclave key storage](https://developer.apple.com/documentation/cryptokit/storing-cryptokit-keys-in-the-keychain).

### Capture screenshots

Run the debug executable from a logged-in macOS graphical session. Screenshot mode displays fixture data, writes PNGs to an absolute directory, and exits.

```sh
mkdir -p "$PWD/macos/dist/screenshots"
xcrun swift run --package-path macos DeathlyLauncher --capture-screenshots "$PWD/macos/dist/screenshots"
```

## Build a release

Build both platforms from the source for one stable `vX.Y.Z` tag. Choose an integer build number greater than the previous Mac release's `CFBundleVersion`. Keep the bundle identifier `com.deathlylauncher.macos`, Developer ID team, and Sparkle key stable across releases.

Before packaging, install the Developer ID Application certificate and private key in the release Keychain. Register the explicit Mac app ID in the Apple Developer account and obtain its Developer ID provisioning profile. The profile must authorize the app identifier and its Keychain access group. The script embeds that profile and signs the app with the matching application identifier, team identifier, and a single app-specific group. Store Apple notarization credentials in a `notarytool` Keychain profile. [Apple provisioning profile guide](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) · [Apple notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/)

Resolve the Swift package, then provision the Sparkle signing key once, or import the existing release key to the release Keychain. Keep the private key recoverable in secure storage.

```sh
xcrun swift package --package-path macos resolve
sparkle_tools="$PWD/macos/.build/artifacts/sparkle/Sparkle/bin"
"$sparkle_tools/generate_keys" --account deathlylauncher
```

Set the certificate name, provisioning profile path, and stored notarization profile name for your release machine. The Sparkle value passed to the build is the **public** key. Replace the example version and build number with the release values.

```sh
export DEATHLY_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export DEATHLY_PROVISIONING_PROFILE='/absolute/path/to/DeathlyLauncher.provisionprofile'
export DEATHLY_NOTARY_PROFILE='deathlylauncher-notary'
export DEATHLY_SPARKLE_PUBLIC_KEY="$("$sparkle_tools/generate_keys" --account deathlylauncher -p)"
./macos/build-app.sh release 1.2.3 123
```

The script builds both architecture slices, signs the embedded Sparkle components and app with the hardened runtime, and notarizes and staples the app and DMG. It packages the stapled app in the update ZIP, then signs the ZIP and appcast with the Sparkle key. The release artifacts are in `macos/dist/release-v1.2.3-123/` for the example above. Keep build output, certificates, profiles, signing keys, and notary credentials out of git. [Sparkle publishing guide](https://sparkle-project.org/documentation/publishing/)

### Publish the shared release

Build the Windows installer using the [Windows release instructions](../DEVELOPMENT.md#releasing-an-update). Upload all five assets to the same draft GitHub release.

| Asset | Purpose |
| --- | --- |
| `DeathlyLauncher-Setup.exe` | Windows installer and updater asset |
| `DeathlyLauncher-macOS.dmg` | Mac installation from Finder |
| `DeathlyLauncher-macOS.zip` | Sparkle update archive |
| `DeathlyLauncher-macOS.zip.sig` | Detached Base64 EdDSA signature for the exact ZIP bytes |
| `DeathlyLauncher-macOS.xml` | Signed Sparkle appcast bound to the Mac bundle identifier |

The appcast references the tag-specific ZIP and is served through GitHub's latest-download URL. Leave the signed feed and archive byte-for-byte intact. Before marking the release latest, verify the asset names, both platform versions, Apple notarization and Sparkle signatures. Ensure the uploaded ZIP has GitHub's `sha256:` asset digest. Test a clean Mac installation and a user-initiated upgrade from the previous signed build in a user-writable Applications directory. Verify saved account passwords remain available after the upgrade, and run on both Intel and Apple silicon. Keep Mac-only test releases marked prerelease so Windows clients continue to see the shared stable release.

The launcher checks GitHub for a newer Mac release at most daily. Download and installation require user action. The launcher requires GitHub's ZIP size and SHA-256, a valid detached EdDSA signature, and a signed Sparkle feed before installation. The initial download is discarded. Sparkle downloads the ZIP again over HTTPS with the same verified Ed25519 signature required in its signed feed. This uses twice the archive bandwidth. Sparkle verifies the update before extraction and validates the appcast's bundle identifier. If verification fails, use the release page to get a signed and notarized manual installer.
