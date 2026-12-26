# Droidferry

Android file transfer for Mac.

![Droidferry's first run, then a phone folder as a list and as a grid of photo thumbnails](docs/demo.gif)

- Drop files on the Dock icon to send them to the phone's Downloads folder
- Drag recent screenshots, recordings and downloads out to your Mac
- Browse the phone's storage and SD cards, with drag and drop both ways
- See photos and videos as a grid of thumbnails, or everything as a list
- Sort by name, date, size or kind, and group by kind, date or size
- Press Space to preview a file without saving it
- Drop an APK on the Dock icon to install it

Files are copied under a temporary name and renamed once complete, so a cancelled
transfer does not leave a broken file behind.

![A phone folder shown as a grid of photo thumbnails, grouped by date](docs/grid.png)

## Install

Paste this in Terminal. It downloads the newest version, puts it in Applications and opens it:

    curl -fsSL https://raw.githubusercontent.com/suryodayach/droidferry/main/install.sh | bash

Or install it by hand:

1. [Download Droidferry.zip](https://github.com/suryodayach/droidferry/releases/latest/download/Droidferry.zip).
   This link always gives the newest version, for Apple Silicon and Intel Macs.
2. Open the zip and move Droidferry to Applications.
3. Open Droidferry.

Installed by hand, macOS blocks Droidferry the first time. Apple has not checked the
app, because that needs a paid developer account.

<img src="docs/not-opened.png" width="254" alt="The macOS message that says Droidferry was not opened, with the buttons Move to Trash and Done">

1. Click **Done**, not Move to Trash.
2. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Confirm with your password or Touch ID.

The Terminal command does not get this message, because macOS only checks apps that a
browser downloaded. Either way Apple has not checked the app, so the source is here to
read, and you can build it yourself as shown below.

## Requirements

macOS 14 or later, and a phone with USB debugging on. The app walks you through it.
It uses the `adb` you already have, or downloads Google's official one after you
agree. `adb` is not included in this repository or the app.

A computer you approve for USB debugging can read files and install apps on the
phone. Only approve your own, and turn USB debugging off when you are finished.
Droidferry reminds you when you quit.

Closing the window asks whether to quit or keep Droidferry running. It stays in the Dock and the menu bar.

![The setup guide, showing that a phone is plugged in with USB debugging off](docs/setup.png)

## Uninstall

Quit Droidferry, then drag it from Applications to the Trash. In Finder,
**Go → Applications** opens that folder.

To also remove its settings and the copy of adb it may have downloaded, paste this
in Terminal:

    rm -rf /Applications/Droidferry.app ~/Applications/Droidferry.app ~/Library/Application\ Support/Droidferry
    defaults delete org.droidferry.Droidferry

Nothing is installed on the phone. Turn USB debugging off there if you no longer need it.

## Build from source

You only need this to work on Droidferry or to build it yourself. To use the app,
follow Install above.

    scripts/build-app.sh                       # dist/Droidferry.app
    UNIVERSAL=1 ZIP=1 scripts/build-app.sh     # Apple Silicon and Intel, zipped to share

## Test

    scripts/test.sh                            # no phone needed
    scripts/test.sh emulator-5554              # also runs on a device

Device tests write only to new `droidferry-test-*` items and remove them. The
private storage test uses the cache folder of the first debuggable app it finds.

## Code layout

- `Sources/FerryCore`: talking to the phone through adb, plus sorting and grouping. No interface code.
- `Sources/Droidferry/Model`: devices, the open folder, the transfer queue, thumbnails and previews.
- `Sources/Droidferry/Views`: the window and menu bar panel. `Views/Files` has the list and grid.

## License

MIT
