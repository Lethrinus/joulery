# How Joulery works

Joulery has three sources. It asks each of them on this Mac, and nothing goes over the internet.

| Devices | Source | Asked |
| --- | --- | --- |
| This Mac | IOKit's power sources | every minute |
| AirPods and other Bluetooth devices | `system_profiler SPBluetoothDataType`, and the accessories among IOKit's power sources | about every two minutes |
| iPhone and iPad | `usbmuxd` and the phone's `lockdownd` | every minute, and when a cable goes in or out |

Opening the window asks all three at once. The Bluetooth list comes from System Information, so
Joulery needs no Bluetooth permission.

## Reading AirPods

System Information gives the level of each AirPod and of the case, but not what is charging. The
power sources do: `pmset -g accps` prints the same list. Joulery reads it with
`IOPSCopyPowerSourcesByType`, which macOS exports but does not document; without it, the levels
still show.

That list holds only the parts that are awake. An AirPod in a closed case is not, and soon macOS
forgets the case too. Joulery then shows their last value, dimmed. The large number is the lowest
AirPod in an ear, so one that is charging in the case does not raise a warning.

## Reading an iPhone

Finder shows an iPhone's battery in its sidebar. Joulery takes the same road, in
[`Phone.swift`](../Sources/Joulery/Phone.swift):

1. **Find the phone.** `usbmuxd` is a service of macOS that carries connections to iPhones. Its
   socket, `/var/run/usbmuxd`, lists every phone on the cable and every paired phone on Wi-Fi.
   A phone that is on both counts once, as on the cable.
2. **Get the pairing record.** When you tap Trust, the Mac and the phone exchange certificates.
   `usbmuxd` hands that record to programs on this Mac.
3. **Open a session.** Joulery connects to `lockdownd`, on port 62078 of the phone, and names the
   pairing. Both sides then switch to TLS. Joulery shows the Mac's certificate and accepts only the
   phone's certificate from the record, so another device cannot pose as yours.
4. **Ask.** `GetValue` on `com.apple.mobile.battery` returns the percentage and whether it is
   charging. The phone's name and kind come from two more questions.

### The pairing key

Step 3 needs the Mac's private key from the pairing record. Joulery holds it in memory for that one
reading. The public ways to join a key and a certificate for TLS put the key into a keychain first.
To avoid that, Joulery calls `SecIdentityCreate`, which macOS exports but does not document.

### The Wi-Fi switch

**Show over Wi-Fi** sets `EnableWifiConnections` in `com.apple.mobile.wireless_lockdown`, the setting
behind Finder's *Show this iPhone when on Wi-Fi*. Joulery changes it only when you press the button,
then reads it back to see that the phone kept it. To undo it, untick the box in Finder.

## What it keeps

In its own preferences: your choices, the window's place, and the last reading of each phone and
charging case, for a day. Low-battery alerts are off until you turn them on.

## Limits

- A phone that has restarted answers only after it has been unlocked once.
- A phone asleep on Wi-Fi may be out of reach for a while. Its last value stays, dimmed.
- An Apple Watch does not show yet.
