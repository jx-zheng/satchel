<p align="center"><img src="docs/icon.png" alt="Satchel icon" width="128"></p>

# Satchel

Satchel is a macOS app with 102 tools in one window.

Files stay on the Mac. There is no account. The app does not upload them.

<p align="center">
  <img alt="The Satchel home screen. The heading reads 102 tools on this Mac, with recent and favorite tools above a list of suggestions." src="docs/screenshots/home-dark.png" width="880">
</p>

## Screenshots

The sidebar lists eight categories. Typing in the search box narrows the list as you type, and `pdf` leaves 21 tools.

<p align="center">
  <img alt="Satchel search results for pdf, a list of 21 tools with a one line description each." src="docs/screenshots/search-dark.png" width="880">
</p>

Two tools with input loaded. In QR Code, the link in the field becomes a code that decodes back to the same text. Copy puts the image on the clipboard, and Save PNG writes it to Downloads/Satchel. Batch Rename lists every file name before and after the change, and nothing on disk moves until you press Rename.

<table>
  <tr>
    <td width="50%">
      <img alt="The QR Code tool showing a code for the Satchel repository link." src="docs/screenshots/qr-code-dark.png">
    </td>
    <td width="50%">
      <img alt="The Batch Rename tool replacing IMG_ with Lisbon- in four file names, with the old and new names listed." src="docs/screenshots/batch-rename-dark.png">
    </td>
  </tr>
</table>

The tool shots use sample file names and a public link as the sample text. Every screenshot is rendered offscreen at 2x.

The Dock icon is a teal kit bag. It shows an open bag with a wrench and a pencil.

## Layout

`SatchelCore/` is a Swift package with the tool catalog, search, and the logic behind rename, duplicates, text, and the developer tools. It builds on Linux.

`Satchel/` is the SwiftUI app. It requires macOS 15 or later.

`project.yml` is the XcodeGen spec. The generated Xcode project is not committed.

`scripts/install.sh` builds a Release app, re-signs it, and replaces `~/Applications/Satchel.app`. `scripts/make_app_icon.py` draws the icon.

## Core tests

```bash
cd SatchelCore
swift test
```

## App

```bash
brew install xcodegen
./scripts/install.sh
```

`DERIVED_DATA` overrides the build directory. The default is `/tmp/satchel-build`. Signing uses the first Apple Development identity from `security find-identity`. With none present, the script signs ad hoc.

```bash
Satchel.app/Contents/MacOS/Satchel --snapshot /tmp/satchel-snap
```

The command writes the home screen and every category, in light and dark, at 1440 by 900. The render is offscreen.
