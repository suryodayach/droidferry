# Droidferry

Android file transfer for Mac.

![A phone folder shown as a grid of photo thumbnails, grouped by date](docs/grid.png)

- Drop files on the menu bar icon to send them to the phone's Downloads folder
- Drag recent screenshots, recordings and downloads out to your Mac
- Browse the phone's storage and SD cards, with drag and drop both ways
- See photos and videos as a grid of thumbnails, or everything as a list
- Sort by name, date, size or kind, and group by kind, date or size
- Press Space to preview a file without saving it
- Drop an APK on the menu bar icon to install it

Files are copied under a temporary name and renamed once complete, so a cancelled
transfer does not leave a broken file behind.

## Install

Download the zip from Releases, open it and move Droidferry to Applications.

Droidferry is not checked by Apple, which needs a paid developer account, so macOS
blocks it the first time:

1. Open Droidferry, then close the message that says it can't be verified.
2. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Confirm with your password or Touch ID.

You can also build it yourself, as shown below.

## Requirements

macOS 14 or later, and a phone with USB debugging on. The app walks you through it.
It uses the `adb` you already have, or downloads Google's official one after you
agree. `adb` is not included in this repository or the app.

A computer you approve for USB debugging can read files and install apps on the
phone. Only approve your own, and turn USB debugging off when you are finished.
Droidferry reminds you when you quit.

Closing the window asks whether to quit or keep Droidferry running. It stays in the Dock and the menu bar.

![The setup guide, showing that a phone is plugged in with USB debugging off](docs/setup.png)

## Build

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
