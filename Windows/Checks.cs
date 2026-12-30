using System.Numerics;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;

namespace Triki;

internal static class Checks
{
    internal static int Run()
    {
        foreach (bool configured in new[] { false, true })
            foreach (bool prompted in new[] { false, true })
                foreach (bool enabled in new[] { false, true })
                    if (ProductAnalytics.CanCapture(configured, prompted, enabled) != (configured && prompted && enabled)) return 36;
        var props = ProductAnalytics.Properties("test", Kind.Website, ProductAnalytics.Trigger.Wheel, ProductAnalytics.Result.Accepted);
        if (props.Count != 9 || !props["action_kind"].Equals("website") || !props["$process_person_profile"].Equals(false) || !props["$geoip_disable"].Equals(true)) return 35;
        using var view = new Overlay();
        using var editor = new Editor(new Entry("Volume", Kind.Volume));
        var cfg = new Config { FirstRun = false, Daily = false, InMemory = true };
        CheckSetup();
        var decoder = new Decoder();
        var frames = decoder.Read([34, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8]).ToList();
        if (frames.Count != 1 || !frames[0].Down || cfg.Items[0].Kind != Kind.Volume || view.Width <= 0) return 1;
        Motion motion = new(); double time = 0;
        var events = new List<Command>();
        var dial = new VolumeMotion(.5f, cfg.Items.Count, cfg.Step);
        int moved = 0;
        void Feed(int count, bool pressed = false, float rate = 0, bool volume = false)
        {
            for (int i = 0; i < count; i++)
            {
                time += 1d / 52;
                var e = motion.Feed(new Sample(pressed, new Vector3(0, 0, -rate), Vector3.UnitZ), time, cfg, volume);
                if (volume)
                {
                    dial.Turn(motion.Travel);
                    if (e == Command.Move) moved += motion.Steps;
                    double menu = .5 + (moved + motion.Fraction) / cfg.Items.Count;
                    if (Math.Abs(menu - dial.Position) > .00001) throw new Exception("Pointer travel mismatch");
                }
                if (e != Command.None) events.Add(e);
            }
        }
        Feed(52); Feed(51, true);
        if (events.Count != 0) return 2;
        Feed(5, true); Feed(10); Feed(52, rate: 30);
        if (motion.Steps != 1) return 3;
        Feed(5, true); Feed(6);
        if (!events.SequenceEqual([Command.Open, Command.Move, Command.Select])) return 4;
        motion.Start(time);
        Feed(195, volume: true);
        if (!motion.Active) return 5;
        Feed(20, volume: true);
        if (motion.Active || events.Last() != Command.Close) return 6;
        foreach (bool reverse in new[] { false, true })
        {
            cfg.Reverse = reverse;
            cfg.Degrees = reverse ? 45 : 30;
            motion.Start(time);
            Feed(2, rate: cfg.Degrees, volume: true);
            if (dial.Position == .5 || dial.Level != 50) return 7;
            Feed(50, rate: cfg.Degrees, volume: true);
            if (moved != (reverse ? -1 : 1)) return 8;
            Feed(52, rate: -cfg.Degrees, volume: true);
            Feed(10, volume: true);
            if (Math.Abs(dial.Position - .5) > .00001) return 9;
        }
        dial = new VolumeMotion(1, 8, 2);
        dial.Turn(2);
        if (dial.Position != 1 || dial.Level != 100) return 11;
        dial.Turn(-.02);
        if (dial.Position >= 1 || dial.Level != 100) return 12;
        dial.Turn(-3.98);
        if (dial.Level != 50) return 13;
        dial.Turn(-6);
        if (dial.Position != 0 || dial.Level != 0) return 15;
        dial.Turn(.8);
        if (dial.Level != 10) return 16;
        // Sample the middle of each quadrant clockwise from 12 o'clock.
        using var image = new Bitmap(494, 494);
        using var g = Graphics.FromImage(image);
        Point[] points = [new(384, 110), new(384, 384), new(110, 384), new(110, 110)];
        for (int filled = 4; filled >= 0; filled--)
        {
            g.Clear(Color.Black);
            Overlay.PaintVolumeRing(g, filled / 4d);
            Overlay.PaintPointer(g, filled / 4d);
            Point[] tips = [new(247, 13), new(481, 247), new(247, 481), new(13, 247)];
            var tip = tips[filled % 4];
            if (image.GetPixel(tip.X, tip.Y).ToArgb() != Color.White.ToArgb()) return 17;
            for (int i = 0; i < points.Length; i++)
            {
                var color = image.GetPixel(points[i].X, points[i].Y);
                bool lit = color.R > 150 || color.B > 150;
                if (lit != (i < filled)) return 14;
            }
        }
        var writer = new VolumeWriter();
        using var started = new ManualResetEventSlim();
        using var resume = new ManualResetEventSlim();
        using var finished = new ManualResetEventSlim();
        var writes = new List<int>();
        writer.Submit(() =>
        {
            writes.Add(0);
            started.Set();
            if (!resume.Wait(3000)) throw new TimeoutException("UI blocked by audio driver");
        });
        if (!started.Wait(3000)) return 18;
        for (int i = 1; i <= 100; i++)
        {
            int level = i;
            writer.Submit(() =>
            {
                writes.Add(level);
                if (level == 100) finished.Set();
            });
        }
        resume.Set();
        if (!finished.Wait(3000) || !writes.SequenceEqual([0, 100])) return 19;
        return 0;
    }

