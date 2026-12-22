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
        try { Application.Run(new Dashboard(Config.Load(), args.Contains("--startup"))); return 0; }
        catch (Exception ex) { MessageBox.Show(ex.Message, "Triki Dial"); return 1; }
    }
}

internal sealed partial class Dashboard : Form
{
    readonly Config cfg;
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

    public Dashboard(Config config, bool startup)
    {
        cfg = config;
        Text = Config.ProductName; Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = new Font("Segoe UI", 10); StartPosition = FormStartPosition.CenterScreen;
        AutoScaleMode = AutoScaleMode.Dpi; ClientSize = new Size(570, 635); BackColor = Overlay.Ink; ForeColor = Color.White; FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        var body = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(20), FlowDirection = FlowDirection.TopDown, WrapContents = false };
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
        var tabs = new TabControl { Width = 522, Height = 430 };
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
        wheel.Controls.Add(Caption("Select Volume, then turn. Click once to exit."));
        gestures.Controls.Add(Row(Caption("Hold (seconds)"), Number(1, 5, cfg.Hold, x => cfg.Hold = x, .5), Caption("Degrees per item"), Number(10, 60, cfg.Degrees, x => cfg.Degrees = (int)x, 5)));
        gestures.Controls.Add(Toggle("Reverse rotation", cfg.Reverse, x => cfg.Reverse = x));
        gestures.Controls.Add(Toggle("Flip to cancel", cfg.Flip, x => cfg.Flip = x));
        gestures.Controls.Add(Row(Caption("Double-click"), quick));
        gestures.Controls.Add(Row(Caption("Strong click"), strong));
        gestures.Controls.Add(Row(Caption("Impact threshold (g)"), Number(.1, 4, cfg.Threshold, x => cfg.Threshold = x, .1)));
        gestures.Controls.Add(reading);
        gestures.Controls.Add(Row(Caption("Volume timeout (s)"), Number(2, 10, cfg.Timeout, x => cfg.Timeout = (int)x), Caption("Step (%)"), Number(1, 5, cfg.Step, x => cfg.Step = (int)x)));
        wheelItems = cfg.Items;
        StudioPages(Page("Profiles"), Page("Gallery"), gestures);
        RefreshList(0);
        if (cfg.FirstRun) { if (!Config.IsLab) Config.Login = true; cfg.FirstRun = false; cfg.Save(); }
        app.Controls.Add(Toggle("Open at login", Config.Login, x => Config.Login = x));
        app.Controls.Add(Toggle("Check GitHub daily for updates", cfg.Daily, x => cfg.Daily = x));
        app.Controls.Add(Row(Button("Check for updates", () => CheckUpdate(false)), Caption($"Version {version.ToString(3)}")));
        app.Controls.Add(Row(Caption("Rest after idle minutes (0 = never)"), Number(0, 60, cfg.Sleep, x => cfg.Sleep = (int)x, 5)));
        radio = new Radio(this, cfg, ConnectionChanged, SampleReceived);
        app.Controls.Add(Row(Button("Reconnect", () => radio.Start()), Button("Disconnect", radio.Stop), Button("Forget", () => { radio.Stop(); cfg.Address = 0; cfg.Save(); })));
        app.Controls.Add(Button("Quit Triki Dial", Quit));
        body.Controls.Add(Caption("Hold for 1 second by default. Release, turn and click to run.\nHold again to cancel. Closing this window keeps Triki Dial in the tray."));
        var menu = new ContextMenuStrip();
        menu.Items.Add(connection);
        menu.Items.Add("Reconnect", null, (_, _) => radio.Start());
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Edit wheel", null, (_, _) => ShowEditor());
        menu.Items.Add("Check for updates", null, (_, _) => CheckUpdate(false));
        menu.Items.Add("Quit", null, (_, _) => Quit());
        tray = new() { Icon = attention, Text = Config.ProductName + " · Starting Bluetooth", ContextMenuStrip = menu, Visible = true };
        feedback = new TrayFeedback(tray, ready);
        tray.DoubleClick += (_, _) => ShowEditor();
        Shown += (_, _) => { if (startup) Hide(); radio.Start(); timer.Start(); };
        timer.Tick += (_, _) =>
        {
            if (expires > 0 && Radio.Time > expires && !motion.Pressed && !motion.Pending && !motion.Active) { expires = 0; rotor = transient = null; volume = null; directVolume = false; overlay.Dismiss(); }
            radio.Tick(); if (cfg.Daily && DateTime.UtcNow - cfg.LastCheck > TimeSpan.FromDays(1)) CheckUpdate(true);
        };
        FormClosing += (_, e) => { if (!quit && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); } };
        SystemEvents.SessionSwitch += Session;
        FormClosed += (_, _) => { SystemEvents.SessionSwitch -= Session; timer.Stop(); radio.Dispose(); countdown.Dispose(); feedback.Dispose(); tray.Dispose(); ready.Dispose(); attention.Dispose(); overlay.Dispose(); };
    }

    void ConnectionChanged(string message)
    {
        status.Text = connection.Text = message;
        feedback.Stop();
        tray.Icon = radio.Live ? ready : attention;
        tray.Text = Config.ProductName + " · " + (radio.Paused ? message + " · Right-click to reconnect" : message);
        ClearMode(); motion = new();
    }

    void Session(object? sender, SessionSwitchEventArgs e)
    {
        if (e.Reason == SessionSwitchReason.SessionLock) { locked = true; resume = !radio.Paused; radio.Stop(); }
        if (e.Reason == SessionSwitchReason.SessionUnlock) { locked = false; if (resume) radio.Start(); }
    }
    void ShowEditor() { Show(); WindowState = FormWindowState.Normal; Activate(); }
    void Quit() { quit = true; Close(); }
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
        RefreshAssignments();
    }
    void Edit(bool add)
    {
        var i = list.SelectedIndex;
        if (!add && i < 0) return;
        Dismiss(); editing = true;
        using var editor = new Editor(add ? new Entry("", Kind.File) : cfg.Items[i], cfg.Items);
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
        cfg.Everywhere.Remove(id);
        foreach (var bindings in cfg.Profiles.Values) bindings.Remove(id);
        cfg.Items.RemoveAt(i); RefreshList(Math.Min(i, cfg.Items.Count - 1)); Changed();
    }
    void ClearMode()
    {
        generation++;
        volume = null; directVolume = false; sessions = null; minutes = 0; rotor = transient = null; expires = 0; sum = 0; overlay.Dismiss();
    }
    void Dismiss() { motion.Close(Radio.Time); ClearMode(); }
    void SampleReceived(Sample s)
    {
        if (editing || locked || Modal || !Enabled) return;
        try
        {
            var hwnd = Actions.GetForegroundWindow();
            if (hwnd != target)
            {
                if (target != IntPtr.Zero && (motion.Active || motion.Pressed || motion.Pending || transient != null || rotor != null))
                {
                    Dismiss(); motion = new();
                }
                processName = Catalog.Foreground(hwnd);
                target = hwnd;
            }
            bool pressed = motion.Pressed;
            var bindings = Current;
            if (rotor != null) bindings = new Bindings { Turn = rotor.Id, Tap = rotor.Id, Twice = rotor.Dial is { Twice: not Keys.None } ? rotor.Id : null };
            var command = motion.Feed(s, Radio.Time, cfg, volume != null, bindings);
            if (!pressed && motion.Pressed) { original = hwnd; PulseTray(Pulse.Press); }
            if (pressed && !motion.Pressed)
            {
                if (motion.Pending) PulseTray(Pulse.Single);
                if (Visible) reading.Text = $"Last click impact   {motion.Impact:0.00} g";
            }
            if (command is Command.Direct or Command.Alternate)
            {
                if (rotor == null) original = hwnd;
                if (directVolume == false && transient == null && rotor == null) wheelItems = cfg.Wheel(bindings);
                Direct(rotor ?? cfg.Action(command == Command.Direct ? bindings.Turn : bindings.Held)); return;
            }
            if (motion.Travel != 0) PulseTray(Pulse.Turn, motion.Travel);
            if (volume != null && !directVolume && motion.Travel != 0) { Adjust(motion.Travel); return; }
            switch (command)
            {
                case Command.Open:
                    ClearMode(); PulseTray(Pulse.Hold);
                    original = hwnd; selected = 0; wheelItems = cfg.Wheel(Current); overlay.Draw(wheelItems, 0); break;
                case Command.Move:
                    if (minutes != 0) { minutes = Math.Clamp(minutes + 5 * motion.Steps, 5, 120); overlay.FocusDial(minutes); return; }
                    int n = wheelItems.Count; selected = ((selected + motion.Steps) % n + n) % n;
                    overlay.Draw(wheelItems, selected); break;
                case Command.Close: PulseTray(volume != null ? Pulse.Done : Pulse.Cancel); Dismiss(); break;
                case Command.Select:
                    PulseTray(Pulse.Single);
                    if (volume != null) Dismiss();
                    else if (minutes != 0)
                    {
                        deadline = DateTime.UtcNow.AddMinutes(minutes);
                        Notice($"Focus · {minutes} min"); countdown.Start(); minutes = 0;
                    }
                    else if (sessions != null)
                    {
                        var agent = sessions[selected];
                        Dismiss();
                        if (agent.Source == "antigravity") { Clipboard.SetText(agent.Destination!); Notice("Resume command copied"); }
                        else Actions.Open(agent.Destination!);
                    }
                    else Run(wheelItems[selected]);
                    break;
                case Command.Single:
                case Command.Double:
                case Command.Strong:
                    PulseTray(command == Command.Single ? Pulse.Single : command == Command.Double ? Pulse.Double : Pulse.Strong);
                    var item = rotor ?? cfg.Action(command == Command.Single ? bindings.Tap : command == Command.Double ? bindings.Twice : bindings.Strong);
                    if (item?.Dial is Dial keys)
                    {
                        var combination = command == Command.Double ? keys.Twice : keys.Tap;
                        if (combination != Keys.None && TargetOK()) { Actions.KeysDownUp(combination); Notice(item.Name); if (rotor != null) expires = Radio.Time + keys.Timeout; }
                        else if (rotor != null) Dismiss();
                    }
                    else if (rotor != null) { var tracks = rotor.Kind == Kind.Tracks; Dismiss(); if (tracks) Actions.KeysDownUp(Keys.MediaPlayPause); }
                    else if (item != null) Run(item);
                    break;
            }
            if (volume == null && minutes == 0 && motion.Active && motion.Travel != 0)
                overlay.UpdatePointer((selected % 8 + motion.Fraction) / Motion.VisibleItems(wheelItems.Count, selected));
        }
        catch { Dismiss(); Notice("Action unavailable. Check your settings."); }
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
    void Run(Entry item)
    {
        Dismiss();
        if (item.Kind == Kind.Volume) { BeginVolume(item, false); return; }
        if (item.Kind == Kind.Focus)
        {
            if (countdown.Enabled) { StopTimer(); Notice("Timer stopped"); return; }
            minutes = 25; motion.Start(Radio.Time); overlay.FocusDial(minutes); return;
        }
        if (item.Kind == Kind.Agents) { Agents(); return; }
        if (item.Kind == Kind.Sequence) { Sequence(item); return; }
        if (item.Rotary) { motion.ArmDial(Radio.Time); rotor = item; expires = Radio.Time + (item.Dial?.Timeout ?? 4); Notice("Turn · " + item.Name); return; }
        if (item.Kind is Kind.Keystroke or Kind.Dictate && !TargetOK())
        {
            Notice("Switch to the target app and try again"); return;
        }
        Notice(Actions.Run(item));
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
