using Microsoft.Win32;
using System.Reflection;
using System.Text.Json;

namespace Triki;

internal static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        if (args.Contains("--self-test"))
        {
            try { return Checks.Run(); }
            catch (Exception ex) { File.WriteAllText(Path.Combine(Path.GetTempPath(), "triki-check.txt"), ex.ToString()); return 10; }
        }
        using var mutex = new Mutex(true, @"Local\Kivdra.TrikiDial", out bool only);
        if (!only) { MessageBox.Show("Triki Dial is already running. Open it from the notification area."); return 0; }
        try
        {
            using var dashboard = new Dashboard(Config.Load());
            // A tray launch must not show or activate the editor, even for a frame.
            using var loop = new ApplicationContext();
            dashboard.FormClosed += (_, _) => loop.ExitThread();
            dashboard.Launch(args.Contains("--startup"));
            Application.Run(loop);
            return 0;
        }
        catch (Exception ex) { MessageBox.Show(ex.Message, "Triki Dial"); return 1; }
    }
}

internal sealed class Dashboard : Form
{
    readonly Config cfg;
    readonly ProductAnalytics analytics;
    bool wasConnected;
    readonly FlowLayoutPanel body;
    readonly TabControl tabs;
    readonly SetupGuide guide;
    bool guiding, guidePaused;
    int releaseSamples;
    readonly NotifyIcon tray;
    readonly Icon ready = new(typeof(Dashboard), "Ready.ico"), attention = new(typeof(Dashboard), "Attention.ico");
    readonly ToolStripMenuItem connection = new("Starting Bluetooth") { Enabled = false };
    readonly Overlay overlay = new();
    readonly Radio radio;
    Motion motion = new();
    readonly ListBox list = new() { Width = 480, Height = 245, BackColor = Overlay.Panel, BorderStyle = BorderStyle.None, ItemHeight = 30, DrawMode = DrawMode.OwnerDrawFixed };
    readonly Label status = new() { AutoSize = true, ForeColor = Overlay.Lilac };
    readonly Label reading = new() { AutoSize = true };
    readonly ComboBox quick = Dropdown(), strong = Dropdown();
    readonly System.Windows.Forms.Timer timer = new() { Interval = 500 };
    bool editing, updating, quit, locked, resume;
    VolumeMotion? volume;
    readonly VolumeWriter volumeWriter = new();
    string outputId = "";
    int selected;
    IntPtr original;
    const string Repo = "https://github.com/DenysIvko/triki-dial";
    readonly Version version = Assembly.GetExecutingAssembly().GetName().Version!;

