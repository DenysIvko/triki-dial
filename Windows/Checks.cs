using System.Numerics;

namespace Triki;

internal static class Checks
{
    internal static int Run()
    {
        using var view = new Overlay();
        using var editor = new Editor(new Entry("Volume", Kind.Volume));
        var cfg = new Config { FirstRun = false, Daily = false };
        using var dashboard = new Dashboard(cfg, false);
        using (var preview = new Bitmap(dashboard.Width, dashboard.Height))
            dashboard.DrawToBitmap(preview, dashboard.ClientRectangle);
        if (CastRoute.Parse("cast 0123456789abcdef 60")?.Level != 60 ||
            CastRoute.Parse("cast 0123456789abcdef 120") != null || CastRoute.Parse("local") != null ||
            CastRoute.Command(Kind.PlayPause) != "toggle" || CastRoute.Command(Kind.Next) != "next" ||
            CastRoute.Command(Kind.Brightness) != null || CastRoute.Command(Kind.Shortcut) != null) return 31;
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
        if (cfg.Items.Count != 8 || cfg.Items.Count(x => x.Unassigned) != 3 || cfg.Clicks.Length != 4) return 20;
        foreach (var clicks in new[] { 1, 2, 3, 4 })
        {
            motion = new(); events.Clear();
            Feed(40);
            for (int i = 1; i <= clicks; i++)
            {
                Feed(5, true); Feed(2);
                if (motion.Released != i) return 21;
                Feed(6);
                if (i < 4 && events.Count > 0) return 22;
            }
            Feed(23);
            if (!events.SequenceEqual([Command.Clicks]) || motion.Clicks != clicks) return 23;
        }
        events.Clear(); Feed(52, rate: 90);
        if (motion.Travel != 0 || motion.Rotation == 0 || events.Count != 0) return 24;
        Feed(5, true); Feed(6); time += 1; Feed(52);
        if (events.Count != 0) return 25;
        using var icon = new NotifyIcon();
        var ready = SystemIcons.Application;
        using var feedback = new TrayFeedback(icon, ready);
        foreach (var pulse in Enum.GetValues<Pulse>()) feedback.Show(pulse);
        if (icon.Icon == null || icon.Icon == ready) return 26;
        feedback.Stop();
        if (icon.Icon != ready) return 27;
        return 0;
    }
}
