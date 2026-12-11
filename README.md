# Satchel

Satchel is a macOS app with 102 tools in one window.

Files stay on the Mac. There is no account. The app does not upload them.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/home-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/home-light.png">
    <img alt="The Satchel home screen. The heading reads 102 tools on this Mac, with recent and favorite tools above a list of suggestions." src="docs/screenshots/home-light.png" width="880">
  </picture>
</p>

## Screenshots

The sidebar lists eight categories. Typing in the search box narrows the list as you type, and `pdf` leaves 21 tools.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/search-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/search-light.png">
    <img alt="Satchel search results for pdf, a list of 21 tools with a one line description each." src="docs/screenshots/search-light.png" width="880">
  </picture>
</p>

Two tools with input loaded. In QR Code, the link in the field becomes a code that decodes back to the same text. Copy puts the image on the clipboard, and Save PNG writes it to Downloads/Satchel. Batch Rename lists every file name before and after the change, and nothing on disk moves until you press Rename.

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/qr-code-dark.png">
        <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/qr-code.png">
        <img alt="The QR Code tool showing a code for the Satchel repository link." src="docs/screenshots/qr-code.png">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/batch-rename-dark.png">
        <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/batch-rename.png">
        <img alt="The Batch Rename tool replacing IMG_ with Lisbon- in four file names, with the old and new names listed." src="docs/screenshots/batch-rename.png">
      </picture>
    </td>
  </tr>
</table>

The tool shots use sample file names and a public link as the sample text. Every screenshot is rendered offscreen at 2x.

The Dock icon is a teal kit bag. It shows an open bag with a wrench and a pencil. `scripts/make_app_icon.py` draws that icon (concept B). Pillow and numpy have to be installed before a redraw:

```bash
python3 scripts/make_app_icon.py --concept B --iconset Satchel/Assets.xcassets/AppIcon.appiconset
```

The 16 and 32 point slots are drawn on a pixel grid. Larger slots come from a supersampled master.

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
