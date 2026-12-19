using System.Runtime.InteropServices;
using System.Drawing.Drawing2D;

namespace Triki;

internal enum Pulse { Press, Hold, Single, Double, Triple, Four, Turn, Cancel, Done }

internal sealed class TrayFeedback(NotifyIcon tray, Icon ready) : IDisposable
{
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr handle);
    Icon? frame;
    double phase, time, expiry, last;
    int direction;
    Pulse shown;
    readonly System.Windows.Forms.Timer timer = new() { Interval = 35 };

    public void Show(Pulse pulse, double delta = 0)
    {
        double now = Radio.Time;
        if (!timer.Enabled || shown != pulse) time = now;
        if (!timer.Enabled) { timer.Tick += Tick; timer.Start(); }
        expiry = now + (pulse == Pulse.Press ? 1.05 : delta == 0 ? .65 : .30);
        phase += delta / 8;
        shown = pulse;
        direction = Math.Sign(delta);
        if (delta == 0 || now - last > .034) Tick(null, EventArgs.Empty);
    }

    void Tick(object? sender, EventArgs e)
    {
        last = Radio.Time;
        if (last >= expiry) { Stop(); return; }
        using Bitmap bitmap = new(40, 40);
        using var g = Graphics.FromImage(bitmap);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Color accent = shown switch
        {
            Pulse.Triple => Color.Cyan,
            Pulse.Four => Color.HotPink,
            Pulse.Cancel => Color.Orange,
            Pulse.Double => Overlay.Lilac,
            Pulse.Press or Pulse.Hold => Color.Cyan,
            Pulse.Turn => direction < 0 ? Overlay.Lilac : Color.DeepSkyBlue,
            _ => Color.Aquamarine
        };
        g.FillEllipse(Brushes.MidnightBlue, 0, 0, 40, 40);
        using var pen = new Pen(shown == Pulse.Turn ? Color.SlateBlue : accent, 4);
        g.DrawEllipse(pen, 4, 4, 32, 32);
        var beat = (float)Math.Cos((last - time) * 16);
        if (shown == Pulse.Turn)
        {
            for (int i = 12; i >= 0; i--)
            {
                double a = Math.Tau * phase - direction * i * .16;
                using var brush = new SolidBrush(i == 0 ? Color.White : Color.FromArgb(245 - i * 17, accent));
                float r = 4.8f - .18f * i;
                g.FillEllipse(brush, 20 + 15 * (float)Math.Sin(a) - r, 20 - 15 * (float)Math.Cos(a) - r, r * 2, r * 2);
            }
            g.FillEllipse(Brushes.White, 17, 17, 6, 6);
        }
        else if (shown is Pulse.Press or Pulse.Hold) g.FillEllipse(Brushes.White, 11 - beat, 11 - beat, 18 + beat * 2, 18 + beat * 2);
        else
        {
            var mark = shown switch { Pulse.Single => "1", Pulse.Double => "2", Pulse.Triple => "3", Pulse.Four => "4", Pulse.Cancel => "×", _ => "✓" };
            using var font = new Font("Segoe UI", 24 + beat, FontStyle.Bold, GraphicsUnit.Pixel);
            using var fmt = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
            g.DrawString(mark, font, Brushes.White, new RectangleF(0, 0, 40, 39), fmt);
        }
        var handle = bitmap.GetHicon();
        try
        {
            using var icon = Icon.FromHandle(handle);
            var next = (Icon)icon.Clone();
            tray.Icon = next;
            frame?.Dispose();
            frame = next;
        }
        finally { DestroyIcon(handle); }
    }
    public void Stop()
    {
        timer.Stop(); timer.Tick -= Tick;
        if (frame != null) { tray.Icon = ready; frame.Dispose(); frame = null; }
    }
    public void Dispose() { Stop(); timer.Dispose(); }
}
