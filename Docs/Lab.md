# Triki Dial Lab

Lab is an experimental desktop build with separate settings. The stable download on the website stays on the released version.

## First minute

1. On macOS, launch **Triki Dial Lab**. If the stable app is running, choose **Switch to Lab** to hand over Bluetooth. On Windows, quit Triki Dial in the notification area before opening Lab.
2. Allow Bluetooth, press the cap once to wake it and wait for the blue icon. Close Żappka if it has the connection. For Mac media keys, scrolling and shortcuts, allow **Triki Dial Lab** in **System Settings > Privacy & Security > Accessibility**.
3. Start music, put the cap flat and try the controls below. Each turn starts after a short movement to filter out bumps. When a double click is assigned, the first click lights up immediately and the action waits 360 ms for a second click.

| Gesture | Initial profile | Tray |
| --- | --- | --- |
| Turn right or left | Raise or lower the volume | A white dot leaves a blue or violet trail |
| Click | Play or pause | Mint ring with 1 |
| Double click | Next track | Violet ring with 2 |
| Press and start turning within one second | Skip tracks in either direction | Pulse, then a moving dot |
| Hold still for a second, then release | Open the wheel | A pulsing dot |
| Turn on the wheel, then click | Choose and run an action | Moving dot, then 1 |
| Hold again or flip the cap on the wheel | Cancel | Orange cross |

A yellow warning means the connection needs attention. Open the tray menu for its status. Use **Gestures** to turn off tray animation, reverse rotation or adjust sensitivity. A strong click shows **!** when assigned. It estimates impact from acceleration. Hand movement can trigger it, so use a reversible action.

**Return to stable** from the Mac tray with **Back to stable**. On Windows, quit Lab and launch Triki Dial. Lab starts with login disabled. Keep only one version running at login.

## Make the cap adapt to your app

**Try a browser first.** In **Profiles > Add app**, choose the browser. Confirm its name in Profiles. Open **Gallery** and choose **Browser** on Mac or **Tabs** on Windows. Return to the browser. Turn to switch tabs, click to open a tab, double click to reopen a closed tab. Switch to another app to restore the **Everywhere** controls.

Profiles match a Mac bundle identifier or Windows executable name. Presets send ordinary keyboard shortcuts. A browser profile applies across the entire browser, including text fields. Use the temporary **Video** dial from the wheel for player shortcuts, and focus the player before using it. Other presets include slides, zoom, brush size and undo/redo.

- In **Profiles**, set the direct turn, press + turn and click actions. On Windows the double and strong click pickers are under **Gestures** for the selected profile. Choose a subset of menu actions or leave the selection empty for the full wheel.
- In **Wheel > Add action**, choose **Custom Dial** (Windows **Dial**). Record left and right keys, optionally click and double click. Save. Select it from the wheel to use it temporarily or assign it under Profiles. To use its buttons directly, assign the same dial to click and double click too.
- Add a **Sequence** of up to 12 existing actions. For example, open a project folder, a notes app and a dashboard URL. Steps dispatch in order. Apps can take longer to launch. A keystroke stops the sequence if the original target loses focus. On Mac, use **Apple Shortcut** to run an existing named workflow with its own waits and conditions.
- Export and import profiles on the same operating system. Only share built-in controls and custom dials. Files, websites, sequences, standalone keystrokes and Apple Shortcuts are excluded. Review the keys and import only files you trust. Import replaces the selected profile's bindings.

## More on the wheel

- **Focus** opens at 25 minutes. Turn in five-minute steps, click to begin, choose Focus again to stop. The countdown appears in the Mac menu bar or Windows Gestures panel.
- **Agents** reads a snapshot from Agent Sessions on this computer at 127.0.0.1 port 4318 when selected. Running and unread sessions come first. Turn through pages of eight and click to open a supported Codex or Claude session. Antigravity copies a resume command to the clipboard. The app never runs the copied command.
- **Dictate** on Mac needs a language shown as available under **App**, Accessibility, Speech Recognition and Microphone permissions. Focus a regular editable field, choose Dictate, speak when the pink bars appear and click to finish. Retry after first-use prompts. Optionally enable **Click, then hold to dictate** under Profiles. Click, quickly press again and hold, then release to insert. Audio stays on the Mac. Changing apps cancels dictation. Insertion checks the original field and never sends Return. Some web fields lack the required accessibility support. Windows opens system voice typing with Win+H and uses Windows speech settings.
- **Audio out** on Mac selects an output device. **Mic mute** toggles the default input if supported. Check the actual call app for its own mute state. **Volume** on the wheel shows the full dial. Turn to adjust, click to exit or wait four seconds.

## Build and verification

Run `./lab.sh install` on macOS to build for the current machine and install in ~/Applications. Quit the previous Lab build first. Run `./test.sh` for the sensor and configuration checks. The optional `./launch-test.sh --local-sessions` needs Agent Sessions with at least one supported session and briefly opens Calculator. Omit the flag for the standalone launch checks.

The Desktop pull request workflow provides **macOS-Lab** (universal ZIP) and **Windows-Lab** (x64 Setup). The Mac bundle is ad hoc signed and the Windows installer is unsigned. Use trusted builds. Lab uses the stable GitHub feed for update notices. Preview builds are distributed separately.
