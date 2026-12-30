using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;
using System.Text.RegularExpressions;

namespace Triki;

internal sealed class Radio(Control ui, Config config, Action<string> status, Action<Sample> emit) : IDisposable
{
    static Guid Id(int n) => new($"6e40000{n}-b5a3-f393-e0a9-e50e24dcca9e");
    BluetoothLEAdvertisementWatcher? watcher;
    BluetoothLEDevice? device;
    GattDeviceService? service;
    GattCharacteristic? tx;
    int generation;
    bool busy, live;
    double last, resting, activity;
    Decoder decoder = new();
    public static double Time => Environment.TickCount64 / 1000d;
    public bool Paused { get; private set; } = true;
    public bool Live => live;
    void Post(Action action)
    {
        if (ui.IsHandleCreated && !ui.IsDisposed)
            try { ui.BeginInvoke(action); } catch (InvalidOperationException) { }
    }
    public void Start(bool rest = false, string? retry = null)
    {
        Stop(); Paused = false;
        resting = rest ? Time : 0;
        status(retry ?? (rest ? "Resting · press after sleep or reconnect" :
            config.Address != 0 ? "Looking for your saved Triki" : "Looking for Triki · press once to wake"));
        try
        {
            watcher = new() { ScanningMode = BluetoothLEScanningMode.Active };
            watcher.Received += Found;
            watcher.Stopped += Stopped;
            watcher.Start();
        }
        catch (UnauthorizedAccessException) { Stop(); status("Bluetooth access denied"); }
        catch { Stop(); status("Bluetooth unavailable · reconnect to retry"); }
    }
    internal static string ScanFailure(BluetoothError error) =>
        error is BluetoothError.ConsentRequired or BluetoothError.DisabledByPolicy
            ? "Bluetooth access denied" : "Check Bluetooth and reconnect";

    void Stopped(BluetoothLEAdvertisementWatcher source, BluetoothLEAdvertisementWatcherStoppedEventArgs args)
    {
        var error = args.Error;
        if (error != BluetoothError.Success) Post(() =>
        {
            if (source != watcher) return;
            Stop();
            status(ScanFailure(error));
        });
    }
    void Found(BluetoothLEAdvertisementWatcher source, BluetoothLEAdvertisementReceivedEventArgs e)
    {
        if (!Regex.IsMatch(e.Advertisement.LocalName, @"^triki(\s*[0-9]+)?$", RegexOptions.IgnoreCase)) return;
        ulong address = e.BluetoothAddress;
        var type = e.BluetoothAddressType;
        Post(() =>
        {
            if (source != watcher || busy || (config.Address != 0 && config.Address != address)) return;
            if (resting > 0 && Time - resting < 15) { resting = Time; return; }
            busy = true; last = Time; source.Stop(); status("Connecting to Triki");
            Connect(address, type, generation);
        });
    }
    internal static void CheckGatt(GattCommunicationStatus result)
    {
        if (result == GattCommunicationStatus.AccessDenied) throw new UnauthorizedAccessException();
        if (result != GattCommunicationStatus.Success) throw new IOException();
    }
    async void Connect(ulong address, BluetoothAddressType type, int session)
    {
        try
        {
            var d = await BluetoothLEDevice.FromBluetoothAddressAsync(address, type);
            if (session != generation) { d?.Dispose(); return; }
            device = d ?? throw new IOException();
            var services = await d.GetGattServicesForUuidAsync(Id(1), BluetoothCacheMode.Uncached);
            if (session != generation) { foreach (var s in services.Services) s.Dispose(); return; }
            CheckGatt(services.Status);
            service = services.Services.First();
            var result = await service.GetCharacteristicsAsync(BluetoothCacheMode.Uncached);
            if (session != generation) return;
            CheckGatt(result.Status);
            var rx = result.Characteristics.First(c => c.Uuid == Id(2));
            tx = result.Characteristics.First(c => c.Uuid == Id(3));
            tx.ValueChanged += Notify;
            var subscription = await tx.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
            if (session != generation) return;
            CheckGatt(subscription);
            using var writer = new DataWriter();
            writer.WriteBytes([32, 16, 0, 208, 7, 52, 0, 3]);
            var mode = rx.CharacteristicProperties.HasFlag(GattCharacteristicProperties.Write) ? GattWriteOption.WriteWithResponse : GattWriteOption.WriteWithoutResponse;
            CheckGatt(await rx.WriteValueAsync(writer.DetachBuffer(), mode));
            if (session == generation && !live) status("Waiting for motion data");
        }
        catch (UnauthorizedAccessException)
        {
            if (session == generation) { Stop(); status("Bluetooth access denied"); }
        }
        catch { if (session == generation) Start(retry: "Could not connect · searching again"); }
    }
    void Notify(GattCharacteristic sender, GattValueChangedEventArgs args)
    {
        using var reader = DataReader.FromBuffer(args.CharacteristicValue);
        var bytes = new byte[reader.UnconsumedBufferLength];
        reader.ReadBytes(bytes);
        Post(() =>
        {
            if (sender != tx || device == null) return;
            foreach (var s in decoder.Read(bytes))
            {
                if (live && Time - last > .45) { Start(retry: "Motion interrupted · searching again"); return; }
                if (!live)
                {
                    live = true; activity = Time;
                    config.Address = device.BluetoothAddress; config.Save();
                    status("Triki connected");
                }
                last = Time;
                if (s.Down || s.Spin.Length() > 30) activity = last;
                emit(s);
            }
        });
    }
    public void Tick()
    {
        if (busy && Time - last > (live ? 2 : 12)) Start(retry: "No motion data · searching again");
        if (live && config.Sleep > 0 && Time - activity > config.Sleep * 60) Start(true);
    }
    public void Stop()
    {
        generation++; Paused = true; busy = live = false;
        if (watcher != null)
        {
            watcher.Received -= Found; watcher.Stopped -= Stopped;
            if (watcher.Status == BluetoothLEAdvertisementWatcherStatus.Started) watcher.Stop();
            watcher = null;
        }
        if (tx != null) tx.ValueChanged -= Notify;
        tx = null; service?.Dispose(); service = null; device?.Dispose(); device = null;
        decoder = new(); status("Disconnected");
    }
    public void Dispose() => Stop();
}