    static void CheckSetup()
    {
        static void Check(bool passed, string reason)
        {
            if (!passed) throw new InvalidOperationException(reason);
        }
        static Dashboard Offscreen(Config cfg) => new(cfg)
        {
            StartPosition = FormStartPosition.Manual, Location = new Point(-30000, -30000), ShowInTaskbar = false
        };
        static Button ButtonIn(Control parent, string title) =>
            parent.Controls.OfType<FlowLayoutPanel>().SelectMany(row => row.Controls.OfType<Button>()).Single(b => b.Text == title);
        static void Preview(Control panel, string name)
        {
            panel.PerformLayout();
            using var bitmap = new Bitmap(panel.Width, panel.Height);
            panel.DrawToBitmap(bitmap, panel.ClientRectangle);
            if (Environment.GetEnvironmentVariable("TRIKI_TEST_SCREENS") is string directory)
                bitmap.Save(Path.Combine(directory, name + ".png"), System.Drawing.Imaging.ImageFormat.Png);
        }

        var cfg = new Config { Daily = false, InMemory = true };
        using var dashboard = Offscreen(cfg);
        dashboard.Launch(false);
        var guide = dashboard.Controls.OfType<SetupGuide>().Single();
        var editor = dashboard.Controls.OfType<FlowLayoutPanel>().Single();
        Check(guide.Visible && !cfg.FirstRun && !editor.Visible, "First visible launch presents setup");
        Preview(guide, "setup");
        ButtonIn(guide, "&Skip to Wheel").PerformClick();
        Check(editor.Visible && !guide.Visible, "Skip to editor without Bluetooth");
        Preview(editor, "wheel");
        var tabs = editor.Controls.OfType<TabControl>().Single();
        tabs.SelectedIndex = 2;
        Preview(editor, "privacy");
        tabs.SelectedIndex = 0;
        var actions = tabs.TabPages[0].Controls.OfType<FlowLayoutPanel>().Single();
        actions.Controls.OfType<Button>().Single(b => b.Text == "&Setup guide").PerformClick();
        Check(guide.Visible, "Replay from Wheel");

        double time = 0;
        void Feed(int count, bool down = false, float spin = 0, float force = 1)
        {
            for (int i = 0; i < count; i++)
            {
                time += 1d / 52;
                dashboard.SampleReceived(new Sample(down, new Vector3(0, 0, -spin), Vector3.UnitZ * force), time);
            }
        }
        void Open()
        {
            Feed(35); Feed((int)(cfg.Hold * 52) + 4, true); Feed(12);
            Check(guide.Step == SetupGuide.Stage.Opened, "Hold and release opens practice");
        }
        Check(Radio.ScanFailure(BluetoothError.DisabledByPolicy) == "Bluetooth access denied"
            && Radio.ScanFailure(BluetoothError.ConsentRequired) == "Bluetooth access denied"
            && Radio.ScanFailure(BluetoothError.RadioNotAvailable) != "Bluetooth access denied",
            "Explain Bluetooth policy and consent separately from unavailable hardware");
        Radio.CheckGatt(GattCommunicationStatus.Success);
        try { Radio.CheckGatt(GattCommunicationStatus.AccessDenied); throw new Exception("Access denial was lost"); }
        catch (UnauthorizedAccessException) { }
        try { Radio.CheckGatt(GattCommunicationStatus.Unreachable); throw new Exception("Link failure was lost"); }
        catch (IOException) { }
        foreach (var message in new[] { "Bluetooth access denied", "Bluetooth unavailable · reconnect to retry", "Looking for Triki · press once to wake",
                                         "Could not connect · searching again", "Connecting to Triki", "Waiting for motion data" })
        {
            dashboard.ConnectionChanged(message, false);
            Feed(10); Feed(65, true); Feed(15);
            Check(guide.Step == SetupGuide.Stage.Ready && !guide.Complete, "No practice before valid motion");
        }
        dashboard.ConnectionChanged("Triki connected", true);
        Open(); Feed(52, spin: 30);
        Check(guide.Step == SetupGuide.Stage.Turned && guide.Index == 1, "Live movement highlights next action");
        Preview(guide, "practice");
        Feed(60, true); Feed(12);
        Check(guide.Step == SetupGuide.Stage.Cancelled, "Hold to cancel");
        Open(); Feed(950);
        Check(guide.Step == SetupGuide.Stage.Cancelled, "Idle timeout");
        Open(); Feed(4, true); Feed(6);
        Check(guide.Step == SetupGuide.Stage.Missed, "Turn before selecting on a multi-action wheel");
        Open(); Feed(52, spin: 30);
        dashboard.ConnectionChanged("Motion interrupted · searching again", false);
        Feed(4, true); Feed(8);
        Check(guide.Step == SetupGuide.Stage.Ready && guide.Index == 0, "Disconnect discards pending selection");
        dashboard.ConnectionChanged("Triki connected", true);
        Open(); dashboard.PauseSetup(true); Feed(14); Feed(60, true);
        dashboard.PauseSetup(false); Feed(80, true);
        Check(guide.NeedsRelease, "Explain a held wake button before practice");
        Feed(12);
        Check(!guide.NeedsRelease, "Stable release clears the warning");
        Check(guide.Step == SetupGuide.Stage.Ready, "Background and held press cannot complete practice");
        Open(); Feed(52, spin: 30); Feed(4, true); Feed(6);
        Check(guide.Complete && guide.Index == 1, "Physical selection acknowledged");
        dashboard.PauseSetup(true); dashboard.PauseSetup(false);
        Check(guide.Complete && guide.Index == 1, "Keep completed selection when focus returns");
        Preview(guide, "selected");
        ButtonIn(guide, "&Finish setup").PerformClick();
        Check(editor.Visible && tabs.SelectedIndex == 0, "Finish opens Wheel");
        dashboard.BeginSetup();
        Open(); dashboard.Close(); dashboard.ShowEditor();
        Check(editor.Visible && !guide.Visible, "Close and reopen ends practice");
        Check(cfg.ProductAnalyticsPrompted == null && cfg.ProductAnalyticsEnabled == null && cfg.ProductAnalyticsID == null,
            "No silent consent or installation ID");
        tabs.SelectedIndex = 2;
        var app = tabs.TabPages[2].Controls.OfType<FlowLayoutPanel>().Single();
        var sharing = app.Controls.OfType<CheckBox>().SingleOrDefault(box => box.Text == "Share anonymous usage analytics");
        using (var analytics = new ProductAnalytics(cfg))
        {
            Check(cfg.InMemory && (sharing != null) == analytics.Configured, "Only configured builds offer analytics");
            if (sharing != null)
            {
                Check(sharing.Visible && sharing.Enabled && !sharing.Checked && !analytics.Enabled, "Sharing starts off");
                sharing.Checked = true;
                Check(analytics.Enabled && cfg.ProductAnalyticsPrompted == true && cfg.ProductAnalyticsEnabled == true
                    && cfg.ProductAnalyticsID == null, "Explicit opt-in via Device and app remains isolated");
                sharing.Checked = false;
                Check(!analytics.Enabled && cfg.ProductAnalyticsPrompted == true && cfg.ProductAnalyticsEnabled == false
                    && cfg.ProductAnalyticsID == null, "Turning sharing off withdraws consent immediately");
            }
        }
        dashboard.Quit();

        foreach (bool? choice in new bool?[] { null, false, true })
        {
            var single = new Entry("Only item", Kind.Website);
            var saved = new Config
            {
                InMemory = true, Daily = false, FirstRun = false, Address = 123, Hold = 2.5,
                Items = [single], Strong = single.Id, Double = single.Id,
                ProductAnalyticsPrompted = choice.HasValue ? true : null, ProductAnalyticsEnabled = choice,
                ProductAnalyticsID = choice.HasValue ? Guid.NewGuid().ToString() : null
            };
            var before = System.Text.Json.JsonSerializer.Serialize(saved);
            using var upgraded = Offscreen(saved);
            upgraded.Launch(true);
            Check(!upgraded.Visible, "Startup remains hidden");
            upgraded.ShowEditor();
            var replay = upgraded.Controls.OfType<SetupGuide>().Single();
            Check(!replay.Visible, "Upgrade does not force onboarding");
            upgraded.BeginSetup();
            upgraded.ConnectionChanged("Triki connected", true);
            void Press(int count, bool down, float force = 1)
            {
                for (int i = 0; i < count; i++)
                    upgraded.SampleReceived(new Sample(down, Vector3.Zero, Vector3.UnitZ * force), time += 1d / 52);
            }
            Press(35, false); Press(6, true, 3); Press(40, false);
            Press(6, true); Press(6, false); Press(6, true); Press(40, false);
            Press(70, true);
            Check(replay.Step == SetupGuide.Stage.Ready, "Shortcuts blocked and custom hold time honored");
            Press(66, true); Press(10, false); Press(6, true); Press(6, false);
            Check(replay.Complete && replay.Index == 0, "One-item wheel can finish without turning");
            upgraded.EndSetup();
            Check(before == System.Text.Json.JsonSerializer.Serialize(saved), "Replay preserves settings, device and consent");
            upgraded.Quit();
        }
    }
}
