# DeathlyLauncher

A fast launcher for **Wizard101** and **Pirate101**, made by the Deathly Wizards guild. It skips the official launcher's file scan, signs your accounts in for you, and opens several game windows at once, each where you want it.

**[Download DeathlyLauncher](https://github.com/YurrAWizaard/DeathlyLauncher/releases/latest/download/DeathlyLauncher-Setup.exe)** · [All versions](https://github.com/YurrAWizaard/DeathlyLauncher/releases) · [Join our Discord](https://discord.gg/deathlywizards)

**[Mac preview downloads](https://github.com/YurrAWizaard/DeathlyLauncher/releases)** · [Mac installation and manual updates](macos/PREVIEW.md). The Mac preview is ad hoc signed and has no launcher auto-updates.

The instructions below cover Windows 10 or 11. No administrator rights needed.

## Install

1. Download **DeathlyLauncher-Setup.exe** with the link above.
2. Open it. Windows may say it protected your PC, because the file is not signed by a publisher: click **More info**, then **Run anyway**.
3. Click **Install**, then **Start**.

DeathlyLauncher is added to your Desktop and Start menu. The first time it opens, it finds your game installs; then you add your accounts.

Already have it? Just wait for the **Update** button (see [Updates](#updates)), or run the new setup file over the old one. Your accounts and settings are kept either way.

## What it does

- **Quick start.** Games open straight to their login screen, without the official launcher checking files first.
- **Signs you in.** Save an account once; after that, tick it and click **Launch**.
- **Several accounts at once.** Tick as many as you like. They start in the order you ticked them, and Wizard101 US, Wizard101 EU and Pirate101 can be mixed in one launch.
- **Regular or Steam.** Wizard101 US accounts can use either the KingsIsle client or the Steam one.
- **Window layouts.** Give each Wizard101 account its own size and place on screen, with or without a title bar, or tile them all side by side with one click.
- **Game updates handled.** When the game has been patched, the launcher notices, runs the official updater for you, and carries on.
- **Guild events.** This week's and next week's raids and gold keys, in your own time zone, one click from the sign-up post.
- **Close games.** One button closes every game window, or close a single account from its menu.

## Your passwords

- Passwords are encrypted with Windows' own protection (DPAPI) and are never written to disk in plain text.
- The encryption is tied to your Windows account on your PC. A copy of the file is useless to anyone else, and on any other computer.
- Passwords go to one place only: the login screen of the game, or of the game's official launcher when it has to patch first. They are never uploaded anywhere else.
- Log files never contain usernames or passwords.

## Updates

DeathlyLauncher checks this page once a day. When there is a newer version, an **Update** button appears at the top of the window. One click downloads it, installs it and reopens the launcher a few seconds later, with your accounts and settings as they were. Games that are already running are not touched.

Before a downloaded update is run, the launcher confirms it came from this page and matches the file published here.

## Deathly Gold

Deathly Gold lets you make the launcher your own: an accent colour, a background picture and your own logo. It is free for members of the [Deathly Wizards Discord](https://discord.gg/deathlywizards).

To unlock it, open **Settings**, click **Unlock Deathly Gold** and sign in with Discord. Already in the server? Just sign in. The launcher is told one thing by Discord: whether you are in Deathly Wizards. It never sees your Discord password or your messages.

## What it connects to

| Where | Why | What is sent |
| --- | --- | --- |
| The game's login servers | Starting and signing in to the game | What the game itself sends |
| The Deathly Wizards events server | The raid and gold key schedule, once a day | Nothing about you |
| GitHub | Checking for a new version, once a day | Nothing about you |
| Discord | Deathly Gold sign-in, only if you choose to unlock it | Your approval, given in your own browser |

There is no tracking and no account with us.

## Good to know

- **This is a fan-made tool.** It is not made, endorsed or supported by KingsIsle Entertainment. Wizard101 and Pirate101 are trademarks of KingsIsle Entertainment. Use it at your own risk.
- **Signing in for you means typing for you.** The launcher fills the game's login screen the way a keyboard would. If an account ever gets a login warning, stop using auto sign-in for it: use **Reveal password** from the account's menu and type it yourself.
- **Steam accounts** need Steam open and signed in, and one Steam account can run at a time.
- **Window layouts are for Wizard101.** A new size takes effect the next time that account is launched.

## Help

Ask in the [Deathly Wizards Discord](https://discord.gg/deathlywizards). It helps to include:

- the version, shown in the bottom-left corner of **Settings**;
- today's log file. Click **Logs** at the bottom of the launcher to open the folder. Logs contain no usernames or passwords.

## Uninstall

Delete the folder `%LOCALAPPDATA%\Programs\DeathlyLauncher` and the Desktop and Start menu shortcuts. To remove your saved accounts and logs as well, delete `%APPDATA%\DeathlyLauncher` and `%LOCALAPPDATA%\DeathlyLauncher`.

## Making changes

The source is here. See [DEVELOPMENT.md](DEVELOPMENT.md) for how it works, how to build it and how to release a new version.
