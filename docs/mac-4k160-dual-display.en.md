# macOS display pipes: why a 4K high-refresh monitor can leave a second display blank

[简体中文](mac-4k160-dual-display.md) · English · [日本語](mac-4k160-dual-display.ja.md)

## Why the M4 Pro Mac mini drove both displays

On an M5 MacBook Pro, only one of two ASUS PG32UCDM monitors lit up at a time. The same user connected the pair over USB-C to an M4 Pro Mac mini running the same macOS build, and both worked. Apple lists up to three external displays for the 2024 M4 and M4 Pro Mac mini. Its two-display specifications for the M4 Pro make the difference particularly clear: one display can run at 4K 240 Hz while the other runs at 4K 144 Hz. That configuration leaves room for a second output while the first is running at high refresh. [Mac mini display support](https://support.apple.com/en-us/102194) · [M4 Pro dual-display specifications](https://support.apple.com/en-us/149071) · [User’s comparison](https://developer.apple.com/forums/thread/814201?page=2)

The case that started this investigation looked like this. Connect a KTC 4K 160 Hz gaming monitor to an M4 Pro MacBook Pro, then add a Xiaomi 4K 60 Hz monitor as a second display. The Mac reads the Xiaomi's name, but the Xiaomi shows "No Signal." In one comparison, reversing the connection order lit up both displays. The cables, monitors, and ports stayed the same.

## Discovery is not scanout

When a monitor is connected, the Mac first reads its EDID: the model name and the list of display modes the monitor supports. That alone is enough for System Information to list the monitor by name.

Lighting up the desktop takes more. The Mac has to send every frame to the monitor continuously and on time. The hardware path in the display engine that does this is called a display pipe. You can count a Mac's ports from the outside, but you cannot see how its pipes are allocated inside the chip.

This is why a monitor can be detected and still stay dark. Detection only requires the EDID. Showing a picture requires a free pipe.

## Paired pipes and sticky allocation

Some modes need two pipes working together on a single display. Kevin Elliott, a CoreOS hardware support engineer at Apple, checked one M5 MacBook Pro case with the engineering team. A 4K 240 Hz mode needed two pipes, and the system assigned both to the first display it discovered. When the second display was connected, no pipe was free, and the software at the time could not move an allocated pipe to the new display. After an EDID emulator restricted the first monitor's initial modes, that monitor needed only one pipe, and the second display could use the other. [Apple Developer Forums, engineer's reply citing the engineering team](https://developer.apple.com/forums/thread/814201)

This explains a pattern that otherwise seems odd. Lowering the refresh rate in Displays settings and changing the EDID before reconnecting can produce different results. The first option picks another mode from a list the Mac has already acted on. The second changes the list the Mac sees when it first allocates resources. In the same thread, a user reported that manually lowering the first display's refresh rate did not bring the second display up. The refresh rate a display is running at and whether the system has released a pipe are separate things, and need to be checked separately.

Pairing pipes is not unique to these notebooks. One user's report on an M4 Max with three high-refresh 5K displays also records pipes allocated in pairs. [BetterDisplay discussion](https://github.com/waydabber/BetterDisplay/discussions/5656)

## Why M4, M5, and M4 Pro notebooks

The maintainer's conclusion is that, for this specific issue on Mac notebooks with a 4K 160 Hz main display and a 4K 60 Hz secondary display, the issue is confined to notebooks with one of three chips: M4, M5, or M4 Pro.

On the corresponding MacBook models, Apple lists 4K external display support as up to 240 Hz on a single display and up to 144 Hz each on two displays. A 160 Hz monitor falls between those two figures. That makes "can the main display run at 160 Hz on its own" and "what happens when a 60 Hz display is added" two different questions. Apple's spec pages do not list the asymmetric 160 + 60 combination, and Apple does not publish a pipe allocation table for each mode. [M4 / M4 Pro MacBook Pro](https://support.apple.com/en-us/149474) · [M5 MacBook Pro](https://support.apple.com/en-us/149463) · [M4 / M5 MacBook Air](https://support.apple.com/en-us/122212) · [M4 Pro Mac mini specifications](https://support.apple.com/en-us/149071)

The evidence differs by machine. On the M5 MacBook Pro, Apple's engineering team confirmed the 240 Hz case described above. On our M4 Pro MacBook Pro, the monitor involved is an actual 160 Hz display, and we reproduced the blank second screen ourselves. We have not yet reproduced the issue on an M4 MacBook Pro or on M4 or M5 MacBook Air models.

## What we measured on the M4 Pro with the KTC

On this M4 Pro, the KTC can run at 160 Hz when it is the only display. Connecting the secondary display first and the KTC second has lit both displays. With both connected, unplugging the secondary sometimes returned the main display to 160 Hz HDR, and plugging the secondary back in then left it without a signal. The built-in HDMI port behaved differently on hot-plug, so the project keeps raw data separately for each monitor and port.

DisplayPilot's single-pipe option temporarily changes the EDID that macOS sees. For this verified KTC USB-C configuration, it keeps the monitor's original 4K 144 Hz timing, removes timings above the budget for this filter, and lets macOS choose again. macOS still allocates the pipes. The tool does not write to the monitor's EEPROM, and there is no command that forces any Mac to hand a second pipe to the secondary display.

After the change, the driver reported one horizontal pipe and one vertical pipe for the main display, with the timing not split. The user confirmed the main display running 4K 144 Hz HDR at 2048 × 1152 HiDPI, with the secondary at 4K 60 Hz. Here, 144 Hz is the outcome for this monitor and this machine, not a universal threshold for pipe usage. The result fits the M5 explanation, but it does not prove that this KTC always takes two pipes whenever it connects at 160 Hz.

## Checking your own Mac

Record the machine, the ports, the monitors, and the connection order. Use DisplayPilot's diagnostics to export a display report at three points: the main display connected alone, the secondary added, and the order reversed. Each time, note how many displays the system detects, how many actually light up, the main display's output timing, and how many pipes the driver reports. If you can capture the main display on two pipes while the secondary is dark, and on one pipe once both are lit, that before-and-after pair tests the paired-pipe explanation better than the final refresh rate alone. If the driver does not expose a pipe count, record it as unknown.

Once both displays are lit, check the HiDPI and HDR settings you need. On our KTC, raising the desktop space from 2048 × 1152 to 2304 × 1296 kept the physical output at 4K 144 Hz, but the system stopped offering HDR. Keeping the larger desktop space and dropping to 60 Hz brought HDR back. In another test, unplugging the secondary changed the main display's scaling even though the driver reported a stable link. After the single-display and dual-display layouts were matched, one retest showed no flicker. A missing HDR toggle or a brief black flash is not, on its own, evidence that pipes were paired.

[Collect data and adapt the setup with your own AI](../README.en.md#ai-setup)
