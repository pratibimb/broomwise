# Broomwise

A small, open-source cleaner for macOS 14+, written in SwiftUI. No background processes, no network code,
no accounts, no API keys.

## Features

- **Cleanup:** caches, logs, Xcode and developer caches, Trash, old installers, iOS backups
- **Uninstaller:** removes an app and the files it left behind
- **Startup Items, Memory, Space Lens, Large Files**

## Install

Needs macOS 14 or later (Apple silicon or Intel).

1. Download `Broomwise.zip` from the [latest release](https://github.com/pratibimb/broomwise/releases/latest) and unzip it.
2. Drag `Broomwise.app` into your Applications folder and open it. macOS will refuse the first time.
3. Open System Settings → Privacy & Security, scroll to Security and click **Open Anyway**.

**Why the warning?** Releases are not notarized by Apple, so Apple has not checked them. They are built by
[GitHub Actions](.github/workflows/release.yml) from this source. To verify a download came from that workflow:

```sh
gh attestation verify Broomwise.zip --repo pratibimb/broomwise
```

If you would rather not run an unnotarized app, build it yourself.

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
With ad-hoc signing you must re-add it after each update.

## Safety

- You review everything before it is removed.
- Caches, logs, developer caches and Trash contents are **deleted permanently**.
  Installers, backups, uninstalls and large files go to the Trash.
- Protected locations (iCloud, cloud storage, Keychains, SSH and GPG keys, top-level folders) are blocked in code.
- Every deletion is logged to `~/Library/Application Support/Broomwise/deletions.log`.
- Listing macOS background items asks for an administrator password, and only when you press the button.
- The app never runs `sudo`. For root-owned items it gives you a command to read and run yourself.

Provided as is, without warranty. Keep a backup.

## Development

`swift test` runs the safety tests. Report security issues as described in [SECURITY.md](SECURITY.md).
