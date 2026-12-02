# Apple Silicon dual-display output: pipe allocation with a high-refresh 4K primary

[简体中文](mac-4k160-dual-display.md) · [English](mac-4k160-dual-display.en.md) · [日本語](mac-4k160-dual-display.ja.md)

The M4 Pro Mac mini supports simultaneous output at 4K 240 Hz and 4K 144 Hz. In the allocation model used in this investigation, two pipes serve the high-refresh primary and a third remains available for the secondary. On the M4 Pro MacBook Pro, assigning both external pipes to the primary leaves the secondary detectable but without a path for scanout. [Mac mini display specifications](https://support.apple.com/en-us/149071)

## Affected configurations and reproduction

The investigation identifies M4, M5 and M4 Pro notebooks as the affected group for this specific combination: a 4K 160 Hz primary connected before a 4K 60 Hz secondary. The published notebook configurations reach 4K 240 Hz with one display and 4K 144 Hz per display with two. The observations below are from an M4 Pro MacBook Pro, a KTC M27P6S and a Xiaomi 4K 60 Hz secondary.

| Connection sequence | Observed output |
| --- | --- |
| Connect the KTC over USB-C, then the Xiaomi | The KTC displays the desktop. macOS identifies the Xiaomi by model, but its panel reports no signal. |
| Use the same ports and cables, Xiaomi first | Both panels light up. The KTC can run at 144 Hz. |
| Disconnect and reconnect the Xiaomi while both are active | The KTC sometimes returns to 160 Hz HDR. The reconnected Xiaomi remains blank. |
| Connect the KTC to built-in HDMI | Both connection orders have produced a picture on both panels. Disconnecting one has also caused both to go blank. |

## Pipe allocation during enumeration

The monitor advertises output modes through EDID. Reading EDID establishes its identity. Continuous scanout also requires the display coprocessor (DCP) to allocate a hardware pipe. Pairing allows two pipes to drive one high-specification output.

The allocation model explains the USB-C result as follows. When the KTC connects first, its highest advertised timing calls for a pair of pipes. Adding the secondary does not automatically lower the primary's mode and redistribute those pipes. When the 60 Hz secondary connects first, it takes one pipe and the KTC initializes with a mode that fits the remaining pipe. Selecting a refresh rate in Settings changes the active mode. On re-enumeration, the full set of modes advertised by the EDID is available again. The measured pipe counts below were captured after both panels lit up. No simultaneous pipe count was captured during the failure.

## Timing budget for the KTC USB-C input

| Parameter | Value | Role |
| --- | ---: | --- |
| Reference active pixel rate per pipe | 1.37 Gpx/s | Pipe budget used in the investigation |
| Reference width per pipe | 6720 pixels | Physical output width in this case was 3840 pixels |
| Active pixel rate at 4K 160 Hz | 1.327 Gpx/s | 3840 × 2160 × 160, excluding blanking |
| Factory 160 Hz pixel clock | 1394.55 MHz | Includes blanking and exceeds the 1370 MHz filter used for this profile |
| Factory 144 Hz pixel clock | 1332.75 MHz | Falls within the filter and was retained |

Active pixel rate counts the visible raster. Pixel clock includes horizontal and vertical blanking. The 1370 MHz filter selected candidate timings for this EDID. Driver readback established the actual allocation.

## Runtime override and verification

DisplayPilot reads the entire EDID for the active input. This KTC USB-C profile contains DisplayID detailed timings beyond byte 256, so changing only the refresh range in the base block leaves high-refresh entries in place. The tool removes timings over budget, retains the factory 4K 144 Hz timing and HDR declaration, recomputes checksums and presents the revised EDID to macOS during re-enumeration. Disabling the runtime override restores the factory mode list. The monitor's EEPROM is never written.

The driver reported horizontal and vertical pipe counts of **1**, with no split. The KTC displayed **4K 144 Hz HDR** at a logical desktop size of **2048 × 1152 HiDPI** while the Xiaomi displayed **4K 60 Hz**. With both connected, selecting 2304 × 1296 HiDPI increased the render buffer from 4096 × 2304 to 4608 × 2592. The primary retained its 4K 144 Hz output, but HDR became unavailable. At the same scaling, HDR returned at 60 Hz.

To repeat the comparison, keep cables and ports fixed. Capture the primary alone, both displays with the primary connected first, and both with the secondary connected first. Compare the physical timing, driver pipe counts and visible output on both panels before selecting a candidate from that input's EDID. [Local capture and adaptation](../README.en.md#ai-setup)

[M4 / M4 Pro MacBook Pro specifications](https://support.apple.com/en-us/149474) · [M5 MacBook Pro specifications](https://support.apple.com/en-us/149463) · [MacBook Air external display support](https://support.apple.com/en-us/122212)
