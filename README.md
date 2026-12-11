# App Sweeper

Remove a Mac app together with everything it left behind: settings, caches, support files,
saved state, logs, containers and launch agents.

Drop an app on the window (or on the Dock icon), check the list, click **Move to Trash**.
Nothing is touched before that click, and everything goes to the Trash, so you can put it back
until you empty it.

![App Sweeper listing the leftovers of an app](docs/screenshot.png)

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask pfeeerdi/tap/app-sweeper
```

Or download the [latest release](https://github.com/pfeeerdi/app-sweeper/releases/latest), unzip it
and move **App Sweeper** to your Applications folder.

Needs macOS 13 or later, runs on Apple silicon and Intel. The app is signed with a Developer ID
and notarized by Apple. It is free and open source (MIT).

## What it finds

App Sweeper looks one level deep in these folders of `~/Library` and `/Library`:

| Where | Examples |
|-------|----------|
| `~/Library` | Application Support, Application Scripts, Caches, Containers, Group Containers, Preferences (and ByHost), Saved Application State, Logs, HTTPStorages, WebKit, Cookies, LaunchAgents, … |
| `/Library` | Application Support, Caches, Preferences, LaunchAgents, LaunchDaemons, PrivilegedHelperTools, Logs |

An item belongs to the app when

- it is named after the app's **bundle identifier** (`com.example.app`, `com.example.app.plist`,
  `com.example.app.savedState`, `TEAMID.com.example.app`, …), or
- it is named exactly like the **app** (`Granola`, `Granola.log`). These are marked
  *matched by name*, so you can check them before removing. Short names (under 4 letters)
  and shared vendor folders like `Google` or `Microsoft` are never matched by name.

Apps that ship with macOS (`com.apple.*`, `/System`) are refused.

Items outside your home folder need an administrator password; macOS asks for it.
To clean `~/Library/Containers` of sandboxed apps, give App Sweeper **Full Disk Access** in
System Settings → Privacy & Security.

## Develop

```bash
swift test                     # the scanner, runs on macOS and Linux
scripts/build-app.sh 1.0.0     # build/App Sweeper.app, signed ad hoc
open "build/App Sweeper.app"
```

## Release

Push a tag, GitHub Actions does the rest:

```bash
git tag v1.0.0 && git push origin v1.0.0
```

The release workflow tests, builds a universal app, signs it with the Developer ID, notarizes
and staples it, publishes the GitHub release and updates `Casks/app-sweeper.rb` in
[pfeeerdi/homebrew-tap](https://github.com/pfeeerdi/homebrew-tap).

Repository secrets it needs:

| Secret | What |
|--------|------|
| `DEVELOPER_ID_P12` | Developer ID Application certificate with private key, exported as .p12, base64 |
| `DEVELOPER_ID_P12_PASSWORD` | Password of that .p12 |
| `APPLE_ID` | Apple ID of the developer account |
| `APPLE_APP_PASSWORD` | App-specific password for that Apple ID (appleid.apple.com) |
| `APPLE_TEAM_ID` | Team ID (developer.apple.com → Membership) |
| `TAP_TOKEN` | Fine-grained GitHub token with Contents: read and write on `pfeeerdi/homebrew-tap` |

## License

MIT
