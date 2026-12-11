# Satchel

Satchel is a macOS app with 102 tools in one window.

Files stay on the Mac. There is no account. The app does not upload them.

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
