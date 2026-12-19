using System.Diagnostics;
using System.Reflection;
using System.Text;
using System.Threading.Channels;

namespace Triki;

internal sealed record CastRoute(string Key, int Level)
{
    internal static CastRoute? Parse(string message)
    {
        if (message.Split(' ') is ["cast", var key, var value] && key.Length == 16 &&
            key.All(Uri.IsHexDigit) && int.TryParse(value, out var level) && level is >= 0 and <= 100)
            return new(key, level);
        return null;
    }
    internal static string? Command(Kind kind) => kind switch
    {
        Kind.PlayPause => "toggle", Kind.Next => "next", Kind.Previous => "previous", _ => null
    };
}

internal sealed class CastRemote : IDisposable
{
    readonly Channel<string> requests = Channel.CreateBounded<string>(64);
    readonly Lock gate = new();
    Process? worker;
    CastRoute? route;
    long updated;
    public CastRoute? Route
    {
        get { lock (gate) return Environment.TickCount64 - updated < 7000 ? route : null; }
    }

    public void Start(Action<string> notify)
    {
        var folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Triki Dial", "Cast");
        var python = Path.Combine(folder, "cast-env", "Scripts", "python.exe");
        if (!File.Exists(python) || !File.Exists(Path.Combine(folder, "receiver.uuid"))) return;
        using var source = Assembly.GetExecutingAssembly().GetManifestResourceStream("Triki.cast_remote.py")!;
        using var reader = new StreamReader(source);
        var info = new ProcessStartInfo(python)
        {
            CreateNoWindow = true, UseShellExecute = false, RedirectStandardInput = true,
            RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8,
            ArgumentList = { "-I", "-u", "-c", reader.ReadToEnd(), "--worker" }
        };
        try
        {
            worker = Process.Start(info);
            if (worker != null) _ = Pump(worker, notify);
        }
        catch (System.ComponentModel.Win32Exception) { }
    }

    async Task Pump(Process process, Action<string> notify)
    {
        var ui = SynchronizationContext.Current!;
        try
        {
            await Task.WhenAll(Read(), Write()).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is IOException or InvalidOperationException or ObjectDisposedException) { }

        async Task Read()
        {
            try
            {
                while (await process.StandardOutput.ReadLineAsync().ConfigureAwait(false) is string line)
                {
                    if (line.StartsWith("notice ", StringComparison.Ordinal))
                        ui.Post(_ => notify(line[7..]), null);
                    else lock (gate) { route = CastRoute.Parse(line); updated = Environment.TickCount64; }
                }
            }
            finally
            {
                lock (gate) route = null;
                requests.Writer.TryComplete();
            }
        }

        async Task Write()
        {
            await foreach (var request in requests.Reader.ReadAllAsync().ConfigureAwait(false))
                await process.StandardInput.WriteLineAsync(request).ConfigureAwait(false);
        }
    }

    public bool Send(string key, string op) => Route?.Key == key && requests.Writer.TryWrite($"{key} {op}");

    public void Dispose()
    {
        requests.Writer.TryComplete();
        if (worker == null) return;
        try { worker.StandardInput.Close(); } catch (IOException) { }
        worker.Dispose();
    }
}