    public Dashboard(Config config)
    {
        cfg = config;
        analytics = new ProductAnalytics(cfg);
        Text = "Triki Dial"; Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = new Font("Segoe UI", 10); StartPosition = FormStartPosition.CenterScreen;
        AutoScaleMode = AutoScaleMode.Dpi; ClientSize = new Size(570, 635); BackColor = Overlay.Ink; ForeColor = Color.White; FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        body = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoScroll = true, Padding = new Padding(20), FlowDirection = FlowDirection.TopDown, WrapContents = false };
        Controls.Add(body);
        var header = new Panel { Width = 522, Height = 62 };
        header.Paint += (_, e) =>
        {
            var g = e.Graphics;
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            using var brush = new SolidBrush(Overlay.Lilac);
            g.FillRectangle(brush, 0, 0, 150, 48);
            g.FillEllipse(brush, 126, 0, 48, 48);
            using var title = new Font("Segoe UI", 26, FontStyle.Bold, GraphicsUnit.Pixel);
            g.DrawString("Triki Dial", title, Brushes.Black, 21, 6);
            using var gradient = Overlay.Spectrum(header.ClientRectangle);
            using var pen = new Pen(gradient, 1.5f);
            for (int i = 0; i < 10; i++)
                g.DrawBezier(pen, 178, 30 + i * 3, 244, -10 + i, 274, 65 - i * 3, 360, 10 + i);
            g.DrawString("For Żabka Triki", Font, Brushes.White, 393, 15);
        };
        body.Controls.Add(header);
        body.Controls.Add(status);
        tabs = new TabControl { Width = 522, Height = 430 };
        tabs.DrawMode = TabDrawMode.OwnerDrawFixed;
        tabs.DrawItem += (_, e) =>
        {
            bool selected = tabs.SelectedIndex == e.Index;
            using var fill = new SolidBrush(selected ? Overlay.Lilac : Overlay.Panel);
            e.Graphics.FillRectangle(fill, e.Bounds);
            TextRenderer.DrawText(e.Graphics, tabs.TabPages[e.Index].Text, Font, e.Bounds,
                selected ? Overlay.Ink : Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        };
        body.Controls.Add(tabs);
        FlowLayoutPanel Page(string title)
        {
            var page = new TabPage(title) { BackColor = Overlay.Panel, ForeColor = Color.White };
            tabs.TabPages.Add(page);
            var stack = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(10), FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true };
            page.Controls.Add(stack); return stack;
        }
        var wheel = Page("Wheel"); var gestures = Page("Gestures"); var app = Page("Device and app");
        list.DrawItem += (_, e) =>
        {
            if (e.Index < 0 || e.Index >= cfg.Items.Count) return;
            var entry = cfg.Items[e.Index];
            bool selected = (e.State & DrawItemState.Selected) != 0;
            using var fill = new SolidBrush(selected ? Overlay.Lilac : Overlay.Panel);
            e.Graphics.FillRectangle(fill, e.Bounds);
            TextRenderer.DrawText(e.Graphics, $"{e.Index + 1}     {entry.Name}     ·     {entry.Kind}", Font, e.Bounds, selected ? Overlay.Ink : Color.White, TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        };
        list.DoubleClick += (_, _) => Edit(false);
        wheel.Controls.Add(list);
        wheel.Controls.Add(Row(Button("Add action", () => Edit(true)), Button("Edit", () => Edit(false)), Button("Up", () => MoveItem(-1)), Button("Down", () => MoveItem(1)), Button("Remove", Remove)));
        wheel.Controls.Add(Button("&Setup guide", BeginSetup));
        gestures.Controls.Add(Row(Caption("Hold (seconds)"), Number(1, 5, cfg.Hold, x => cfg.Hold = x, .5), Caption("Degrees per item"), Number(10, 60, cfg.Degrees, x => cfg.Degrees = (int)x, 5)));
        gestures.Controls.Add(Toggle("Reverse rotation", cfg.Reverse, x => cfg.Reverse = x));
        gestures.Controls.Add(Toggle("Flip to cancel", cfg.Flip, x => cfg.Flip = x));
        gestures.Controls.Add(Row(Caption("Double-click"), quick));
        gestures.Controls.Add(Row(Caption("Strong click"), strong));
        gestures.Controls.Add(Row(Caption("Impact threshold (g)"), Number(.1, 4, cfg.Threshold, x => cfg.Threshold = x, .1)));
        gestures.Controls.Add(reading);
        gestures.Controls.Add(Row(Caption("Volume timeout (s)"), Number(2, 10, cfg.Timeout, x => cfg.Timeout = (int)x), Caption("Step (%)"), Number(1, 5, cfg.Step, x => cfg.Step = (int)x)));
        quick.SelectedIndexChanged += (_, _) => { if (!updating) { cfg.Double = (quick.SelectedItem as Entry)?.Id; Changed(); } };
        strong.SelectedIndexChanged += (_, _) => { if (!updating) { cfg.Strong = (strong.SelectedItem as Entry)?.Id; Changed(); } };
        RefreshList(0);
        app.Controls.Add(Toggle("Open at login", !cfg.InMemory && Config.Login, x => { if (!cfg.InMemory) Config.Login = x; }));
        app.Controls.Add(Toggle("Check GitHub daily for updates", cfg.Daily, x => cfg.Daily = x));
        if (analytics.Configured)
        {
            app.Controls.Add(Toggle("Share anonymous usage analytics", analytics.Enabled, analytics.SetEnabled));
            var privacy = Caption("Optional. PostHog EU receives a random installation ID, app version, platform, app and wheel opens, connections and action categories and results. No paths, URLs or keys. Turn off here to stop sharing.");
            privacy.MaximumSize = new Size(454, 0);
            app.Controls.Add(privacy);
        }
        app.Controls.Add(Row(Button("Check for updates", () => CheckUpdate(false)), Caption($"Version {version.ToString(3)}")));
        app.Controls.Add(Row(Caption("Rest after idle minutes (0 = never)"), Number(0, 60, cfg.Sleep, x => cfg.Sleep = (int)x, 5)));
        radio = new Radio(this, cfg, ConnectionChanged, SampleReceived);
        app.Controls.Add(Row(Button("Reconnect", () => radio.Start()), Button("Disconnect", radio.Stop), Button("Forget", () => { radio.Stop(); cfg.Address = 0; cfg.Save(); })));
        app.Controls.Add(Button("Quit Triki Dial", Quit));
        body.Controls.Add(Caption("Hold the center, release, turn and click. Hold again for 1 s to cancel.\nClose to keep Triki Dial running. Double-click its tray icon to return."));
        guide = new SetupGuide(cfg, () => { if (!cfg.InMemory) radio.Start(); }, BeginSetup, EndSetup);
        Controls.Add(guide);
        var menu = new ContextMenuStrip();
        menu.Items.Add(connection);
        menu.Items.Add("Reconnect", null, (_, _) => radio.Start());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Edit wheel", null, (_, _) => ShowEditor());
        menu.Items.Add("Check for updates", null, (_, _) => CheckUpdate(false));
        menu.Items.Add("Quit", null, (_, _) => Quit());
        tray = new() { Icon = attention, Text = "Triki Dial · Starting Bluetooth", ContextMenuStrip = menu, Visible = !cfg.InMemory };
        tray.DoubleClick += (_, _) => ShowEditor();
        timer.Tick += (_, _) => { radio.Tick(); if (!guiding && cfg.Daily && DateTime.UtcNow - cfg.LastCheck > TimeSpan.FromDays(1)) CheckUpdate(true); };
        Deactivate += (_, _) => PauseSetup(true);
        Activated += (_, _) => PauseSetup(false);
        FormClosing += (_, e) =>
        {
            if (!quit && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; EndSetup(); Hide(); }
        };
        if (!cfg.InMemory) SystemEvents.SessionSwitch += Session;
        FormClosed += (_, _) =>
        {
            if (!cfg.InMemory) SystemEvents.SessionSwitch -= Session;
            timer.Stop(); radio.Dispose(); tray.Dispose(); ready.Dispose(); attention.Dispose(); overlay.Dispose(); analytics.Dispose();
        };
    }

