using System.Drawing.Drawing2D;

namespace Triki;

internal sealed class Overlay : Form
{
    internal static readonly Color Ink = Color.FromArgb(15, 12, 21), Lilac = Color.FromArgb(181, 140, 255);
    internal static readonly Color Panel = Color.FromArgb(33, 30, 40);
    internal static LinearGradientBrush Spectrum(Rectangle bounds)
    {
        return new LinearGradientBrush(bounds, Color.Orange, Lilac, LinearGradientMode.Vertical)
        {
            InterpolationColors = new ColorBlend
            {
                Positions = [0f, .34f, .66f, 1f],
                Colors = [Color.FromArgb(51, 197, 232), Color.FromArgb(156, 108, 255), Color.FromArgb(233, 64, 201), Color.FromArgb(252, 135, 69)]
            }
        };
    }

    readonly System.Windows.Forms.Timer timer = new() { Interval = 1450 };
    string? notice;
    int index, volume = -1;
    double pointer;
    List<Entry> items = [];
    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams
    {
        get { var p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80 | 0x20; return p; }
    }
    public Overlay()
    {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; TopMost = true;
        StartPosition = FormStartPosition.Manual; BackColor = Ink; DoubleBuffered = true;
        timer.Tick += (_, _) => Dismiss();
    }
    public void Dismiss() { timer.Stop(); Hide(); }
    int focus;
    public void FocusDial(int minutes)
    {
        Draw(items, 0, 0);
        focus = minutes;
        pointer = minutes / 120d;
    }
    public void Draw(List<Entry> actions, int selected, int level = -1, string? message = null)
    {
        focus = 0; timer.Stop(); items = actions; index = selected; volume = level; notice = message;
        pointer = level >= 0 ? level / 100d : selected % 8 / (double)Motion.VisibleItems(items.Count, index);
        bool wheel = message == null;
        var bounds = Screen.FromPoint(Cursor.Position).WorkingArea;
        int w = wheel ? 494 : 380, h = wheel ? 494 : 88;
        SetBounds(bounds.Left + (bounds.Width - w) / 2, bounds.Top + (bounds.Height - h) / 2, w, h);
        using var shape = new GraphicsPath();
        if (wheel) shape.AddEllipse(ClientRectangle);
        else
        {
            shape.AddArc(0, 0, 42, 42, 180, 90); shape.AddArc(w - 42, 0, 42, 42, 270, 90);
            shape.AddArc(w - 42, h - 42, 42, 42, 0, 90); shape.AddArc(0, h - 42, 42, 42, 90, 90);
            shape.CloseFigure();
        }
        Region = new Region(shape);
        if (!Visible) Show();
        Invalidate();
        if (message != null) timer.Start();
    }
    public void UpdatePointer(double turns, int level = -1)
    {
        pointer = turns; volume = level;
        Invalidate();
    }

