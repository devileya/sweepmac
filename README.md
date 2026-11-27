<p align="center">
  <img src="docs/demo/assets/icon.png" width="128" alt="SweepMac icon" />
</p>

<h1 align="center">SweepMac</h1>

<p align="center">
  A native cleaner and system monitor for macOS, with live CPU and memory readings beside the notch.
</p>

<p align="center">
  <a href="https://github.com/devileya/sweepmac/releases/latest"><img src="https://img.shields.io/github/v/release/devileya/sweepmac?label=download" alt="Latest release" /></a>
  <a href="https://github.com/devileya/sweepmac/actions/workflows/build.yml"><img src="https://github.com/devileya/sweepmac/actions/workflows/build.yml/badge.svg" alt="Build" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or later" />
  <img src="https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-black" alt="Universal app" />
</p>

<p align="center">
  <img src="docs/demo.gif" width="900" alt="SweepMac running a checkup, clearing junk, and showing CPU and memory beside the notch" />
</p>

SweepMac is written in Swift and SwiftUI. It has no dependencies and makes no network requests: every scan and every
change happens on your Mac.

## What it does

| Section | What you get |
|---|---|
| **Checkup** | One scan across junk, startup items, apps and large files, with a card for each area. |
| **Cleanup** | App caches and logs, Xcode build files, iOS device logs, Electron app caches, Gradle and Adobe caches, the Trash, and Mail downloads. |
| **Security** | Flags startup items that run from temporary, shared or hidden folders. Clears browser history, cookies, autofill data and caches for Safari, Chrome and Firefox. Links to each macOS privacy setting. |
| **Maintenance** | Release memory, flush the DNS cache, rebuild the Spotlight index, run the macOS maintenance scripts, thin Time Machine snapshots, and review login items and background services. |
| **Apps** | Uninstall apps along with their settings, caches and support files. Lists installed versions and finds files left behind by apps you already removed. |
| **Files** | Large files (50 MB and up) filtered by size and when you last opened them, your Downloads folder, and duplicate copies. |
| **Storage Map** | A map of your Home folder by size. Click a folder to look inside, tick what you don't need and delete it. |

### Live stats: menu bar or notch

Pick where SweepMac lives in **Settings → Live stats**:

- **Menu bar**: an item that shows free space, memory used, CPU load, or just an icon.
- **Notch**: CPU load to the left of the notch and memory in use to the right. On a display without a notch, the
  same readings sit in a small strip at the top centre of the screen.

Both open the same panel, with CPU, memory, storage, battery, network and Trash at a glance.

<p align="center">
  <img src="docs/demo/assets/panel.png" width="380" alt="SweepMac summary panel" />
</p>

## Install

1. Download **SweepMac-x.y.z.dmg** from the [latest release](https://github.com/devileya/sweepmac/releases/latest) and open it.
2. Drag **SweepMac** onto the **Applications** shortcut in the window that opens. (A zip of the same app is there too.)
3. SweepMac isn't notarized by Apple, so macOS blocks it the first time. Open **System Settings → Privacy & Security**,
   scroll down and click **Open Anyway** next to SweepMac.

Requires macOS 14 Sonoma or later.

## Before you delete anything

- **Apps, Files and Storage Map delete permanently.** Nothing goes to the Trash. SweepMac lists what you ticked
  and asks before it deletes; pressing Return cancels.
- **Cleanup and Checkup** delete caches and logs for good. Apps make them again when needed.
- **Removing a startup item** stops it and moves its file to the Trash.
- Apps installed from the App Store, and most maintenance tasks, ask for your administrator password.
- To include the Trash and other protected folders in a scan, give SweepMac **Full Disk Access** in
  System Settings → Privacy & Security.

## Build from source

You need Xcode 16 or later (or the matching Swift toolchain).

```sh
git clone https://github.com/devileya/sweepmac.git
cd sweepmac
make                      # builds a universal SweepMac.app in this folder
open SweepMac.app
```

`make release VERSION=1.2.0` also writes `dist/SweepMac-1.2.0.dmg` and `dist/SweepMac-1.2.0.zip`.

### Project layout

| Path | What's there |
|---|---|
| `Sources/SweepMac/Scanner.swift` | Everything that reads and deletes files. No UI code. |
| `Sources/SweepMac/Model.swift` | Sections, scan and clean flow, delete warnings. |
| `Sources/SweepMac/Views.swift` | The main window. |
| `Sources/SweepMac/MenuBar.swift` | Menu bar item and the summary panel. |
| `Sources/SweepMac/Notch.swift` | The strip beside the notch and the panel it drops. |
| `Sources/SweepMac/SystemMonitor.swift` | CPU, memory, battery, network and uptime readings. |
| `docs/demo/` | The [HyperFrames](https://hyperframes.heygen.com) composition behind `docs/demo.gif`. |

## Releases

Releases are built by GitHub Actions. Push a version tag and the
[Release workflow](.github/workflows/release.yml) builds the universal app on a macOS runner, packs it as a disk image and a zip, and publishes both:

```sh
git tag v1.0.1
git push origin v1.0.1
```

Every push to `main` also runs the [Build workflow](.github/workflows/build.yml) and keeps the app as a downloadable
artifact for 7 days.

## Updating the demo GIF

Screenshots come from the app itself; `--anonymous` leaves out the computer's name and file paths.

```sh
.build/release/SweepMac --anonymous --screenshot /tmp/checkup.png --scan
cd docs/demo
npx hyperframes render -o /tmp/demo.mp4
ffmpeg -i /tmp/demo.mp4 -vf "fps=12,scale=900:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse" -loop 0 ../demo.gif
```
