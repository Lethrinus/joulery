# Contributing

Thank you for helping. For anything bigger than a fix, open an issue first, so we can agree on it
before you write it.

## Start

You need Xcode 16 or newer for the tests. The app itself also builds with only the Command Line
Tools (`xcode-select --install`).

```bash
swift test               # the tests; no phone needed
scripts/build-app.sh     # build/Joulery.app
open build/Joulery.app
```

`build/Joulery.app/Contents/MacOS/Joulery --list` prints the devices it can read, without opening a
window.

## Where things are

| File | Holds |
| --- | --- |
| `Sources/Joulery/Phone.swift` | Reading an iPhone or iPad: `usbmuxd`, `lockdownd`, TLS |
| `Sources/Joulery/Local.swift` | Reading this Mac and Bluetooth devices |
| `Sources/Joulery/Device.swift` | What a device is, and how numbers are written |
| `Sources/Joulery/Model.swift` | When to read, what to keep, when to alert |
| `Sources/Joulery/Figure.swift` | The drawing of each device and its charge |
| `Sources/Joulery/Shelf.swift` | The window |
| `Sources/Joulery/App.swift` | The menu bar item, the panel, the settings menu |
| `Tests/JouleryTests/fake-phone.py` | A pretend `usbmuxd` with one paired iPhone behind it |

## Add a language

1. Copy `Resources/tr.lproj` to your language's code, for example `Resources/de.lproj`.
2. Translate the right side of each line in `Localizable.strings`. The left side is the English text
   in the code; leave it, and keep `%@` and `%lld` in your sentence.
3. Add the code to `CFBundleLocalizations` in `scripts/build-app.sh`.

## Add a device

Give it a case in `Device.Kind`, choose that case in `Local.parse`, and draw it in `Figure`. The
drawing should be recognizable from its outline alone, stand on the same line as the others, and fill
from the bottom.

`scripts/screenshots.sh` redraws the README's pictures from `docs/sample-devices.json`.

## Before a pull request

- `swift test` passes.
- A change to what people see comes with a picture, in light and dark.
- Never put a pairing record, a serial number or a phone's name into an issue, a test or a commit.