    internal static void PaintVolumeRing(Graphics g, double turns)
    {
        var track = new Rectangle(53, 53, 388, 388);
        using var pen = new Pen(Color.FromArgb(48, 42, 60), 19);
        g.DrawEllipse(pen, track);
        if (turns == 0) return;
        using var gradient = Spectrum(new Rectangle(42, 42, 410, 410));
        pen.Brush = gradient;
        if (turns == 1) g.DrawEllipse(pen, track);
        else g.DrawArc(pen, track, -90, (float)(360 * turns));
    }
    internal static void PaintPointer(Graphics g, double turns)
    {
        double angle = Math.Tau * turns;
        g.FillEllipse(Brushes.White, 243 + 234 * (float)Math.Sin(angle), 243 - 234 * (float)Math.Cos(angle), 8, 8);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var fmt = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        using var lilac = new SolidBrush(Lilac);
        void TextAt(string text, float x, float y, float size, float width, Brush color, string family = "Segoe UI")
        {
            using var font = new Font(family, size, FontStyle.Bold, GraphicsUnit.Pixel);
            g.DrawString(text, font, color, new RectangleF(x - width / 2, y - size, width, size * 2), fmt);
        }
        if (notice != null) { TextAt(notice, 190, 44, 16, 352, lilac); return; }
        using var gradient = Spectrum(ClientRectangle);
        using var rim = new Pen(gradient, 3);
        g.DrawEllipse(rim, 2, 2, 490, 490);
        using var pen = new Pen(Color.FromArgb(87, 77, 104), 2);
        for (int i = 0; i < 120; i++)
        {
            double a = Math.Tau * i / 120;
            float dx = (float)Math.Sin(a), dy = (float)Math.Cos(a), r = i % 5 == 0 ? 223 : 229;
            g.DrawLine(pen, 247 + r * dx, 247 - r * dy, 247 + 234 * dx, 247 - 234 * dy);
        }
        PaintPointer(g, pointer);
        if (focus != 0)
        {
            PaintVolumeRing(g, pointer);
            TextAt("F O C U S", 247, 165, 18, 255, lilac);
            TextAt($"{focus} min", 247, 235, 65, 344, Brushes.White);
            TextAt("Turn ±5 min · Click to begin", 247, 318, 17, 300, lilac);
            return;
        }
        if (volume >= 0)
        {
            PaintVolumeRing(g, pointer);
            var speaker = volume switch { 0 => "\uE74F", <= 33 => "\uE993", <= 66 => "\uE994", _ => "\uE995" };
            TextAt(speaker, 247, 146, 36, 90, lilac, "Segoe MDL2 Assets");
            TextAt("V O L U M E", 247, 187, 14, 180, lilac);
            TextAt($"{volume}%", 247, 243, 80, 310, Brushes.White);
            TextAt("↶  −        +  ↷", 247, 317, 22, 240, lilac);
            TextAt("Click to finish", 247, 364, 16, 200, Brushes.LightGray);
            return;
        }
        g.DrawEllipse(pen, 127, 127, 240, 240);
        int start = index / 8 * 8, count = Motion.VisibleItems(items.Count, index);
        for (int i = 0; i < count; i++)
        {
            double a = Math.Tau * i / count;
            float x = 247 + 169 * (float)Math.Sin(a), y = 247 - 169 * (float)Math.Cos(a);
            var item = items[i + start]; bool active = i + start == index;
            if (active)
            {
                g.FillEllipse(lilac, x - 50, y - 44, 100, 88);
            }
            var brush = active ? new SolidBrush(Ink) : new SolidBrush(Color.White);
            using (brush)
            {
                var symbol = item.Kind switch
                {
                    Kind.Volume => "\uE767",
                    Kind.PlayPause => "\uE768",
                    Kind.File => "\uE8B7",
                    Kind.Website => "\uE774",
                    Kind.Mute => "\uE74F",
                    Kind.Mic => "\uEC54",
                    Kind.Dictate => "\uE720",
                    Kind.Focus => "\uE916",
                    Kind.Next => "\uE893",
                    Kind.Previous => "\uE892",
                    Kind.Tracks => "\uE8D6",
                    Kind.Agents => "\uE8BD",
                    Kind.Scroll => "\uE74B",
                    Kind.Sequence => "\uE8FD",
                    Kind.Dial => "\uE7C3",
                    _ => "\uE765"
                };
                TextAt(symbol, x, y - 10, 26, 60, brush, "Segoe MDL2 Assets");
                TextAt(item.Name, x, y + 18, 13, 91, brush);
            }
        }
        if (items[index].Kind == Kind.Agents && items[index].Target != "")
        {
            TextAt(items[index].Target.Split(" · ")[0], 247, 202, 15, 175, lilac);
            TextAt(items[index].Name, 247, 233, 20, 206, Brushes.White);
            TextAt(items[index].Target.Split(" · ", 2).Last(), 247, 266, 14, 205, Brushes.White);
            TextAt("Click to select", 247, 298, 13, 170, Brushes.LightGray);
            return;
        }
        TextAt($"{index + 1}  /  {items.Count}", 247, 196, 14, 160, lilac);
        TextAt(items[index].Name, 247, 233, 24, 210, Brushes.White);
        TextAt("↶  Turn   ·   Click to run  ↷", 247, 273, 15, 224, lilac);
        TextAt("Hold 1 s to cancel", 247, 300, 13, 190, Brushes.LightGray);
    }
}
