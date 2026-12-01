# DisplayPilot: 4K High-Refresh and Dual-Display Troubleshooting for Mac

[简体中文](README.md) · English · [日本語](README.ja.md)

Pairing a Mac with a 4K 160 Hz gaming monitor and a 4K 60 Hz secondary display can leave the secondary with no signal, make the main display flash black on replug, or block HDR at high-refresh HiDPI modes. DisplayPilot is a native menu bar app for Apple Silicon Macs. It reads the actual output timing, exports EDID, and applies runtime EDID overrides for verified monitors.

Why does macOS detect the secondary display but show nothing on it? In an M5 MacBook Pro case with a 4K 240 Hz dual-display setup, an Apple engineer confirmed that both display pipes had been assigned to the first-connected main display, leaving none for the secondary ([Apple engineer's explanation](https://developer.apple.com/forums/thread/814201)). Our own setup uses an M4 Pro with a KTC M27P6S, a 160 Hz monitor. By adjusting the EDID the main display advertises over USB-C so that it drives a single pipe, we measured a 4K 144 Hz HDR main display alongside a 4K 60 Hz secondary. That 144 Hz figure is the result for this particular case, not a universal pipe threshold.

The maintainer's conclusion is that the chips in scope for this Mac notebook issue are M4, M5 and M4 Pro. For the reasoning, and for how far the evidence generalizes, see the [explainer on display pipes and dual-pipe merging](docs/mac-4k160-dual-display.en.md).

[Download the Apple Silicon preview (DMG)](https://github.com/eternitytx/DisplayPilot/releases/download/v1.3.7-preview.4/DisplayPilot-macOS-arm64-preview.dmg) · [Adapt it with your own AI](#ai-setup)

## Download

[Download the Apple Silicon preview (DMG)](https://github.com/eternitytx/DisplayPilot/releases/download/v1.3.7-preview.4/DisplayPilot-macOS-arm64-preview.dmg) · [Release notes and checksums](https://github.com/eternitytx/DisplayPilot/releases/tag/v1.3.7-preview.4)

For Macs with Apple silicon. Preview 4 is ad-hoc signed and has not been notarized by Apple.

## Installation and first launch

1. Open the downloaded DMG and drag DisplayPilot into the Applications folder shown in the disk image.
2. Open DisplayPilot from Applications in Finder, then click its icon in the menu bar to see your external displays.
3. To control external display brightness with the keyboard brightness keys, enable them in the app's settings and grant Accessibility permission when prompted. Skip this if you only use the menu bar slider.

If macOS says it cannot verify the developer, first make sure the download came from this repository's releases page. If you trust the preview, try opening it once, then go to System Settings → Privacy & Security, find DisplayPilot under Security, click Open Anyway and confirm. Managed Macs may require administrator approval. See [Apple's guide to opening apps from unidentified developers](https://support.apple.com/en-us/102445).

<a id="ai-setup"></a>

## Adapt it with your own AI

If you use a different gaming monitor, copy the prompt below into an AI coding tool that can run commands on your Mac. You don't need to know the monitor model in advance. The first round only reads local data; an ordinary chat assistant can also provide the collection commands and continue once you paste back the results.

```text
Help me build a local adaptation tool for this Apple Silicon Mac and the displays actually connected to it. The goal: both displays show an image, the secondary keeps its original refresh rate, and the main display keeps as much as possible of my usual desktop scaling, high refresh rate and HDR. Use https://github.com/eternitytx/DisplayPilot as a reference and reuse its probe scripts and parsing code where possible.

Round one is read-only. Automatically identify the Mac, the macOS version, both displays and their ports. Record the current desktop scaling, render size, physical output timing, HDR state and the pipe count reported by the driver. Save the complete currently effective EDID of each display locally as separate files; if an override is already active, mark its source as unknown. If you cannot run commands, give me collection steps I can run directly and wait for my results. Ask me to confirm which displays actually show an image.

Round two: using the report and EDIDs from the same capture, compare the candidates the driver lists as single-pipe, one by one, against the original timings in the EDID for the current interface and current resolution. Where the driver reports nothing, list only the pixel clock and mark it as untested. After a trial switch, the driver's actual pipe count and both physical displays showing an image are what count. Check the base block, CTA, DisplayID and range descriptors; preserve the device identity and HDR capability declarations; re-verify checksums. Give me a table showing which timings were kept or removed, why, and what remains unknown. Do not copy KTC's EDID, 144 Hz, 1.37 GHz, or timings from another interface. If the evidence is insufficient, list what is missing.

Finally, deliver a reproducible local script, the commands to run it, candidate files (if any) and a recovery method. Before any trial switch, ask for my confirmation, back up the display modes and override state, and first verify that an independent timeout fallback can restore the original configuration; if recovery conditions are unclear, stop at the offline stage. Use only software runtime overrides; never write to the display's physical EDID EEPROM. Test one mode at a time; only after both displays are actually lit and the refresh rate and HDR have been verified do I confirm keeping it. Do not install a daemon in round one.
```

## Compatibility

| Feature | Requirements |
| --- | --- |
| Menu bar app, reading the current mode of external displays | Mac with Apple silicon (M series); build target is macOS 14 or later |
| Translucent panel | Native glass on macOS 26 and later; system visual effect material on earlier versions |
| Brightness and color adjustment | macOS exposes a matching display service and the monitor responds to the relevant DDC/CI commands |
| Limiting to a single display pipe | Automatic configuration currently matches the verified KTC M27P6S EDID fingerprint; other models, interfaces and firmware must be tested individually |

Since preview.3, matching the verified HDMI and USB-C configurations tolerates per-unit differences in the four-byte serial number in the EDID base block, and patching keeps the local serial number.

Chip architecture coverage and on-screen verification on a specific model are separate checks. USB-C, HDMI and docks may offer different display capabilities. Even when the system reads back the expected EDID, confirm that the panel actually shows an image.

In diagnostics, `factory-bytes` means the EDID read back matches the verified factory configuration. Identical bytes can also come from a software override, so the hash alone cannot tell whether an override is enabled. On the main branch, the restore-160 Hz action explicitly disables the runtime override, then checks the EDID read back and the output mode.

## Command line

The CLI ships inside the app bundle:

```sh
/Applications/DisplayPilot.app/Contents/Helpers/displaypilot list
/Applications/DisplayPilot.app/Contents/Helpers/displaypilot-probe
```

Output goes to the current directory by default. Developers can also run `swift Tools/probe-displays.swift`.

### In preview.4

Export the currently effective EDID per device: run `displaypilot list`, then pass the full display name or registry path from its output to `displaypilot dump --match "name or path" --out screen.bin`. Use the path when two devices share a name. `displaypilot modes --match "name or path"` lists device modes that map uniquely to CoreGraphics. Both read commands work with other monitor brands as long as the system exposes a readable AV service.

### Main branch only

`displaypilot brightness --match "name or path" 40` sets the backlight of a DDC/CI-capable SDR external display to 40%. Omit the percentage to read the raw hardware brightness value and its maximum. `ddc-scan` and `hud` accept the same targeting option; existing scripts that omit `--match` still target the M27P6S.

## Diagnostic reports

In the menu bar panel, open Settings, go to Diagnostics and choose the display report export (labeled 导出显示报告… in the Chinese UI), then pick a save location. No developer tools are needed. Each export creates its own DisplayProbe folder.

The full report includes the currently effective EDID, so check device identifiers before sharing it. The `summary.txt` file is meant for sharing: it lists the pipe count reported by the driver and candidate refresh rates at the current resolution, and omits the EDID fingerprint, serial number fields and registry paths. Whether a display actually shows an image still needs a human eye.

### Offline analysis of unknown models

When the preview.4 menu bar app exports a report, it generates a reviewable `candidate-N.bin` for each display and writes the match result to `summary.txt`. Running the Swift script on its own exports only raw diagnostic data.

`displaypilot candidate report.json effective-1.bin candidate.bin` chooses the filter criteria automatically. The first two files must come from the same export made by a current version. The command cross-checks filenames, EDID hashes and framebuffer mapping, then, at the current physical resolution, selects the highest-refresh detailed timing that the driver lists as single-pipe and that matches the EDID's active size, total pixels and refresh rate. The output is for offline review; HDR, other advertised formats and actual pipe allocation still need verification.

`displaypilot filter-timings INPUT MAX_HZ MAX_MHZ OUTPUT` (preview.4) checks base block, CTA detailed and DisplayID detailed timings together and produces a candidate EDID for review. It keeps the first base detailed timing and the CTA native timing, and stops if retained entries would need reordering. CTA video format codes, range descriptors and other timing sources still need separate review. Reported offsets refer to the input file, and the command does not change the current display state.

`displaypilot filter-displayid INPUT MAX_HZ MAX_MHZ OUTPUT` (included in downloads since preview.2) filters DisplayID 1.2/1.3 Type I and 2.0 Type VII standard-length progressive timings by a user-specified refresh rate and pixel clock limit. It keeps the other EDID blocks, prints the absolute offsets of removed entries and recalculates both levels of checksums. Timings in the base and CTA blocks still need review, and the command only writes a local candidate file. Choose the clock limit for the target machine and interface.

## Building from source

Building requires Xcode or the Command Line Tools with the macOS 26 SDK or later. Installing the DMG from the releases page needs no developer tools.

```sh
sh release.sh --preview
```

The preview disk image and SHA-256 file are written to `dist/`. Set `DISPLAYPILOT_BUILD_CACHE` to choose the build cache location.

For a release build, configure a Developer ID Application certificate and notarytool credentials in the local keychain, set `DISPLAYPILOT_SIGN_IDENTITY` and `DISPLAYPILOT_NOTARY_PROFILE`, and run `sh release.sh`. The script signs, notarizes, staples and runs a Gatekeeper check, then produces the distribution files.

A GitHub Actions build template lives at `ci/build.yml`. Maintainers can enable it by moving it to `.github/workflows/build.yml`.

## Feedback

If you try DisplayPilot on another Mac or monitor, share the device model, connection type and whether each display actually showed an image, or just the diagnostic summary. [Submit a compatibility report](https://github.com/eternitytx/DisplayPilot/issues/new?template=display-compatibility.yml)
