# Triki Dial

Turn a Żabka Triki into a Bluetooth shortcut wheel for macOS and Windows. Hold the center for **one second**, release, turn and click. The highlight travels around the wheel in the direction you turn. Hold again, flip the cap or wait 18 seconds to cancel.

[Download](https://github.com/DenysIvko/triki-dial/releases/latest) · [Website](https://triki.kivdra.com/)

![Mac wheel editor with example measurements](Docs/settings.png)

## Install

- **macOS 14+** - Open Triki-Dial-macOS.dmg, drag Triki Dial into Applications, eject the disk image and launch the installed copy. For keystrokes or Play/Pause, allow Triki Dial under System Settings > Privacy & Security > Accessibility. Practice works without this permission.
- **Windows 10 2004+ or Windows 11, x64** - Run Triki-Dial-Windows-x64-Setup.exe. The installer includes .NET and uses the current user's profile. Allow Bluetooth if prompted.
- The builds lack verified publisher signatures. macOS Gatekeeper or Windows SmartScreen may show a warning. The Mac app has an ad hoc signature and is not notarized. Compare the download against the release's SHA256SUMS.txt before installing.

## Connect and practice

1. Turn on Bluetooth. Close Żappka or any other app using your Żabka Triki. Keep the controller nearby, press the center once to wake it, then choose **Connect** in Triki Dial. Allow Bluetooth access if asked. Triki Dial finds the controller directly over Bluetooth LE without manual pairing.
2. Wait for motion data. Triki Dial remembers the first controller that supplies valid readings. If it keeps searching, wake the controller and retry. On Mac, check System Settings > Privacy & Security > Bluetooth. On Windows, check Bluetooth in Settings. To switch controllers, choose **Forget** and reconnect under **Device** on Mac or **Device and app** on Windows.
3. Hold the center until the wheel opens, release, then turn Triki flat until the highlight moves. Click the center briefly. Practice confirms your selection without running it. With just one action, you can click it after releasing.
4. Choose **Finish setup**. To try a real action on the default wheel, hold the center, release and click **Volume**. Turn to adjust the sound and click again to exit.

No controller handy? Choose **Skip to Wheel**. To return, open **Setup guide** in the editor (on Windows, under **Wheel**). Existing users can open it there too. Starting at login keeps the app in the background.

- Close the window to keep the app running. Use **Triki > Edit wheel** on Mac or double-click the tray icon on Windows to return. Open at login is enabled by default on installed builds and can be turned off in the app settings.
- A **blue dial** means Triki is sending motion data. A **yellow warning triangle** means the controller is unavailable. Click the Mac menu bar icon or right-click the Windows tray icon to see the connection status and choose **Connect** or **Reconnect**.

## Make the wheel yours

Choose **Add action**. Set a name and a target, save, then use the arrows to reorder. Turn past eight actions to reach the next page. Removing an action leaves the target file intact.

| Action | Behavior |
| --- | --- |
| Volume | Click once to enter. Turn clockwise to fill the ring or counterclockwise to empty it. The dial stops at 0% and 100%. Click to exit or leave it for four seconds. Set the step and timeout in the app settings. Fixed-level audio devices may require their own controls. |
| Play/Pause | Send the system play/pause key to the active media session. |
| App or file | Open an application, document or folder. |
| Website | Open an HTTP or HTTPS address in the default browser. |
| Keystroke | Record one combination. Switch to the program to control before opening the wheel. A focus change during selection cancels delivery. |
| Apple Shortcut | On Mac, run an existing workflow by name. Test it first in Shortcuts to resolve prompts. |

The white dot follows the same turns as the shortcut wheel. With eight items and the default 30° per item, a 30° turn moves the dot one eighth of the circle in either mode. The volume ring starts at the current output level. The dot moves continuously while the sound changes in steps of 2% by default. At 100%, turn counterclockwise to lower the volume. At 0%, turn clockwise to raise it.

<img src="Docs/volume.png" alt="Circular volume dial, 42% full clockwise from the top" width="360">

In **Gestures**, adjust the hold time, rotation sensitivity, direction and flip cancellation. Double-click and strong-click actions can run without opening the wheel. Both are off on fresh installs. Last impact measures a short acceleration peak in g around the click. The button reports only pressed or released, so hand movement influences this estimate. Use reversible shortcuts.

Rest releases Bluetooth after 15 idle minutes by default. The controller can keep advertising for several minutes before sleeping. Choose **Reconnect** during that interval or wake it with one press after sleep. The battery figure on Mac is a connection-time estimate that can change under load.

## Updates and privacy

The app stores settings and the remembered device locally. It checks the public GitHub Releases API for a new stable version once a day. Disable that in App settings to check manually. Update checks send no sensor data or shortcuts. Download the new release, quit the running copy, and replace the Mac app or rerun Windows Setup. Settings stay in place. No update is installed silently.

To share usage statistics, open **App** on macOS or **Device and app** on Windows and enable **Share anonymous usage analytics**. The setting is off by default. Setup never asks about analytics. Updates preserve your choice. Until you explicitly agree, no product events are sent. When you enable it, Triki Dial sends only coarse product events to PostHog EU: first observed opt-in launch, app openings, settings openings, controller connection transitions, wheel openings and action category/dispatch result. A randomly generated local installation ID, platform and app version help measure repeat usage. No controller address, motion samples, file paths, URLs, shortcut names, keystrokes, volume levels or error text are uploaded. Turning the setting off stops future collection; there is no offline backlog or session recording. PostHog receives the connection IP at the network layer, but the client disables GeoIP and person-profile processing. [Product analytics details](Docs/Analytics.md).

## Development

- Mac with Xcode and Swift - run `./test.sh`, `./build.sh install` and `open "$HOME/Applications/Triki Dial.app"`. Quit before rebuilding. `./package-mac.sh` builds an Intel and Apple silicon DMG. `./render.sh` tests the controller practice flow and renders examples, including setup previews in `.build/setup-*.png`. `./launch-test.sh` opens Calculator and closes it if the test started it.
- Windows with .NET 10 - run `dotnet build Windows`, then `dotnet run --project Windows -- --self-test`. The desktop workflow builds the standalone binary, packages it with Inno Setup 6, installs it, tests the installed executable and removes it.
- To release, update VERSION and Docs/Release.md. The desktop workflow tests both packages on pull requests. A successful main build publishes the versioned installers and SHA-256 checksums, then deploys Site to GitHub Pages.

The Mac client uses CoreBluetooth and Core Audio. The Windows client uses Windows GATT and NAudio. Both decode the 52 Hz stream, debounce the button and project gyroscope readings onto estimated gravity, so either face can point up. The wheel suppresses rotation during a press and discards interrupted input. Firmware changes are unnecessary.

Independent project. See [Żabka's instructions](https://triki.zabka.pl/), [ha-triki](https://github.com/elenium3/ha-triki/blob/main/docs/protocol.md), [Flopsstuff](https://flopsstuff.github.io/triki/guide/ble-protocol), [TrikiScope](https://github.com/Maku-hub/TrikiScope) and [TRIKI Control](https://github.com/koksny/TRIKI-Control/blob/main/docs/protocol.md) for hardware and interoperability references.
