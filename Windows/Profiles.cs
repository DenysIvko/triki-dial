using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Triki;

internal sealed record Dial(Keys Left, Keys Right, Keys Tap = Keys.None, Keys Twice = Keys.None, double Speed = 1, int Timeout = 4)
{
    public bool Valid => Left != Keys.None && Right != Keys.None && Speed is >= .5 and <= 3 && Timeout is >= 2 and <= 20;
}

internal sealed record Bindings
{
    public Guid? Turn { get; set; }
    public Guid? Held { get; set; }
    public Guid? Tap { get; set; }
    public Guid? Twice { get; set; }
    public Guid? Strong { get; set; }
    public Guid[] Wheel { get; set; } = [];
    public void Remove(Guid id)
    {
        if (Turn == id) Turn = null;
        if (Held == id) Held = null;
        if (Tap == id) Tap = null;
        if (Twice == id) Twice = null;
        if (Strong == id) Strong = null;
        Wheel = Wheel.Where(x => x != id).ToArray();
    }
}

internal static class Catalog
{
    public const string Global = "Everywhere";
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr handle, out uint pid);
    public static string Foreground(IntPtr hwnd)
    {
        try
        {
            GetWindowThreadProcessId(hwnd, out uint pid);
            using var p = Process.GetProcessById((int)pid);
            return p.ProcessName.ToLowerInvariant() + ".exe";
        }
        catch { return Global; }
    }

    public static Entry[] Gallery() =>
    [
        new("Tabs",Kind.Dial) { Dial = new(Keys.Control|Keys.Shift|Keys.Tab,Keys.Control|Keys.Tab,Keys.Control|Keys.T,Keys.Control|Keys.Shift|Keys.T) },
        new("Video",Kind.Dial) { Dial = new(Keys.Left,Keys.Right,Keys.Space,Keys.F) },
        new("Zoom",Kind.Dial) { Dial = new(Keys.Control|Keys.OemMinus,Keys.Control|Keys.Oemplus,Keys.Control|Keys.D0) },
        new("Slides",Kind.Dial) { Dial = new(Keys.Left,Keys.Right,Keys.Escape) },
        new("Undo / Redo",Kind.Dial) { Dial = new(Keys.Control|Keys.Z,Keys.Control|Keys.Y) },
        new("Brush",Kind.Dial) { Dial = new(Keys.OemOpenBrackets,Keys.OemCloseBrackets,Keys.Control|Keys.Z) },
        new("Pages",Kind.Dial) { Dial = new(Keys.PageUp,Keys.PageDown) },
        new("Files",Kind.Dial) { Dial = new(Keys.Up,Keys.Down,Keys.Enter) },
        new("Speed",Kind.Dial) { Dial = new(Keys.Shift|Keys.Oemcomma,Keys.Shift|Keys.OemPeriod,Keys.K) },
        new("Meet",Kind.Dial) { Dial = new(Keys.VolumeDown, Keys.VolumeUp,Keys.Control|Keys.D,Keys.Control|Keys.E) }
    ];
    public static Config Starter()
    {
        Config c = new();
        Entry[] presets = Gallery();
        c.Items = [new("Volume",Kind.Volume),new("Play/Pause",Kind.PlayPause),new("Agents",Kind.Agents),new("Focus",Kind.Focus),
            presets[0],new("Dictate",Kind.Dictate),new("Scroll",Kind.Scroll),new("Tracks",Kind.Tracks),
            new("Next track",Kind.Next),new("Mute",Kind.Mute),new("Previous",Kind.Previous),presets[1],presets[2],presets[3],presets[4],new("Mic mute",Kind.Mic)];
        c.Everywhere = new() { Turn = c.Items[0].Id, Held = c.Items[7].Id, Tap = c.Items[1].Id, Twice = c.Items[8].Id };
        return c;
    }
}

