# xpad-disable-big-motor

Patch for the Linux `xpad` driver that disables the **big (strong) rumble
motor** on X-input wired controllers (QIXIONG / ShanWan ZD-V+ family,
e.g. `2563:0575`), keeping only the small motor.

## Why

On these cheap controllers the two rumble motors share a fragile circuit.
If the big motor's wire gets damaged (ripped/shorting), running **both
motors at the same time** crashes the controller:

- the controller locks into continuous vibration and disconnects,
- it can escalate to killing the whole USB controller:

```
xhci_hcd 0000:04:00.4: xHCI host controller not responding, assume dead
xhci_hcd 0000:04:00.4: HC died; cleaning up
```

Each motor works fine on its own. The fix forces the strong (big) motor to
`0` in `xpad_play_effect()`, so games only ever drive the small motor.

## Requirements

- Fedora (script uses Koji SRPMs) with `dnf`, `curl`, `rpm2cpio`, `make`, `gcc`
- `kernel-devel` matching your running kernel:

```bash
sudo dnf install -y kernel-devel-$(uname -r)
```

## Usage

```bash
./build.sh
```

This downloads the kernel SRPM for your exact version, extracts `xpad.c`,
applies the patch, builds the module, and installs it (needs sudo). Then
unplug/replug the controller in **Xbox mode** — the big motor is now dead,
the small motor and all inputs still work.

If the patch context doesn't match your kernel version, `build.sh` falls
back to inserting `strong = 0;` directly after the weak-motor assignment in
`xpad_play_effect()` — so it works on any kernel where that function has
the same `strong`/`weak` variables (stable in the xpad driver for years).

## Revert

```bash
sudo mv /lib/modules/$(uname -r)/kernel/drivers/input/joystick/xpad.ko.gz.bak \
        /lib/modules/$(uname -r)/kernel/drivers/input/joystick/xpad.ko.gz
sudo depmod -a
sudo rmmod xpad && sudo modprobe xpad
```

## The patch

`drivers/input/joystick/xpad.c`, in `xpad_play_effect()`:

```c
strong = effect->u.rumble.strong_magnitude;
weak = effect->u.rumble.weak_magnitude;

/* Patch: big (strong) motor wire is damaged - force it off to
 * prevent the controller crashing when both motors run together. */
strong = 0;
```

## Verifying

```bash
# after replugging the controller (Xbox mode):
cat /sys/class/input/event*/device/capabilities/ff   # FF present
# both-motor rumble now only vibrates the small motor and never crashes
```

## Disclaimer

Hardware-level fix for a physical fault. If your controller is under
warranty, RMA it instead. Use at your own risk.