using Microsoft.Win32;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using NAudio.CoreAudioApi;

namespace Triki;

internal enum Kind { Volume, PlayPause, File, Website, Keystroke }
internal record Entry(string Name, Kind Kind, string Target = "", Keys Chord = Keys.None)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public override string ToString() => Name;
}

internal sealed class Config
{
    static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Triki Dial");
    static readonly string FileName = Path.Combine(Folder, "settings.json");
    public ulong Address { get; set; }
    public int Degrees { get; set; } = 30;
    public double Hold { get; set; } = 1;
    public int Timeout { get; set; } = 4;
    public int Step { get; set; } = 2;
    public bool Reverse { get; set; }
    public bool Flip { get; set; } = true;
    public Guid? Double { get; set; }
    public Guid? Strong { get; set; }
    public double Threshold { get; set; } = .9;
    public int Sleep { get; set; } = 15;
    public bool Daily { get; set; } = true;
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? ProductAnalyticsEnabled { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? ProductAnalyticsPrompted { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? ProductAnalyticsID { get; set; }
    public DateTime LastCheck { get; set; }
    public bool FirstRun { get; set; } = true;
    public List<Entry> Items { get; set; } = [
        new("Volume",Kind.Volume), new("Play/Pause",Kind.PlayPause),
        new("Explorer",Kind.File, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe")),
        new("Notepad",Kind.File, Path.Combine(Environment.SystemDirectory,"notepad.exe")),
        new("Calculator",Kind.File, Path.Combine(Environment.SystemDirectory,"calc.exe")),
        new("New tab",Kind.Keystroke,Chord:Keys.Control | Keys.T)
    ];
    internal bool InMemory { get; init; }
    public static Config Load()
    {
        if (!File.Exists(FileName))
        {
            // Set the installation default once, independently of showing or replaying setup.
            Login = true;
            var fresh = new Config();
            fresh.Save();
            return fresh;
        }
        var c = JsonSerializer.Deserialize<Config>(File.ReadAllText(FileName));
        if (c == null || c.Items.Count == 0 || c.Degrees < 10 || c.Step < 1 || c.Step > 5)
            throw new InvalidDataException("Invalid wheel settings in " + FileName);
        return c;
    }
    public void Save()
    {
        if (InMemory) return;
        Directory.CreateDirectory(Folder);
        File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(this));
        File.Move(FileName + ".tmp", FileName, true);
    }
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool Login
    {
        get { using var reg = Registry.CurrentUser.OpenSubKey(Key); return reg?.GetValue("Triki Dial") != null; }
        set
        {
            using var reg = Registry.CurrentUser.CreateSubKey(Key);
            if (value) reg.SetValue("Triki Dial", "\"" + Application.ExecutablePath + "\" --startup");
            else reg.DeleteValue("Triki Dial", false);
        }
    }
}

// Never hold the lock during a driver call. Coalesce pending turns to the latest target.
internal sealed class VolumeWriter
{
    readonly Lock gate = new();
    Action? pending;
    bool running;

    public void Submit(Action write)
    {
        lock (gate)
        {
            pending = write;
            if (running) return;
            running = true;
        }
        _ = Task.Run(Drain);
    }

    void Drain()
    {
        while (true)
        {
            Action write;
            lock (gate)
            {
                if (pending == null) { running = false; return; }
                write = pending;
                pending = null;
            }
            write();
        }
    }
}

internal static class Actions
{
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    public static void KeysDownUp(Keys chord)
    {
        var keys = new List<byte>();
        if (chord.HasFlag(Keys.Control)) keys.Add((byte)Keys.ControlKey);
        if (chord.HasFlag(Keys.Shift)) keys.Add((byte)Keys.ShiftKey);
        if (chord.HasFlag(Keys.Alt)) keys.Add((byte)Keys.Menu);
        keys.Add((byte)(chord & Keys.KeyCode));
        foreach (var k in keys) keybd_event(k, 0, 0, 0);
        keys.Reverse();
        foreach (var k in keys) keybd_event(k, 0, 2, 0);
    }
    public static (string Id, float Initial) ReadVolume()
    {
        using var audio = new MMDeviceEnumerator();
        using var output = audio.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
        return (output.ID, output.AudioEndpointVolume.MasterVolumeLevelScalar);
    }

    public static void SetVolume(string id, int level)
    {
        using var audio = new MMDeviceEnumerator();
        using var output = audio.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
        if (id != output.ID) throw new InvalidOperationException("Audio output changed");
        output.AudioEndpointVolume.MasterVolumeLevelScalar = level / 100f;
    }
    public static bool Web(string url) => Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https";
    public static void Open(string path) => Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    public static void Run(Entry action)
    {
        switch (action.Kind)
        {
            case Kind.PlayPause: KeysDownUp(Keys.MediaPlayPause); break;
            case Kind.Keystroke: KeysDownUp(action.Chord); break;
            case Kind.Website when Web(action.Target): Open(action.Target); break;
            case Kind.File when File.Exists(action.Target) || Directory.Exists(action.Target): Open(action.Target); break;
            default: throw new IOException("Check the target in Edit wheel.");
        }
    }
}
