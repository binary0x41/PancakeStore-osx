![Artboard](https://github.com/jailbreakdotparty/PancakeStore/blob/main/previewIcon.png)

# PancakeStore

A **jailed** app store app downgrader, based off of [MuffinStoreJailed](https://github.com/mineek/MuffinStoreJailed-Public). Supports iOS 16.4+ and macOS 14.0+. Does not use any exploits.

[Latest Release](https://github.com/jailbreakdotparty/PancakeStore/releases/latest) • [Support Server](https://jailbreak.party/discord) • [Website](https://jailbreak.party) • [Original Project (by mineek)](https://github.com/mineek/MuffinStoreJailed-Public)

> [!WARNING]
> Use this tool at your own risk! You may lose app data, and other damage could occur.

## Prerequisites

### iOS
- An iPhone or iPad running iOS 16.4 or later.
- An Apple ID that has 2FA **enabled.**
- Some method of sideloading.

### macOS
- A Mac running macOS 14.0 (Sonoma) or later.
- An Apple ID that has 2FA **enabled.**
- Xcode 16+ (for building from source).

## Building from Source

### macOS App (.app)

```bash
make mac
```

The compiled app will be at `build/Build/Products/Release/PancakeStore.app`.

### macOS DMG Installer

```bash
make dmg
```

Generates `PancakeStore.dmg` in the project root with a drag-to-Applications layout.

### CLI / Terminal Version

```bash
make cli
```

Updates the binary at `./terminal/pancakestore`.

### iOS IPA

```bash
make ipa
```

Generates `PancakeStore.ipa` in the project root.

### Clean Build

```bash
make clean
```

## How to Use (macOS App)

1. Open PancakeStore.
2. Log in with your Apple ID, and click **"Send 2FA Code."**
3. You will receive a 2FA popup on your devices. Click "Allow" and enter the code. If you don't get the popup, type six random numbers instead. Click **"Log In."**
4. Paste the App Store link of the app you want to downgrade.
5. Select the desired version from the dropdown and click **"Downgrade App."**
6. The IPA will be downloaded to your `~/Downloads` folder, named with the app name and version (e.g., `NAS Pro_9.0.1.ipa`).
7. To download another app, click **"Search New App"** to reset and search again.

## How to Use (iOS)

1. Make sure that you have uninstalled the app you want to downgrade beforehand. To keep your app data, offload the app instead of uninstalling it.
2. Install PancakeStore using your preferred sideloading method.
3. Log in your Apple ID, and click "Send 2FA Code."
4. You will likely receive a 2FA popup. Click "Allow" and write down the code somewhere. Then, type the code into the text field. If you do not get this pop up, just type six random numbers instead. Finally, click "Log In."
5. Get the app store link of the application you want to downgrade.
6. Type or paste the link to the app into the field.
7. Click "Downgrade App," select the version you'd like to downgrade to, and wait patiently!

## Terminal / CLI Usage

You can also use the terminal version located in the `terminal` folder.

```bash
./terminal/pancakestore <command> [options]
```

### Commands

| Command | Description |
|---------|-------------|
| `login` | Authenticate with your Apple ID (supports 2FA) |
| `downgrade <link or id>` | Download a specific version of an app |
| `--help` | Show help |

### Example

```bash
# Login first
./terminal/pancakestore login

# Downgrade an app using its App Store link
./terminal/pancakestore downgrade https://apps.apple.com/app/example/id123456789
```

The CLI will display a list of available versions with their version numbers (e.g., `9.0.1`) fetched from the version history server. Select the version you want and it will download the IPA to `~/Downloads`.

## Troubleshooting

- **App crashes when trying to log in:** You likely input the wrong 2FA code. Kill the app and try again.
- **App doesn't progress when clicking "log in":** You likely input the wrong Apple ID and/or Password. Kill the app and try again.
- **I don't receive a 2FA code when clicking "Authenticate":** Type six random numbers into the field and log in. This likely works because you had logged into PancakeStore in the past.
- **The app crashes when I try to downgrade:** You likely did not purchase (download) the app in the past. Download the app beforehand and remove it, or purchase it from another device.
- **"Safari can't open the page" error (iOS):** Go to Settings > Apps > Safari, and under "Privacy & Security," disable "Not Secure Connection Warning." Also ensure that you don't have any VPN or DNS settings that might be affecting this.
- **Search field locked after download (macOS):** Click the "Search New App" button to reset and search for another app.

## Credits

- [jailbreakdotparty](https://github.com/jailbreakdotparty)
- Original Project by [mineek](https://github.com/mineek/MuffinStoreJailed-Public)
- Ported to macOS & CLI 
