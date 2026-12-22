using System.Text.Json;
using System.Diagnostics;

namespace Triki;

internal sealed partial class Dashboard
{
    readonly ComboBox profiles = Dropdown(), tap = Dropdown(), turn = Dropdown(), held = Dropdown();
    readonly CheckedListBox pins = new() { Width = 440, Height = 130, CheckOnClick = true, BackColor = Overlay.Ink, ForeColor = Color.White };
    readonly System.Windows.Forms.Timer countdown = new() { Interval = 1000 };
    readonly Label focusTime = Caption("");
    DateTime deadline;
    int minutes;
    int generation;
    double sum, lastTurn = -1, expires;
    IntPtr target;
    string processName = "";
    Entry? transient, rotor;
    bool directVolume;
    List<Entry> wheelItems = [];
    List<AgentRow>? sessions;
    readonly TrayFeedback feedback;
    Bindings Current => cfg.For(processName);
    string EditingId => profiles.SelectedItem as string ?? Catalog.Global;
    Bindings Editing => cfg.For(EditingId);

    void StudioPages(FlowLayoutPanel page, FlowLayoutPanel gallery, FlowLayoutPanel gestures)
    {
        profiles.Items.Add(Catalog.Global);
        profiles.Items.AddRange(cfg.Profiles.Keys.ToArray());
        profiles.SelectedIndex = 0;
        profiles.SelectedIndexChanged += (_, _) => RefreshAssignments();
        page.Controls.Add(Row(profiles, Button("Add app", () =>
        {
            using var dlg = new OpenFileDialog { Filter = "Applications|*.exe" };
            if (dlg.ShowDialog(this) != DialogResult.OK) return;
            var id = Path.GetFileName(dlg.FileName).ToLowerInvariant();
            if (cfg.Profiles.TryAdd(id, cfg.Everywhere with { })) profiles.Items.Add(id);
            profiles.SelectedItem = id; Changed();
        }), Button("Remove", () =>
        {
            if (EditingId == Catalog.Global) return;
            var old = EditingId;
            profiles.SelectedIndex = 0; profiles.Items.Remove(old); cfg.Profiles.Remove(old); Changed();
        })));
        page.Controls.Add(Row(Caption("Turn"), turn));
        page.Controls.Add(Row(Caption("Press + turn"), held));
        page.Controls.Add(Row(Caption("Click"), tap));
        page.Controls.Add(Caption("Use Gestures for double and strong click. Check menu actions\nbelow or leave all unchecked for the full wheel."));
        page.Controls.Add(pins);
        page.Controls.Add(Row(Button("Import", () => Share(true)), Button("Export", () => Share(false))));
        pins.ItemCheck += (_, e) =>
        {
            if (updating) return;
            var id = cfg.Items[e.Index].Id;
            Editing.Wheel = e.NewValue == CheckState.Checked ? Editing.Wheel.Append(id).ToArray() : Editing.Wheel.Where(v => v != id).ToArray();
            Changed();
        };
        foreach (var ctrl in new[] { turn, held, tap, quick, strong })
        {
            ctrl.SelectedIndexChanged += (_, _) =>
            {
                if (updating) return;
                Guid? id = (ctrl.SelectedItem as Entry)?.Id;
                if (ctrl == turn) Editing.Turn = id;
                if (ctrl == held) Editing.Held = id;
                if (ctrl == tap) Editing.Tap = id;
                if (ctrl == quick) Editing.Twice = id;
                if (ctrl == strong) Editing.Strong = id;
                Changed();
            };
        }
        gestures.Controls.Add(Toggle("Animate tray icon", cfg.Animate, x => { cfg.Animate = x; feedback.Stop(); }));
        gestures.Controls.Add(focusTime);
        gallery.Controls.Add(Caption("Apply to the selected profile in Profiles. Press + turn stays unchanged."));
        foreach (var preset in Catalog.Gallery())
        {
            var keys = preset.Dial!;
            gallery.Controls.Add(Row(Button(preset.Name, () =>
            {
                var action = cfg.Items.Find(a => a.Dial == keys) ?? preset;
                if (!cfg.Items.Contains(action)) cfg.Items.Add(action);
                Editing.Turn = action.Id;
                Editing.Tap = keys.Tap == Keys.None ? null : action.Id;
                Editing.Twice = keys.Twice == Keys.None ? null : action.Id;
                RefreshList(cfg.Items.IndexOf(action)); Changed();
                ((TabControl)page.Parent!.Parent!).SelectedTab = (TabPage)page.Parent;
            }), Caption($"{keys.Left} / {keys.Right} · {keys.Tap}")));
        }
        countdown.Tick += (_, _) =>
        {
            var remaining = deadline - DateTime.UtcNow;
            if (remaining.TotalSeconds <= 0) { StopTimer(); if (!motion.Active) Notice("Time for a break"); PulseTray(Pulse.Done); }
            else focusTime.Text = $"Focus   {(int)remaining.TotalMinutes}:{remaining.Seconds:00}";
        };
    }

