using System.Numerics;

namespace Triki;

internal static class Checks
{
    internal static int Run()
    {
        using var view = new Overlay();
        using var editor = new Editor(new Entry("Volume", Kind.Volume));
        var cfg = new Config { FirstRun = false, Daily = false };
        if (cfg.Items[0].ToString() != "Głośność" || cfg.Items[0].Name != "Volume") return 15;
        if (new Entry("Moja muzyka", Kind.PlayPause).ToString() != "Moja muzyka") return 16;
        if (new Entry("Volume", Kind.Website).ToString() != "Volume") return 17;
        using var dashboard = new Dashboard(cfg, false);
        using (var preview = new Bitmap(dashboard.Width, dashboard.Height))
            dashboard.DrawToBitmap(preview, dashboard.ClientRectangle);
        var decoder = new Decoder();
        var frames = decoder.Read([34, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8]).ToList();
        if (frames.Count != 1 || !frames[0].Down || cfg.Items[0].Kind != Kind.Volume || view.Width <= 0) return 1;
        Motion motion = new(); double time = 0;
        var events = new List<Command>();
        float level = 0;
        void Feed(int count, bool pressed = false, float rate = 0, bool volume = false)
        {
            for (int i = 0; i < count; i++)
            {
                time += 1d / 52;
                var e = motion.Feed(new Sample(pressed, new Vector3(0, 0, -rate), Vector3.UnitZ), time, cfg, volume);
                if (volume && e == Command.Move) level = Actions.ChangeVolume(level, motion.Steps * cfg.Step);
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
        motion.Start(time);
        Feed(52, rate: 180, volume: true);
        if (level != .5f) return 7;
        Feed(52, rate: 180, volume: true);
        if (level != 1) return 8;
        Feed(52, rate: 72, volume: true);
        if (level != 1) return 9;
        Feed(52, rate: -360, volume: true);
        if (level != 0 || Actions.ChangeVolume(.023f, -2) != 0) return 11;
        Feed(52, rate: -72, volume: true);
        if (level != 0) return 12;
        Feed(52, rate: 36, volume: true);
        if (level != .1f) return 13;
        // Sample the middle of each quadrant clockwise from 12 o'clock.
        using var image = new Bitmap(494, 494);
        using var g = Graphics.FromImage(image);
        Point[] points = [new(384, 110), new(384, 384), new(110, 384), new(110, 110)];
        for (int filled = 4; filled >= 0; filled--)
        {
            Overlay.PaintVolumeRing(g, filled * 25);
            for (int i = 0; i < points.Length; i++)
            {
                var color = image.GetPixel(points[i].X, points[i].Y);
                bool lit = color.R > 150 || color.B > 150;
                if (lit != (i < filled)) return 14;
            }
        }
        return 0;
    }
}
