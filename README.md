# Broomwise

A small, open-source cleaner for macOS 14+, written in SwiftUI. No background processes, no network code,
no accounts, no API keys.

> [!WARNING]
> **Use at your own risk.** Broomwise deletes files, some of them permanently. It is free, open-source software
> provided "as is", without warranty of any kind. **We take no responsibility for any data loss or damage.**
> See the [MIT License](LICENSE).

## Screenshots

**Overview**

![Broomwise Overview screen](docs/screenshots/overview.png)

**Cleanup**

![Broomwise Cleanup screen](docs/screenshots/cleanup.png)

**Large Files**

![Broomwise Large Files screen](docs/screenshots/large-files.png)

## Features

- **Cleanup:** caches, logs, Xcode and developer caches, Trash, old installers, iOS backups
- **Uninstaller:** removes an app and the files it left behind
- **Startup Items, Memory, Space Lens, Large Files**

## Install

Needs macOS 14 or later (Apple silicon or Intel).

1. Download `Broomwise.zip` from the [latest release](https://github.com/pratibimb/broomwise/releases/latest) and unzip it.
2. Drag `Broomwise.app` into your Applications folder and open it.

Releases from v1.0.1 are signed by HumanAI Technologies PTE. LTD. and notarized by Apple.

### Build from source

Needs the full Xcode app (the Command Line Tools alone are not enough).

```sh
git clone https://github.com/pratibimb/broomwise.git
cd broomwise
./build.sh
```

This installs to `~/Applications`. No certificate is needed. To sign with your own:
`SIGN_IDENTITY="Apple Development: …" ./build.sh`.

### Full Disk Access

For full results, add the app under System Settings → Privacy & Security → Full Disk Access.
If you build it yourself with ad-hoc signing, you must re-add it after each rebuild.

## Safety

- You review everything before it is removed.
- Caches, logs, developer caches and Trash contents are **deleted permanently**.
  Installers, backups, uninstalls and large files go to the Trash.
- Protected locations (iCloud, cloud storage, Keychains, SSH and GPG keys, top-level folders) are blocked in code.
- Every deletion is logged to `~/Library/Application Support/Broomwise/deletions.log`.
- Listing macOS background items asks for an administrator password, and only when you press the button.
- The app never runs `sudo`. For root-owned items it gives you a command to read and run yourself.

## Development

`swift test` runs the safety tests. Report security issues as described in [SECURITY.md](SECURITY.md).