    internal void Launch(bool startup)
    {
        _ = Handle;
        analytics.Capture(ProductAnalytics.Event.AppOpened);
        bool first = cfg.FirstRun;
        status.Text = connection.Text = first ? "Bluetooth not started" : "Starting Bluetooth";
        tray.Text = "Triki Dial · " + status.Text;
        if (!startup) ShowEditor();
        if (cfg.InMemory) return;
        if (!first) radio.Start();
        timer.Start();
    }

    void ConnectionChanged(string message) => ConnectionChanged(message, radio.Live);

    internal void ConnectionChanged(string message, bool live)
    {
        if (wasConnected != live)
        {
            wasConnected = live;
            analytics.Capture(wasConnected ? ProductAnalytics.Event.ControllerConnected : ProductAnalytics.Event.ControllerDisconnected);
        }
        status.Text = connection.Text = message;
        tray.Icon = live ? ready : attention;
        tray.Text = "Triki Dial · " + (radio.Paused ? message + " · Right-click to reconnect" : message);
        ResetInput();
        if (guiding) guide.Reset(message, live, guidePaused);
    }

    void Session(object? sender, SessionSwitchEventArgs e)
    {
        if (e.Reason == SessionSwitchReason.SessionLock) { locked = true; resume = !radio.Paused; radio.Stop(); }
        if (e.Reason == SessionSwitchReason.SessionUnlock) { locked = false; if (resume) radio.Start(); }
    }
    internal void ShowEditor()
    {
        analytics.Capture(ProductAnalytics.Event.SettingsOpened);
        if (cfg.FirstRun)
        {
            BeginSetup();
            cfg.FirstRun = false;
            cfg.Save();
        }
        Show(); WindowState = FormWindowState.Normal; Activate();
    }

    void ResetInput()
    {
        Dismiss();
        motion = new();
        // Ignore any press spanning a mode switch or interrupted stream.
        releaseSamples = 2;
    }

    internal void BeginSetup()
    {
        ResetInput();
        guiding = true;
        guidePaused = false;
        body.Visible = false;
        guide.Reset(status.Text, wasConnected, false);
        guide.Visible = true;
        guide.FocusPrimary();
    }

    internal void PauseSetup(bool pause)
    {
        if (!guiding || pause == guidePaused) return;
        ResetInput();
        guidePaused = pause;
        if (!guide.Complete) guide.Reset(status.Text, wasConnected, pause);
    }