internal sealed record PresetFile(int Version, Bindings Profile, Entry[] Actions)
{
    static IEnumerable<Guid> IDs(Bindings p) => new[] { p.Turn, p.Held, p.Tap, p.Twice, p.Strong }.OfType<Guid>().Concat(p.Wheel);
    public static PresetFile Export(Config c, Bindings p) =>
        new PresetFile(1, p, c.Items.Where(x => IDs(p).Contains(x.Id)).ToArray()).Checked();
    public PresetFile Checked()
    {
        if (Version != 1 || Actions.Length > 64 || Actions.Select(a => a.Id).Distinct().Count() != Actions.Length ||
            Profile.Wheel.Length > 64 || Profile.Wheel.Distinct().Count() != Profile.Wheel.Length ||
            !IDs(Profile).ToHashSet().SetEquals(Actions.Select(a => a.Id)) ||
            new[] { Profile.Turn, Profile.Held }.OfType<Guid>().Any(id => !Actions.Single(a => a.Id == id).Rotary) ||
            Actions.Any(a => a.Name.Length > 64 || !Enum.IsDefined(a.Kind) || a.Kind is Kind.File or Kind.Website or Kind.Keystroke or Kind.Sequence ||
                a.Chord != Keys.None || a.Target != "" || a.Steps != null || (a.Kind == Kind.Dial ? a.Dial?.Valid != true : a.Dial != null)))
            throw new InvalidDataException("Share only built-in actions or custom dials.");
        return this;
    }
    public Bindings Import(Config c)
    {
        Checked();
        var map = new Dictionary<Guid, Guid>();
        foreach (var a in Actions)
        {
            var match = c.Items.Find(x => x.Kind == a.Kind && x.Name == a.Name && x.Dial == a.Dial);
            if (match == null) { match = a with { Id = Guid.NewGuid() }; c.Items.Add(match); }
            map[a.Id] = match.Id;
        }
        Guid? Get(Guid? id) => id.HasValue ? map[id.Value] : null;
        return new()
        {
            Turn = Get(Profile.Turn),
            Held = Get(Profile.Held),
            Tap = Get(Profile.Tap),
            Twice = Get(Profile.Twice),
            Strong = Get(Profile.Strong),
            Wheel = Profile.Wheel.Select(i => map[i]).ToArray()
        };
    }
}

internal sealed record AgentRow(string Source, string Title, string Project, string Id, string? SessionId, bool Running, bool? Unread, string? Status, double ActivityAt)
{
    public string State => Running ? "Running" : Status == "failed" ? "Failed" : Unread == true ? "Unread" : Status == "completed" ? "Done" : "Idle";
    public string? Destination
    {
        get
        {
            var id = SessionId ?? Id;
            var local = id.StartsWith("local_", StringComparison.Ordinal);
            var token = local ? id[6..] : id;
            if (!Guid.TryParseExact(token, "D", out _)) return null;
            return Source switch
            {
                "codex" when !local => "codex://threads/" + token,
                "claude" => local ? "claude://epitaxy/" + id : "claude://resume?session=" + token,
                "antigravity" when !local => "agy --conversation " + token,
                _ => null
            };
        }
    }
    record Snapshot(int SchemaVersion, string Service, AgentRow[] Sessions, AgentRow[]? FavoriteSessions);
    public static async Task<List<AgentRow>> Load()
    {
        using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false, UseCookies = false }) { Timeout = TimeSpan.FromSeconds(3), MaxResponseContentBufferSize = 8 * 1024 * 1024 };
        var bytes = await http.GetByteArrayAsync("http://127.0.0.1:4318/api/sessions");
        var snapshot = JsonSerializer.Deserialize<Snapshot>(bytes, JsonSerializerOptions.Web);
        if (snapshot is not { SchemaVersion: 1, Service: "agent-sessions" }) throw new IOException();
        return snapshot.Sessions.Concat(snapshot.FavoriteSessions ?? []).Where(x => x.Destination != null).DistinctBy(x => x.Id)
            .OrderBy(x => x.Running ? 0 : x.Unread == true ? 1 : x.Status == "failed" ? 2 : 3).ThenByDescending(x => x.ActivityAt).ToList();
    }
}
