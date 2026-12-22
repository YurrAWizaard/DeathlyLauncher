# DeathlyLauncher

DeathlyLauncher is a fan-made launcher for **Wizard101** and **Pirate101** from the Deathly Wizards guild. Start games directly, sign in with saved accounts and launch several clients in the order you select them.

**[Download for Windows](https://github.com/YurrAWizaard/DeathlyLauncher/releases/latest/download/DeathlyLauncher-Setup.exe)** · **[Download for macOS](https://github.com/YurrAWizaard/DeathlyLauncher/releases/download/V1.0.2/DeathlyLauncher-macOS.dmg)** · [All releases](https://github.com/YurrAWizaard/DeathlyLauncher/releases) · [Join our Discord](https://discord.gg/deathlywizards)

| Feature | Windows | macOS |
| --- | --- | --- |
| Requirements | Windows 10 or 11 | macOS 13 or later on Intel or Apple silicon |
| Wizard101 | US standalone, US Steam and EU standalone | US standalone |
| Pirate101 | US standalone | US standalone |
| Automatic and manual sign-in | Yes | Yes |
| Custom Wizard101 window layouts | Yes | No |
| Launcher updates | In-app **Update** button | Manual download from GitHub |

## Install

Install the official game apps and complete their initial setup before using DeathlyLauncher.

### Windows

1. Download [DeathlyLauncher-Setup.exe](https://github.com/YurrAWizaard/DeathlyLauncher/releases/latest/download/DeathlyLauncher-Setup.exe) and open it. No administrator rights are needed.
2. Windows may warn that the installer has no verified publisher. If you trust the download, choose **More info** → **Run anyway**.
3. Click **Install**, then **Start**. The installer adds Desktop and Start menu shortcuts.
4. Check the detected game locations, add your accounts, select them in launch order and click **Launch**.

For Wizard101 US on Steam, open Steam and sign in first. You can run one Steam account at a time.

### macOS

1. Download [DeathlyLauncher-macOS.dmg](https://github.com/YurrAWizaard/DeathlyLauncher/releases/download/V1.0.2/DeathlyLauncher-macOS.dmg), open it and drag **DeathlyLauncher** to **Applications**. On Apple silicon, the games require Rosetta.
2. Open DeathlyLauncher from Applications. In **Settings**, confirm the locations of the official game apps and save.
3. Add your accounts, select them in launch order and click **Launch & Sign In**. Leave the login fields untouched while the launcher signs you in. For manual login without a saved account, choose **Settings → Open for manual sign-in**.

**If macOS blocks the app**, see [Apple’s guidance](https://support.apple.com/en-us/102445). The Mac app is ad hoc signed and has no Apple notarization. Only open a copy you trust.

Automatic and manual sign-in have been tested on both Mac games. If another client of the same game is open, you may need to sign in manually. Check **Activity** for details.

## What it does

- **Quick start.** Open the game client directly, skipping the official launcher's initial file scan.
- **Multiple accounts.** Mix supported Wizard101 and Pirate101 accounts in one launch.
- **Game updates.** DeathlyLauncher checks for version mismatches. On Mac, it opens the official updater when a mismatch is confirmed. Finish patching there, then launch again.
- **Window layouts on Windows.** Set each Wizard101 account's window size and position, hide title bars or tile windows with one click. Size changes take effect on the next launch.
- **Guild events.** See this week's and next week's raids and gold keys in your time zone, with links to sign up.
- **Close games.** Close one session from the account menu or use **Close games**. On Mac, this only controls verified sessions opened during the current launcher run.

## Your passwords

**Windows** encrypts saved passwords with DPAPI, tied to your Windows account on this PC.

**macOS** stores protected credentials in your login Keychain. Saving passwords requires a Secure Enclave. You can still use manual sign-in without one. Replacing the app may prompt you for Keychain access again.

When switching platforms, add your accounts and enter their passwords again. DeathlyLauncher fills the game's sign-in screen for you. It does not send your game passwords to the guild.

**Automatic sign-in can flag or lock an account.** If you get a login warning, stop automatic attempts and sign in manually. On Mac, a refused or unconfirmed attempt pauses automatic sign-in for that account. Verify the password before saving it again in **Edit account** to resume.

## Updates

**Windows** checks GitHub once a day. Click **Update** when a newer version is available. DeathlyLauncher verifies the download, installs it and reopens with your accounts and settings intact. Running games stay open. You can also run the new installer over the old version.

**Mac launcher updates are manual.** Download the latest Mac DMG from [GitHub Releases](https://github.com/YurrAWizaard/DeathlyLauncher/releases), quit DeathlyLauncher, then drag the new app to Applications and choose **Replace**. The [Mac guide](macos/README.md#install-and-update) explains how to check the download's SHA-256 checksum.

## Deathly Gold

Choose an accent colour, background picture and logo. Deathly Gold is free for members of the [Deathly Wizards Discord](https://discord.gg/deathlywizards).

Open **Settings**, click **Unlock Deathly Gold** and sign in with Discord in your browser. DeathlyLauncher checks your server membership without seeing your Discord password or messages.

## What it connects to

| Where | Why |
| --- | --- |
| Official game servers | Game login and patch checks through the game client |
| Deathly Wizards events server | Raid and gold key schedules |
| GitHub | Daily launcher update checks on Windows and manual downloads on either platform |
| Discord | Optional Deathly Gold membership verification |

There is no tracking and no account with us.

## Good to know

DeathlyLauncher is a fan project unaffiliated with KingsIsle Entertainment. Wizard101 and Pirate101 are trademarks of KingsIsle Entertainment. Use it at your own risk.

## Help

Ask in the [Deathly Wizards Discord](https://discord.gg/deathlywizards). Include your operating system, the launcher version shown in **Settings** and what happened. Click **Logs** to find today's launcher log. Review it before sharing and never post passwords.

## Uninstall

On **Windows**, delete `%LOCALAPPDATA%\Programs\DeathlyLauncher` and the Desktop and Start menu shortcuts. To remove your saved accounts and logs as well, delete `%APPDATA%\DeathlyLauncher` and `%LOCALAPPDATA%\DeathlyLauncher`.

On **macOS**, remove accounts in DeathlyLauncher first if you want to delete their saved passwords. Quit the app and move it from Applications to the Trash. To also remove local settings, account metadata and logs, delete `~/Library/Application Support/DeathlyLauncher/`.

## Making changes

See the [Windows development guide](DEVELOPMENT.md), [macOS build guide](macos/README.md) and [macOS design document](macos/DESIGN.md).
