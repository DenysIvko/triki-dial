using Microsoft.Win32;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using NAudio.CoreAudioApi;

namespace Triki;

internal enum Kind { Volume, PlayPause, Brightness, Next, Previous, Shortcut }
internal record Entry(string Name, Kind Kind, string Target = "", string Icon = "Automatic")
{
    [System.Text.Json.Serialization.JsonIgnore] public bool Unassigned => Kind == Kind.Shortcut && string.IsNullOrEmpty(Target);
    public Guid Id { get; init; } = Guid.NewGuid();
    public override string ToString() => Name;
}

internal sealed class Config
{
    static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Triki Dial");
    static readonly string FileName = Path.Combine(Folder, "wheel-v2.json");
    public ulong Address { get; set; }
    public int Degrees { get; set; } = 30;
    public double Hold { get; set; } = 1;
    public int Timeout { get; set; } = 4;
    public int Step { get; set; } = 2;
    public bool Reverse { get; set; }
    public bool Flip { get; set; } = true;
    public Guid?[] Clicks { get; set; }
    public bool Animate { get; set; } = true;
    public int Sleep { get; set; } = 15;
    public bool Daily { get; set; } = true;
    public DateTime LastCheck { get; set; }
    public bool FirstRun { get; set; } = true;
    public List<Entry> Items { get; set; } = [
        new("Volume",Kind.Volume), new("Play/Pause",Kind.PlayPause),
        new("Brightness", Kind.Brightness), new("Next track", Kind.Next), new("Previous", Kind.Previous),
        new("Shortcut 1", Kind.Shortcut), new("Shortcut 2", Kind.Shortcut), new("Shortcut 3", Kind.Shortcut)
    ];
    public Config() { Clicks = [Items[1].Id, Items[3].Id, Items[4].Id, Items[0].Id]; }
    public static Config Load()
    {
        if (!File.Exists(FileName))
        {
            var oldPath = Path.Combine(Folder, "settings.json");
            if (!File.Exists(oldPath)) return new();
            // The old action enum and click bindings stay in the previous settings file.
            var prefs = JsonSerializer.Deserialize<Config>(File.ReadAllText(oldPath)) ?? new();
            var fresh = new Config();
            prefs.Items = fresh.Items;
            prefs.Clicks = fresh.Clicks;
            return prefs;
        }
        var c = JsonSerializer.Deserialize<Config>(File.ReadAllText(FileName));
        if (c == null || c.Items.Count != 8 || c.Clicks.Length != 4 || c.Degrees < 10 || c.Step < 1 || c.Step > 5)
            throw new InvalidDataException("Invalid wheel settings in " + FileName);
        return c;
    }
    public void Save()
    {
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
    [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    static void MediaKey(Keys key)
    {
        keybd_event((byte)key, 0, 0, 0);
        keybd_event((byte)key, 0, 2, 0);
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
    public static (string Id, float Initial) ReadBrightness()
    {
        using var search = new System.Management.ManagementObjectSearcher(@"root\WMI",
            "SELECT InstanceName,CurrentBrightness FROM WmiMonitorBrightness WHERE Active = TRUE");
        using var results = search.Get();
        foreach (System.Management.ManagementObject monitor in results)
        {
            using (monitor) return ((string)monitor["InstanceName"], (byte)monitor["CurrentBrightness"] / 100f);
        }
        throw new IOException("No brightness control");
    }
    public static void SetBrightness(string id, int level)
    {
        using var search = new System.Management.ManagementObjectSearcher(@"root\WMI",
            "SELECT * FROM WmiMonitorBrightnessMethods WHERE Active = TRUE");
        using var results = search.Get();
        foreach (System.Management.ManagementObject monitor in results)
        {
            using (monitor)
            {
                if ((string)monitor["InstanceName"] != id) continue;
                if (Convert.ToUInt32(monitor.InvokeMethod("WmiSetBrightness", new object[] { 0u, (byte)level })) == 0) return;
            }
        }
        throw new IOException("Cannot change brightness");
    }
    public static void Open(string path) => Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    public static bool IsShortcut(string path) => path.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) && File.Exists(path);
    public static void Run(Entry action)
    {
        switch (action.Kind)
        {
            case Kind.PlayPause: MediaKey(Keys.MediaPlayPause); break;
            case Kind.Next: MediaKey(Keys.MediaNextTrack); break;
            case Kind.Previous: MediaKey(Keys.MediaPreviousTrack); break;
            case Kind.Shortcut when IsShortcut(action.Target):
                Open(action.Target); break;
            default: throw new IOException("Check the target in Edit wheel.");
        }
    }
}
