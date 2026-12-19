**Mac preview for US standalone Wizard101 and Pirate101.** Requires macOS 13 or later on Intel or Apple silicon. Install and set up the official games first. The tested game runtimes require Rosetta on Apple silicon. EU and Steam are unsupported.

### Install or update manually

1. Download **DeathlyLauncher-macOS.dmg** and **SHA256SUMS.txt** from the same GitHub release. In their download folder, run `shasum -a 256 -c SHA256SUMS.txt`. Stop if verification fails.
2. Quit DeathlyLauncher, open the DMG and drag the app to Applications. For an upgrade, replace the previous copy. Launch the app from Applications.
3. This preview is ad hoc signed, without an Apple Developer ID or notarization. macOS may block it. Only proceed if you trust the source. See [Apple’s guidance on opening Mac apps](https://support.apple.com/en-us/102445). Keep Gatekeeper enabled.

**Launcher updates are disabled.** To upgrade, download a newer Mac preview from [GitHub Releases](https://github.com/YurrAWizaard/DeathlyLauncher/releases). The official game apps still handle game patches. Windows users should use the [Windows installer](https://github.com/YurrAWizaard/DeathlyLauncher/releases/latest/download/DeathlyLauncher-Setup.exe).

### Before signing in

- **Launch & Sign In** attempts to submit saved credentials by default. Automatic login can flag or lock your game account. Real-account sign-in has not been verified in this preview. Choose **Settings → Open for manual sign-in** to play without saving or submitting credentials through DeathlyLauncher.
- Saved passwords require a Secure Enclave. An app replacement may prompt for Keychain access again. Check the app and its source before granting access.
- An uncertain or refused attempt pauses automatic sign-in for that account. Check Activity and verify the password before saving it again in Edit. Additional clients of the same game may require manual sign-in.

DeathlyLauncher is a fan project unaffiliated with KingsIsle Entertainment.
