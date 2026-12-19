# Triki Dial

Turn a Żabka Triki into a Bluetooth shortcut wheel for macOS and Windows. Hold the center for **one second**, release, turn and click. The highlight travels around the wheel in the direction you turn. Hold again, flip the cap or wait 18 seconds to cancel.

[Download](https://github.com/DenysIvko/triki-dial/releases/latest) · [Website](https://triki.kivdra.com/)

![Mac wheel editor with example measurements](Docs/settings.png)

## Install

- **macOS 14+** - Open Triki-Dial-macOS.dmg, drag Triki Dial into Applications, eject the disk image and launch the installed copy. Allow Bluetooth. Triki Dial requests Accessibility on launch for playback controls. Allow the installed copy in System Settings > Privacy & Security > Accessibility.
- **Windows 10 2004+ or Windows 11, x64** - Run Triki-Dial-Windows-x64-Setup.exe. The installer includes .NET and uses the current user's profile. Allow Bluetooth if prompted.
- The builds lack verified publisher signatures. macOS Gatekeeper or Windows SmartScreen may show a warning. The Mac app has an ad hoc signature and is not notarized. Compare the download against the release's SHA256SUMS.txt before installing.
- Close Żappka or any other app connected to the cap. Press the center once to wake it and wait for the connected status. The app remembers the first Triki that supplies valid frames. Use **Forget** to change controllers.
- Close the window to keep the app running. Use **Triki > Edit wheel** on Mac or double-click the tray icon on Windows to return. Open at login is enabled by default on installed builds and can be turned off in the app settings.
- A **blue dial** means Triki is sending motion data. A **yellow warning triangle** means the controller is unavailable. Click the Mac menu bar icon or right-click the Windows tray icon to see the connection status and choose **Connect** or **Reconnect**.

## Make the wheel yours

The wheel has eight slots on one page. It starts with Volume, Play/Pause, Brightness, Next track, Previous and three shortcut slots. Select any slot to replace its action, label or icon. An empty slot opens the editor. Reorder slots with the arrows. Click assignments follow the slot when it moves. Clearing a slot clears its click assignments.

- **Mac** - Select Apple Shortcut, choose a workflow from the searchable Shortcuts library, then change its label or icon if desired. The picker uses the shortcut identifier so a rename will not silently switch it to another workflow. Use Open Shortcuts to create or edit automations. For example, create a shortcut that opens a dashboard URL, then select it here. Run it in Shortcuts first to resolve prompts.
- **Windows** - Choose a local Windows shortcut (.lnk), label and optional icon. Use trusted links only.

| Clicks with the wheel closed | Default action |
| --- | --- |
| 1 | Play or pause |
| 2 | Next track |
| 3 | Previous track |
| 4 | Open Volume |

Change any assignment under **Gestures**, including turning it off. The tray counts each click immediately. Triki waits 360 ms after release to distinguish one, two or three clicks. Four clicks trigger immediately. An open wheel always responds to one click. The idle rotation indicator follows your hand without changing volume or brightness. Disable the animation under Gestures.

Volume and Brightness use the same pointer speed and direction as the wheel. The initial reading comes from the device. Turn clockwise to increase, counterclockwise to decrease. Click to finish or wait four seconds. The step and timeout are configurable. Mac brightness uses the main display's optional DisplayServices interface. Windows brightness requires an active WMI-capable display, typically a laptop panel. Some displays and fixed-level audio devices do not expose software controls.

<img src="Docs/volume.png" alt="Circular volume dial, 42% full clockwise from the top" width="360">

The earlier wheel configuration remains stored separately. Version 1.2 starts with the new layout and click assignments, preserves device and tuning preferences and carries over up to three existing Mac Apple Shortcut actions.

Rest releases Bluetooth after 15 idle minutes by default. Choose **Reconnect** or wake Triki by pressing the center button once.

## Optional Chromecast controls

Pair your own TV once on the same local network. Run the setup helper from the source directory with Python 3.11 or newer. Replace the sample name with the name shown in Chrome's Cast menu.

```sh
python3 Tools/cast_remote.py --setup "Living Room TV"
```

On Windows use `py -3` in place of `python3`. Restart Triki Dial and allow local network access if prompted. Setup installs [PyChromecast](https://github.com/home-assistant-libs/pychromecast) in a private virtual environment and records the receiver ID. Before setup the app uses only computer media controls.

- Use Chrome or another sender to start casting. Triki follows an active or paused media session on the paired receiver, including playback started by another sender. The tray menu shows the active TV volume. The same shortcuts and gesture assignments work on either output.
- Play/Pause controls the TV player. Next and Previous follow the receiver's queue when supported. Some services expose a single video or handle their own queues. In that case the TV action reports that the next or previous item is unavailable. Screen mirroring alone might not expose media controls.
- TV Volume starts at the receiver level. Changes use the receiver's volume control. Fixed-volume displays require their own remote. Brightness stays local. A dial already open never switches outputs. End the Cast session to return new commands to the computer.
- The optional worker runs under Triki Dial and uses local discovery. No receiver ID, media or credentials are sent to a cloud service by this integration. To disable it, quit Triki Dial and remove `receiver.uuid` from `~/Library/Application Support/Triki Dial/Cast` on Mac or `%LOCALAPPDATA%\Triki Dial\Cast` on Windows. The separate `cast-env` folder can also be removed.

## Updates and privacy

The app stores settings and the remembered device locally. It checks the public GitHub Releases API for a new stable version once a day. Disable that in App settings to check manually. Update checks send no sensor data or shortcuts. Download the new release, quit the running copy, and replace the Mac app or rerun Windows Setup. Settings stay in place. No update is installed silently.

## Development

- Mac with Xcode and Swift - run `./test.sh`, `./build.sh install` and `open "$HOME/Applications/Triki Dial.app"`. Quit before rebuilding. `./package-mac.sh` builds an Intel and Apple silicon DMG. `./render.sh` renders examples. `./launch-test.sh` checks navigation, the local shortcut list, tray icons and available levels without changing them.
- Windows with .NET 10 - run `dotnet build Windows`, then `dotnet run --project Windows -- --self-test`. The desktop workflow builds the standalone binary, packages it with Inno Setup 6, installs it, tests the installed executable and removes it.
- To release, update VERSION and Docs/Release.md. The desktop workflow tests both packages on pull requests. A successful main build publishes the versioned installers and SHA-256 checksums, then deploys Site to GitHub Pages.

The Mac client uses CoreBluetooth and Core Audio. The Windows client uses Windows GATT and NAudio. Both decode the 52 Hz stream, debounce the button and project gyroscope readings onto estimated gravity, so either face can point up. The wheel suppresses rotation during a press and discards interrupted input. Firmware changes are unnecessary.

Independent project. See [Żabka's instructions](https://triki.zabka.pl/), [ha-triki](https://github.com/elenium3/ha-triki/blob/main/docs/protocol.md), [Flopsstuff](https://flopsstuff.github.io/triki/guide/ble-protocol), [TrikiScope](https://github.com/Maku-hub/TrikiScope) and [TRIKI Control](https://github.com/koksny/TRIKI-Control/blob/main/docs/protocol.md) for hardware and interoperability references.
