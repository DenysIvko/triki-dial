# Triki Dial product analytics

The desktop product uses the PostHog EU event capture API. The website's existing opt-in GA4 remains separate. On first launch the app offers an explicit, optional choice to share usage statistics. Until the user actively agrees, analytics is off. Existing choices are preserved on update; the choice can be changed under App (macOS) or Device and app (Windows). Builds with no project token have no analytics control and send nothing.

All accepted events have a randomly generated installation UUID, platform, version, `product=triki_dial` and an event name prefixed with `triki_`:

| Event | Meaning |
| --- | --- |
| `triki_first_open` | First observed opt-in launch for a new local analytics installation ID (best-effort, not a confirmed installer run) |
| `triki_app_opened` | App launched or collection enabled |
| `triki_settings_opened` | Settings window requested |
| `triki_controller_connected` | First live data following a disconnected state |
| `triki_controller_disconnected` | Live connection ended, including idle sleep or manual disconnect |
| `triki_wheel_opened` | Wheel opened by a deliberate gesture |
| `triki_action_result` | One action dispatch result: accepted or failed, with coarse action kind and trigger (wheel, double/strong click). Accepted volume means volume mode was opened, not that volume was changed. Accepted app/website/keyboard action means the platform accepted dispatch, not that the destination opened or acted. |

No device/Bluetooth address, firmware identifier, motion or sensor data, action name or ID, file path, URL, keystrokes, actual volume, error text or personal identity is collected. The client sets `$process_person_profile=false`, `$geoip_disable=true`, and `$ip=0.0.0.0`. PostHog's network infrastructure still receives the connection IP. No automatic capture, session replay, user profiles, crash reports, or third-party SDK dependency. In-flight requests are bounded and cancel on opt-out; a request already delivered may still be processed. Offline events are discarded rather than queued on disk. A UUID represents one local installation, not an individual.

## Configuration

Use the existing personal EU PostHog project (for example the Agent Sessions project) and reuse its public **ingestion project token**, not an API/management or secret key. Keep Triki isolated by the prefix and `product=triki_dial`. Existing Agent Sessions event names are unchanged. GitHub Actions uses repository secret `POSTHOG_PROJECT_KEY`, supplied only to packaging steps. Locally, set that environment variable to a public project token before running `./build.sh`; for Windows a file named `posthog-project-token.txt` next to the executable contains the token. Never write sensitive management credentials into packaged builds.

Recommended dashboard filter: `product = triki_dial`; track daily/weekly unique installation IDs across wheel opens and action results (engagement), app-opened vs controller-connected funnel (onboarding), actions by kind/trigger (feature usage), accepted vs failed per action kind (dispatch reliability), and OS/version breakdown. Idle Bluetooth disconnects are not necessarily failures. A launch is not a confirmed installation. The installed base includes only people who opt in.

GitHub release asset download counts are separate, non-unique downloads, not installs. The first-open event and unique opted-in installation IDs report observed app use only.

## Website engagement (GA4)

Filter the Triki Dial property to hostname exactly `triki.kivdra.com`. Use the Events
report's event count for these names. Only opted-in page loads are represented.

| Event | Counted on the website |
| --- | --- |
| `web_wheel_change` | First change of the highlighted shortcut per page. Scrolling over the wheel can do this incidentally. |
| `web_wheel_confirm` | First confirmation with the center control or Enter per page, including opening the volume control. Closing it does not count. |
| `web_volume_adjust` | First actual change in the displayed volume per page, including dragging the ring. |
| `download_macos`, `download_windows` | Each click on the corresponding GitHub installer link, including repeat clicks. |

The initial selection can be confirmed directly. These milestones can overlap.
Report them separately and never add them up as people. The wheel runs in the
browser. It cannot change system volume or establish a controller connection.
No selected label, level, pointer or key data accompanies the custom events.

For historical reports, `demo_start` counted the first button click, qualifying
key press or handled scroll over the wheel per page. Keep it separate as a
legacy interaction, including in windows spanning deployment. Do not backfill
confirmations from it. Missing rows or incomplete days do not prove zero use.

For download intent use only the two installer click events, excluding GA4's
automatic `click` and `file_download`. For distribution, compare GitHub asset
download counters for the same release and asset between observations. For
desktop activation use opted-in first opens and controller connections in
PostHog. These sources have different coverage and no shared identity. Do not
derive an installation rate by dividing one source's totals by another's.
