using System.Reflection;
using System.Text;
using System.Text.Json;

namespace Triki;

internal sealed class ProductAnalytics(Config config) : IDisposable
{
    internal enum Event { AppOpened, FirstOpen, SettingsOpened, ControllerConnected, ControllerDisconnected, WheelOpened, ActionResult }
    internal enum Trigger { Wheel, DoubleClick, StrongClick }
    internal enum Result { Accepted, Failed }
    readonly string token = ReadToken();
    readonly HttpClient client = new(new HttpClientHandler { UseCookies = false }) { Timeout = TimeSpan.FromSeconds(10) };
    readonly SemaphoreSlim slots = new(8);
    CancellationTokenSource cancellation = new();
    public bool Configured => token.StartsWith("phc_", StringComparison.Ordinal);
    public bool NeedsConsent => Configured && !config.ProductAnalyticsPrompted;
    public bool Enabled => CanCapture(Configured, config.ProductAnalyticsPrompted, config.ProductAnalyticsEnabled);
    internal static bool CanCapture(bool configured, bool prompted, bool enabled) => configured && prompted && enabled;

    static string ReadToken()
    {
        try { return File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "posthog-project-token.txt")).Trim(); }
        catch { return ""; }
    }

    public void SetEnabled(bool enabled)
    {
        bool wasEnabled = Enabled;
        config.ProductAnalyticsPrompted = true;
        config.ProductAnalyticsEnabled = enabled && Configured;
        config.Save();
        if (config.ProductAnalyticsEnabled) { if (!wasEnabled) Capture(Event.AppOpened); }
        else { cancellation.Cancel(); cancellation.Dispose(); cancellation = new(); }
    }

    static string EventName(Event e) => e switch {
        Event.AppOpened => "app_opened", Event.FirstOpen => "first_open", Event.SettingsOpened => "settings_opened",
        Event.ControllerConnected => "controller_connected", Event.ControllerDisconnected => "controller_disconnected",
        Event.WheelOpened => "wheel_opened", Event.ActionResult => "action_result", _ => throw new ArgumentOutOfRangeException(nameof(e))
    };

    internal static Dictionary<string, object> Properties(string version, Kind? kind = null, Trigger? trigger = null, Result? result = null)
    {
        Dictionary<string, object> p = new() {
            ["product"] = "triki_dial", ["platform"] = "windows", ["app_version"] = version, ["$process_person_profile"] = false,
            ["$geoip_disable"] = true, ["$ip"] = "0.0.0.0"
        };
        if (kind is Kind k) p["action_kind"] = k switch {
            Kind.Volume => "volume", Kind.PlayPause => "play_pause", Kind.File => "file",
            Kind.Website => "website", Kind.Keystroke => "keystroke", _ => throw new ArgumentOutOfRangeException(nameof(kind))
        };
        if (trigger is Trigger t) p["trigger"] = t switch {
            Trigger.Wheel => "wheel", Trigger.DoubleClick => "double_click", Trigger.StrongClick => "strong_click",
            _ => throw new ArgumentOutOfRangeException(nameof(trigger))
        };
        if (result is Result r) p["result"] = r == Result.Accepted ? "accepted" : "failed";
        return p;
    }

    public void Capture(Event e, Kind? kind = null, Trigger? trigger = null, Result? result = null)
    {
        if (!Enabled || !slots.Wait(0)) return;
        try
        {
            bool newInstallation = !Guid.TryParse(config.ProductAnalyticsID, out _);
            if (newInstallation)
            {
                config.ProductAnalyticsID = Guid.NewGuid().ToString();
                config.Save();
            }
            var version = Assembly.GetExecutingAssembly().GetName().Version!.ToString(3);
            var body = JsonSerializer.Serialize(new { api_key = token, distinct_id = config.ProductAnalyticsID, @event = "triki_" + EventName(e), properties = Properties(version, kind, trigger, result) });
            _ = Send(body, cancellation.Token);
            if (newInstallation && e != Event.FirstOpen) Capture(Event.FirstOpen);
        }
        catch { slots.Release(); } // Analytics must never interrupt control of the dial.
    }

    async Task Send(string body, CancellationToken ct)
    {
        try
        {
            using var content = new StringContent(body, Encoding.UTF8, "application/json");
            using var response = await client.PostAsync("https://eu.i.posthog.com/i/v0/e/", content, ct).ConfigureAwait(false);
        }
        catch { } // No disk queue or network retry.
        finally { slots.Release(); }
    }

    public void Dispose() { cancellation.Cancel(); cancellation.Dispose(); client.Dispose(); }
}
