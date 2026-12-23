<div align="center">

<img src="docs/icon.png" width="112" alt="">

# Joulery

**Your iPhone's battery, in your Mac's menu bar.**

AirPods, iPad, Magic accessories and the Mac itself stand beside it,<br>
each drawn as itself and filled as far as it is charged.

[Download](https://github.com/Lethrinus/joulery/releases/latest) ·
[How it works](docs/how-it-works.md) ·
[Contribute](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/joulery-dark.png">
  <img src="docs/joulery-light.png" width="480" alt="Joulery's window: an iPhone at 64% and charging, an iPad at 91%, a MacBook Pro at 78%, and AirPods Pro with the left one charging at 58%, the right one low at 16% and the case at 71%">
</picture>

</div>

## What it does

- Shows any device you pick in the menu bar, with its percentage.
- Reads your iPhone and iPad over the cable, and over Wi-Fi once you allow it.
- Shows the left AirPod, the right one and their case, each with its own charge.
- Tells you at 20% and at 10% that a device needs a charge, if you want it to.
- Keeps its window on top of everything when you pin it.
- Collects nothing: no account, no server, no analytics.

Joulery is free, open source, and small: Swift, with no dependencies.

## Install

You need macOS 14 or newer, on Apple silicon or Intel.

### With Homebrew

```bash
brew tap lethrinus/joulery https://github.com/Lethrinus/joulery && brew install lethrinus/joulery/joulery
```

Homebrew builds Joulery on your Mac, which takes about a minute, so macOS opens it without a warning.
Then `joulery` opens it, and `brew services start joulery` also opens it at every login.

### By hand

1. Download `Joulery.zip` from the [latest release](https://github.com/Lethrinus/joulery/releases/latest) and unzip it.
2. Move **Joulery** to your Applications folder and open it.
3. macOS stops it the first time, because the app is not notarized by Apple yet. Open
   **System Settings → Privacy & Security**, scroll to **Security**, and press **Open Anyway**.
   Apple describes this step [here](https://support.apple.com/en-us/102445).

If you would rather not do that, use Homebrew or [build it yourself](#build-it-yourself).

## Add your iPhone

1. Connect the iPhone to the Mac with its cable. If the phone asks, tap **Trust**.
2. In Joulery, press **Show over Wi-Fi**.
3. Unplug it. The phone keeps showing while it and the Mac are on the same network.

Click a device to put it in the menu bar. The gear holds the rest, such as alerts.

## Questions

**My phone does not show without the cable.**
Check that both are on the same network, then wake the phone. If **Show over Wi-Fi** reports a
problem, connect the cable, select the phone in Finder and tick *Show this iPhone when on Wi-Fi*.

**Why is my phone dimmed?**
It has been out of reach for more than 15 minutes. Joulery shows its last value, with its age, for
a day.

**Can it show my Apple Watch?**
Not yet. [AirBattery](https://github.com/lihaoyun6/AirBattery) is open source too, and can.

**Why is it not in the App Store?**
Apps there run in a sandbox, away from the macOS service that knows the phone's battery.

**Is it safe?**
Joulery reads the key that your Mac made when you tapped Trust, because the phone answers nobody
else. The key stays in memory for one reading and never leaves the Mac. The code that does this is
[one file](Sources/Joulery/Phone.swift), and [How it works](docs/how-it-works.md) explains it.

## Build it yourself

With Xcode or its Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/Lethrinus/joulery.git
cd joulery
scripts/build-app.sh
```

The app is then at `build/Joulery.app`. `swift test` runs the tests; they bring their own pretend
iPhone.

## Contribute

Bug reports, languages and new devices are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE). Joulery is not affiliated with Apple. iPhone, iPad, AirPods and MacBook are
trademarks of Apple Inc.
