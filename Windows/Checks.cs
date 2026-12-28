using System.Numerics;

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
        var cfg = new Config { FirstRun = false, Daily = false };
        using var dashboard = new Dashboard(cfg, false);
        using (var preview = new Bitmap(dashboard.Width, dashboard.Height))
            dashboard.DrawToBitmap(preview, dashboard.ClientRectangle);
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
}