    internal void EndSetup()
    {
        if (!guiding) return;
        ResetInput();
        guiding = false;
        guide.Visible = false;
        tabs.SelectedIndex = 0;
        body.Visible = true;
        list.Focus();
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (guiding && keyData == Keys.Escape) { EndSetup(); return true; }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    internal void Quit() { quit = true; Close(); }
    static ComboBox Dropdown() => new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 250 };
    internal static Button Button(string title, Action click)
    {
        var b = new Button
        {
            Text = title,
            AutoSize = true,
            Height = 32,
            FlatStyle = FlatStyle.Flat,
            BackColor = title is "Add action" or "Save action" ? Overlay.Lilac : Color.FromArgb(59, 52, 73),
            ForeColor = title is "Add action" or "Save action" ? Overlay.Ink : Color.White
        };
        b.FlatAppearance.BorderSize = 0;
        b.Click += (_, _) => click();
        return b;
    }
    internal static Label Caption(string text) => new() { Text = text, AutoSize = true, Padding = new Padding(0, 5, 0, 4) };
    internal static FlowLayoutPanel Row(params Control[] controls) { var f = new FlowLayoutPanel { AutoSize = true, WrapContents = false }; f.Controls.AddRange(controls); return f; }
    CheckBox Toggle(string name, bool value, Action<bool> apply)
    {
        var box = new CheckBox { Text = name, AutoSize = true, Checked = value };
        box.CheckedChanged += (_, _) => { apply(box.Checked); Changed(); }; return box;
    }
    NumericUpDown Number(double min, double max, double value, Action<double> apply, double step = 1)
    {
        var n = new NumericUpDown { Minimum = (decimal)min, Maximum = (decimal)max, Increment = (decimal)step, DecimalPlaces = step < 1 ? 1 : 0, Value = (decimal)value, Width = 65 };
        n.ValueChanged += (_, _) => { apply((double)n.Value); Changed(); }; return n;
    }
    void Changed() { cfg.Save(); Dismiss(); }
    void RefreshList(int at)
    {
        updating = true;
        list.Items.Clear(); list.Items.AddRange(cfg.Items.ToArray()); list.SelectedIndex = at;
        foreach (var box in new[] { quick, strong })
        {
            box.Items.Clear(); box.Items.Add("Off"); box.Items.AddRange(cfg.Items.ToArray());
            box.SelectedIndex = 1 + cfg.Items.FindIndex(x => x.Id == (box == quick ? cfg.Double : cfg.Strong));
        }
        updating = false;
    }
    void Edit(bool add)
    {
        var i = list.SelectedIndex;
        if (!add && i < 0) return;
        Dismiss(); editing = true;
        using var editor = new Editor(add ? new Entry("", Kind.File) : cfg.Items[i]);
        if (editor.ShowDialog(this) == DialogResult.OK)
        {
            if (add) { i = cfg.Items.Count; cfg.Items.Add(editor.Result); } else cfg.Items[i] = editor.Result;
            RefreshList(i); Changed();
        }
        editing = false; motion = new();
    }
    void MoveItem(int offset)
    {
        int i = list.SelectedIndex, j = i + offset;
        if (i < 0 || j < 0 || j >= cfg.Items.Count) return;
        (cfg.Items[i], cfg.Items[j]) = (cfg.Items[j], cfg.Items[i]); RefreshList(j); Changed();
    }
    void Remove()
    {
        int i = list.SelectedIndex; if (i < 0 || cfg.Items.Count <= 1) return;
        if (MessageBox.Show(this, "Remove this wheel action?", "Triki Dial", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
        var id = cfg.Items[i].Id;
        if (cfg.Double == id) cfg.Double = null; if (cfg.Strong == id) cfg.Strong = null;
        cfg.Items.RemoveAt(i); RefreshList(Math.Min(i, cfg.Items.Count - 1)); Changed();
    }
    void Dismiss() { motion.Close(Radio.Time); volume = null; overlay.Dismiss(); }
    void SampleReceived(Sample s) => SampleReceived(s, Radio.Time);
    internal void SampleReceived(Sample s, double now)
    {
        if (editing || locked || (guiding && (!wasConnected || guidePaused || guide.Complete))) return;
        if (releaseSamples > 0)
        {
            releaseSamples = s.Down ? 2 : releaseSamples - 1;
            if (guiding && (s.Down || releaseSamples == 0)) guide.RequireRelease(s.Down);
            return;
        }
        var command = motion.Feed(s, now, cfg, volume != null);
        if (guiding)
        {
            guide.Observe(command, motion);
            return;
        }
        if (Visible && !motion.Pressed && motion.Impact != 0) reading.Text = $"Last click impact   {motion.Impact:0.00} g";
        try
        {
            if (volume != null && motion.Travel != 0)
            {
                int previous = volume.Level;
                volume.Turn(motion.Travel);
                overlay.UpdatePointer(volume.Position, volume.Level);
                if (volume.Level != previous) ApplyVolume(volume, outputId, volume.Level);
                return;
            }
            switch (command)
            {
                case Command.Open:
                    analytics.Capture(ProductAnalytics.Event.WheelOpened);
                    original = Actions.GetForegroundWindow(); selected = 0; overlay.Draw(cfg.Items, selected); break;
                case Command.Move:
                    int n = cfg.Items.Count; selected = ((selected + motion.Steps) % n + n) % n;
                    overlay.Draw(cfg.Items, selected); break;
                case Command.Close: Dismiss(); break;
                case Command.Select:
                    if (volume != null) Dismiss(); else Run(cfg.Items[selected], ProductAnalytics.Trigger.Wheel); break;
                case Command.Double:
                case Command.Strong:
                    original = Actions.GetForegroundWindow();
                    if (cfg.Items.Find(x => x.Id == (command == Command.Double ? cfg.Double : cfg.Strong)) is Entry item) Run(item, command == Command.Double ? ProductAnalytics.Trigger.DoubleClick : ProductAnalytics.Trigger.StrongClick);
                    break;
            }
            if (volume == null && motion.Active && motion.Travel != 0)
                overlay.UpdatePointer((selected % 8 + motion.Fraction) / Motion.VisibleItems(cfg.Items.Count, selected));
        }
        catch { Dismiss(); overlay.Draw(cfg.Items, 0, message: "Action unavailable. Check your settings."); }
    }
    void ApplyVolume(VolumeMotion session, string device, int level)
    {
        var ui = SynchronizationContext.Current!;
        volumeWriter.Submit(() =>
        {
            try { Actions.SetVolume(device, level); }
            catch
            {
                ui.Post(_ =>
                {
                    if (volume != session || IsDisposed) return;
                    Dismiss();
                    overlay.Draw(cfg.Items, 0, message: "Check the audio output and try again");
                }, null);
            }
        });
    }
    void Run(Entry item, ProductAnalytics.Trigger trigger)
    {
        try { var accepted = RunAction(item); analytics.Capture(ProductAnalytics.Event.ActionResult, item.Kind, trigger, accepted ? ProductAnalytics.Result.Accepted : ProductAnalytics.Result.Failed); }
        catch { analytics.Capture(ProductAnalytics.Event.ActionResult, item.Kind, trigger, ProductAnalytics.Result.Failed); throw; }
    }
    bool RunAction(Entry item)
    {
        if (item.Kind == Kind.Volume)
        {
            var output = Actions.ReadVolume();
            outputId = output.Id;
            volume = new(output.Initial, Motion.VisibleItems(cfg.Items.Count, cfg.Items.IndexOf(item)), cfg.Step);
            motion.Start(Radio.Time);
            overlay.Draw(cfg.Items, 0, volume.Level);
            overlay.UpdatePointer(volume.Position, volume.Level);
            return true;
        }
        Dismiss();
        if (item.Kind == Kind.Keystroke && (original != Actions.GetForegroundWindow() || original == Handle))
        {
            overlay.Draw(cfg.Items, 0, message: "Switch to the target app and try again");
            return false;
        }
        Actions.Run(item); overlay.Draw(cfg.Items, 0, message: item.Name); return true;
    }
    async void CheckUpdate(bool silent)
    {
        cfg.LastCheck = DateTime.UtcNow; cfg.Save();
        try
        {
            using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
            client.DefaultRequestHeaders.UserAgent.ParseAdd("TrikiDial/" + version.ToString(3));
            using var json = JsonDocument.Parse(await client.GetStringAsync("https://api.github.com/repos/DenysIvko/triki-dial/releases/latest"));
            var tag = json.RootElement.GetProperty("tag_name").GetString();
            if (tag == null || !tag.StartsWith('v') || !Version.TryParse(tag[1..], out var newest)) throw new IOException();
            if (newest > version)
            {
                if (MessageBox.Show($"Download Triki Dial {newest} from GitHub?", "Update available", MessageBoxButtons.YesNo) == DialogResult.Yes)
                    Actions.Open(Repo + "/releases/latest");
            }
            else if (!silent) MessageBox.Show("Triki Dial is up to date.");
        }
        catch { if (!silent) MessageBox.Show("Could not check GitHub Releases. Try again later."); }
    }
}