    void RefreshAssignments()
    {
        updating = true;
        foreach (var box in new[] { quick, strong, turn, held, tap })
        {
            var id = box == quick ? Editing.Twice : box == strong ? Editing.Strong : box == turn ? Editing.Turn : box == held ? Editing.Held : Editing.Tap;
            var rows = cfg.Items.Where(x => box != turn && box != held || x.Rotary).ToList();
            box.Items.Clear(); box.Items.Add("Off"); box.Items.AddRange(rows.ToArray());
            box.SelectedIndex = 1 + rows.FindIndex(x => x.Id == id);
        }
        pins.Items.Clear();
        foreach (var row in cfg.Items) pins.Items.Add(row, Editing.Wheel.Contains(row.Id));
        updating = false;
    }

    void Share(bool import)
    {
        try
        {
            using FileDialog dialog = import ? new OpenFileDialog() : new SaveFileDialog { FileName = EditingId + ".triki.json" };
            dialog.Filter = "Triki profile|*.json";
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            if (!import) { File.WriteAllText(dialog.FileName, JsonSerializer.Serialize(PresetFile.Export(cfg, Editing))); return; }
            if (new FileInfo(dialog.FileName).Length > 65536) throw new IOException();
            var pack = JsonSerializer.Deserialize<PresetFile>(File.ReadAllText(dialog.FileName))!.Checked();
            var names = string.Join("\n", pack.Actions.Select(x => x.Kind + " " + x.Dial));
            if (MessageBox.Show(this, $"Replace bindings for {EditingId}? Import only trusted files.\n{names}", "Import profile", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            var settings = pack.Import(cfg);
            if (EditingId == Catalog.Global) cfg.Everywhere = settings; else cfg.Profiles[EditingId] = settings;
            RefreshList(0); Changed();
        }
        catch { MessageBox.Show(this, "Choose a valid profile with built-in actions or dials only."); }
    }
    void PulseTray(Pulse pulse, double delta = 0) { if (cfg.Animate && radio.Live) feedback.Show(pulse, delta); }
    void Notice(string text) => overlay.Draw(cfg.Items, 0, message: text);
    void StopTimer() { countdown.Stop(); focusTime.Text = ""; }
    void BeginVolume(Entry item, bool direct)
    {
        var output = Actions.ReadVolume();
        outputId = output.Id;
        volume = new(output.Initial, Motion.VisibleItems(wheelItems.Count, Math.Max(0, wheelItems.IndexOf(item))), cfg.Step);
        directVolume = direct;
        if (!direct) motion.Start(Radio.Time);
        overlay.Draw(cfg.Items, 0, volume.Level);
        overlay.UpdatePointer(volume.Position, volume.Level);
    }
    void Adjust(double d)
    {
        if (volume == null) return;
        int previous = volume.Level;
        volume.Turn(d);
        overlay.UpdatePointer(volume.Position, volume.Level);
        if (previous != volume.Level) ApplyVolume(volume, outputId, volume.Level);
    }
    void Direct(Entry? action)
    {
        double d = motion.Travel, now = Radio.Time;
        PulseTray(Pulse.Turn, d);
        if (action == null || !action.Rotary) return;
        if (now - lastTurn > .42 || action.Id != transient?.Id) sum = 0;
        transient = action; lastTurn = now;
        if (action.Kind == Kind.Volume)
        {
            if (!directVolume) BeginVolume(action, true);
            Adjust(d); expires = now + cfg.Timeout; return;
        }
        volume = null; directVolume = false;
        expires = now + (rotor?.Dial?.Timeout ?? (rotor == null ? 1 : 4));
        sum += d * (action.Dial?.Speed ?? 1);
        if (Math.Abs(sum) < .68) return;
        int direction = (int)Math.Round(sum);
        sum -= direction;
        if (!TargetOK()) return;
        for (int i = 0; i < Math.Min(3, Math.Abs(direction)); i++)
        {
            if (action.Kind == Kind.Scroll) Actions.Scroll(Math.Sign(direction));
            else if (action.Kind == Kind.Tracks) Actions.KeysDownUp(direction > 0 ? Keys.MediaNextTrack : Keys.MediaPreviousTrack);
            else if (action.Dial is Dial keys) Actions.KeysDownUp(direction > 0 ? keys.Right : keys.Left);
        }
        Notice((direction > 0 ? "↻  " : "↺  ") + action.Name);
    }
    bool TargetOK() => original == Actions.GetForegroundWindow() && original != Handle && original != IntPtr.Zero;
    async void Agents()
    {
        int id = generation;
        Notice("Reading Agent Sessions…");
        try
        {
            var data = await AgentRow.Load();
            if (IsDisposed || generation != id || locked) return;
            if (data.Count == 0) { Notice("No local sessions"); return; }
            sessions = data;
            wheelItems = data.Select(x => new Entry(x.Project, Kind.Agents, x.State + " · " + x.Title)).ToList();
            selected = 0; motion.Start(Radio.Time); overlay.Draw(wheelItems, 0);
        }
        catch { if (generation == id && !IsDisposed) Notice("Start Agent Sessions on this computer"); }
    }
    async void Sequence(Entry entry)
    {
        int id = generation;
        try
        {
            foreach (var step in entry.Steps ?? [])
            {
                if (id != generation || locked || IsDisposed) return;
                if (cfg.Action(step) is not { SequenceSafe: true } item || item.Kind == Kind.Keystroke && !TargetOK()) throw new IOException();
                Actions.Run(item);
                await Task.Delay(280);
            }
            if (id == generation && !IsDisposed) Notice("Sequence complete");
        }
        catch { if (!IsDisposed) Notice("Sequence stopped. Check actions and focus."); }
    }
}
