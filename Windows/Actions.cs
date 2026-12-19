using Microsoft.Win32;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using NAudio.CoreAudioApi;

namespace Triki;

internal enum Kind { Volume, PlayPause, File, Website, Keystroke }
internal static class ActionTitles
{
    internal static string Title(this Kind kind) => kind switch
    {
        Kind.Volume => "Głośność",
        Kind.PlayPause => "Odtwórz/pauza",
        Kind.File => "Aplikacja lub plik",
        Kind.Website => "Strona internetowa",
        Kind.Keystroke => "Skrót klawiszowy",
        _ => throw new ArgumentOutOfRangeException(nameof(kind))
    };
}

internal record Entry(string Name, Kind Kind, string Target = "", Keys Chord = Keys.None)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    // Keep saved names, target paths and shortcut bindings unchanged.
    public override string ToString() => (Kind, Name) switch
    {
        (Kind.Volume, "Volume") or (Kind.PlayPause, "Play/Pause") => Kind.Title(),
        (Kind.File, "Explorer") when Path.GetFileName(Target) == "explorer.exe" => "Eksplorator",
        (Kind.File, "Calculator") when Path.GetFileName(Target) == "calc.exe" => "Kalkulator",
        (Kind.File, "Notepad") when Path.GetFileName(Target) == "notepad.exe" => "Notatnik",
        (Kind.Keystroke, "New tab") when Chord == (Keys.Control | Keys.T) => "Nowa karta",
        _ => Name
    };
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
    public DateTime LastCheck { get; set; }
    public bool FirstRun { get; set; } = true;
    public List<Entry> Items { get; set; } = [
        new("Volume",Kind.Volume), new("Play/Pause",Kind.PlayPause),
        new("Explorer",Kind.File, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe")),
        new("Notepad",Kind.File, Path.Combine(Environment.SystemDirectory,"notepad.exe")),
        new("Calculator",Kind.File, Path.Combine(Environment.SystemDirectory,"calc.exe")),
        new("New tab",Kind.Keystroke,Chord:Keys.Control | Keys.T)
    ];
    public static Config Load()
    {
        if (!File.Exists(FileName)) return new();
        var c = JsonSerializer.Deserialize<Config>(File.ReadAllText(FileName));
        if (c == null || c.Items.Count == 0 || c.Degrees < 10 || c.Step < 1 || c.Step > 5)
            throw new InvalidDataException("Nieprawidłowe ustawienia koła w pliku " + FileName);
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
    internal static float ChangeVolume(float scalar, int delta) =>
        Math.Clamp((int)Math.Round(scalar * 100, MidpointRounding.AwayFromZero) + delta, 0, 100) / 100f;

    public static int Volume(int delta)
    {
        using var audio = new MMDeviceEnumerator();
        using var output = audio.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
        var control = output.AudioEndpointVolume;
        if (delta != 0) control.MasterVolumeLevelScalar = ChangeVolume(control.MasterVolumeLevelScalar, delta);
        return (int)Math.Round(control.MasterVolumeLevelScalar * 100, MidpointRounding.AwayFromZero);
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
            default: throw new IOException("Sprawdź cel akcji w edytorze koła.");
        }
    }
}
