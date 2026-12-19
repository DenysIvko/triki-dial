using System.Drawing.Drawing2D;

namespace Triki;

internal sealed class Overlay : Form
{
    internal static readonly Color Ink = Color.FromArgb(14, 23, 30), Mint = Color.FromArgb(105, 245, 199);
    readonly System.Windows.Forms.Timer timer = new() { Interval = 1450 };
    string? notice;
    int index, volume = -1;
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
    public void Draw(List<Entry> actions, int selected, int level = -1, string? message = null)
    {
        timer.Stop(); items = actions; index = selected; volume = level; notice = message;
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
    internal static void PaintVolumeRing(Graphics g, int level)
    {
        var track = new Rectangle(53, 53, 388, 388);
        using var pen = new Pen(Color.FromArgb(40, 51, 61), 19);
        g.DrawEllipse(pen, track);
        if (level == 0) return;
        pen.Color = Mint;
        if (level == 100) g.DrawEllipse(pen, track);
        else g.DrawArc(pen, track, -90, 3.6f * level);
        double angle = Math.Tau * level / 100;
        using var dot = new SolidBrush(Mint);
        g.FillEllipse(dot, 243 + 234 * (float)Math.Sin(angle), 243 - 234 * (float)Math.Cos(angle), 8, 8);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var fmt = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
        using var mint = new SolidBrush(Mint);
        void TextAt(string text, float x, float y, float size, float width, Brush color, string family = "Segoe UI")
        {
            using var font = new Font(family, size, FontStyle.Bold, GraphicsUnit.Pixel);
            g.DrawString(text, font, color, new RectangleF(x - width / 2, y - size, width, size * 2), fmt);
        }
        if (notice != null) { TextAt(notice, 190, 44, 16, 352, mint); return; }
        using var pen = new Pen(Color.FromArgb(54, 73, 82), 2);
        for (int i = 0; i < 120; i++)
        {
            double a = Math.Tau * i / 120;
            float dx = (float)Math.Sin(a), dy = (float)Math.Cos(a), r = i % 5 == 0 ? 223 : 229;
            g.DrawLine(pen, 247 + r * dx, 247 - r * dy, 247 + 234 * dx, 247 - 234 * dy);
        }
        if (volume >= 0)
        {
            PaintVolumeRing(g, volume);
            var speaker = volume switch { 0 => "\uE74F", <= 33 => "\uE993", <= 66 => "\uE994", _ => "\uE995" };
            TextAt(speaker, 247, 146, 36, 90, mint, "Segoe MDL2 Assets");
            TextAt("V O L U M E", 247, 187, 14, 180, mint);
            TextAt($"{volume}%", 247, 243, 80, 310, Brushes.White);
            TextAt("↶  −        +  ↷", 247, 317, 22, 240, mint);
            TextAt("Click to finish", 247, 364, 16, 200, Brushes.LightGray);
            return;
        }
        g.DrawEllipse(pen, 127, 127, 240, 240);
        int start = index / 8 * 8, count = Math.Min(items.Count - start, 8);
        for (int i = 0; i < count; i++)
        {
            double a = Math.Tau * i / count;
            float x = 247 + 169 * (float)Math.Sin(a), y = 247 - 169 * (float)Math.Cos(a);
            var item = items[i + start]; bool active = i + start == index;
            if (active) g.FillEllipse(mint, x - 50, y - 44, 100, 88);
            var brush = active ? new SolidBrush(Ink) : new SolidBrush(Color.White);
            using (brush)
            {
                var symbol = item.Kind switch { Kind.Volume => "\uE767", Kind.PlayPause => "\uE768", Kind.File => "\uE8B7", Kind.Website => "\uE774", _ => "\uE765" };
                TextAt(symbol, x, y - 10, 26, 60, brush, "Segoe MDL2 Assets");
                TextAt(item.Name, x, y + 18, 13, 91, brush);
            }
        }
        TextAt($"{index + 1}  /  {items.Count}", 247, 196, 14, 160, mint);
        TextAt(items[index].Name, 247, 233, 24, 210, Brushes.White);
        TextAt("↶  Turn   ·   Click to run  ↷", 247, 273, 15, 224, mint);
        TextAt("Hold 1 s to cancel", 247, 300, 13, 190, Brushes.LightGray);
    }
}
