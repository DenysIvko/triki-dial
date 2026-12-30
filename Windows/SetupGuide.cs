namespace Triki;

// The preview shares the live dial's renderer. Only controller samples can
// advance practice, and no command ever passes through to the action runner.
internal sealed class SetupGuide : TableLayoutPanel
{
    internal enum Stage { Ready, Opened, Turned, Cancelled, Missed, Selected }
    internal Stage Step { get; private set; }
    internal int Index { get; private set; }
    internal bool Complete => Step == Stage.Selected;
    internal bool NeedsRelease { get; private set; }

    readonly Config cfg;
    readonly Label progress = new(), title = new(), status = new(), instruction = new(), hint = new();
    readonly Panel dial = new();
    readonly Button primary, secondary;
    bool live, release, holding;
    string guidance = "";
    double fraction;

    internal SetupGuide(Config config, Action connect, Action restart, Action finish)
    {
        cfg = config;
        Dock = DockStyle.Fill;
        Visible = false;
        AutoScroll = true;
        Padding = new Padding(24, 14, 24, 14);
        ColumnCount = 1;
        ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        void AddRow(Control control, bool fill = false)
        {
            RowStyles.Add(fill ? new RowStyle(SizeType.Percent, 100) : new RowStyle(SizeType.AutoSize));
            control.Dock = DockStyle.Fill;
            control.Margin = new Padding(0, 4, 0, 4);
            if (control is Label label)
            {
                label.AutoSize = true;
                label.UseMnemonic = false;
            }
            Controls.Add(control, 0, RowStyles.Count - 1);
        }
        progress.ForeColor = status.ForeColor = Overlay.Lilac;
        progress.Font = new Font("Segoe UI", 10, FontStyle.Bold);
        title.Font = new Font("Segoe UI", 19, FontStyle.Bold);
        status.BackColor = Overlay.Panel;
        status.Padding = new Padding(12, 7, 12, 7);
        instruction.Font = new Font("Segoe UI", 11, FontStyle.Bold);
        hint.ForeColor = Color.Gainsboro;
        dial.AccessibleRole = AccessibleRole.Graphic;
        dial.MinimumSize = new Size(180, 180);
        dial.Paint += (_, e) =>
        {
            int size = Math.Min(dial.Width, dial.Height);
            var g = e.Graphics;
            g.TranslateTransform((dial.Width - size) / 2f, (dial.Height - size) / 2f);
            g.ScaleTransform(size / 494f, size / 494f);
            double pointer = (Index % 8 + fraction) / Motion.VisibleItems(cfg.Items.Count, Index);
            Overlay.PaintDial(g, cfg.Items, Index, pointer, guidance: guidance);
        };
        primary = Dashboard.Button("", () => { if (Complete) finish(); else if (live) restart(); else connect(); });
        primary.BackColor = Overlay.Lilac;
        primary.ForeColor = Overlay.Ink;
        secondary = Dashboard.Button("", () => { if (Complete) restart(); else finish(); });
        AddRow(progress);
        AddRow(title);
        AddRow(status);
        AddRow(dial, true);
        AddRow(instruction);
        AddRow(hint);
        AddRow(Dashboard.Row(primary, secondary));
    }

    internal void FocusPrimary() => primary.Focus();

    internal void Reset(string message, bool connected, bool paused)
    {
        live = connected;
        Step = Stage.Ready;
        Index = 0;
        fraction = 0;
        release = holding = NeedsRelease = false;
        status.Text = live ? "Connected  ·  Motion received  ·  Actions paused" : message;
        if (live)
        {
            Practice(paused);
            return;
        }

        bool first = message == "Bluetooth not started";
        progress.Text = "TRIKI DIAL    /    1 OF 3    /    CONNECT";
        title.Text = "Set up your Żabka Triki";
        primary.Text = first ? "&Connect" : "&Retry connection";
        secondary.Text = "&Skip to Wheel";
        guidance = "Preview";
        instruction.Text = message switch
        {
            "Bluetooth not started" => "Use the center button and turns to adjust volume, open apps and run shortcuts. Turn Bluetooth on, choose Connect and allow access if asked.",
            "Connecting to Triki" => "Triki found. Keep it nearby while Windows connects.",
            "Waiting for motion data" => "Bluetooth link open. Waiting for controller input before practice.",
            "Bluetooth access denied" => "Check Bluetooth in Windows Settings. Retry and allow access if asked. If a policy blocks access, contact your administrator.",
            "Disconnected" => "Choose Retry connection to start looking for Triki.",
            _ when message.StartsWith("Resting") => "Triki is resting to save power. Retry to resume now.",
            _ when message.Contains("Bluetooth") => "Check that your PC supports Bluetooth Low Energy. Turn Bluetooth on in Windows Settings, then retry.",
            _ when cfg.Address != 0 => "Looking for your saved controller. To switch, skip to Wheel and choose Device and app → Forget → Reconnect.",
            _ => "Searching nearby. Practice starts automatically when Triki sends motion data. If it stays here, retry the connection."
        };
        hint.Text = "Close Żappka and any other app using Triki. Keep it nearby and press the center once to wake it. No manual pairing needed.\nNo controller? Skip and come back via Wheel → Setup guide.";
        UpdateDial();
    }

    internal void RequireRelease(bool value)
    {
        if (NeedsRelease == value) return;
        NeedsRelease = value;
        Practice(false);
    }

    internal void Observe(Command command, Motion motion)
    {
        bool wasHolding = holding;
        holding = motion.HoldingToOpen;
        bool released = release && !motion.Pressed;
        if (released) release = false;
        fraction = motion.Fraction;
        switch (command)
        {
            case Command.Open:
                Index = 0; release = motion.Pressed; Step = Stage.Opened; break;
            case Command.Move when Step is Stage.Opened or Stage.Turned:
                int count = cfg.Items.Count;
                Index = ((Index + motion.Steps) % count + count) % count;
                Step = Stage.Turned;
                break;
            case Command.Select when Step is Stage.Opened or Stage.Turned:
                Step = Step == Stage.Turned || cfg.Items.Count == 1 ? Stage.Selected : Stage.Missed;
                fraction = 0;
                break;
            case Command.Close:
                Step = Stage.Cancelled; Index = 0; fraction = 0; break;
            default:
                if (!released && wasHolding == holding)
                {
                    if (motion.Travel != 0) dial.Invalidate();
                    return;
                }
                break;
        }
        Practice(false);
    }

    void UpdateDial()
    {
        dial.AccessibleName = $"Practice wheel, {cfg.Items[Index].Name}. {guidance}";
        dial.Invalidate();
    }

    void Practice(bool paused)
    {
        string hold = $"{cfg.Hold:0.#} s";
        progress.Text = Complete ? "TRIKI DIAL    /    3 OF 3    /    FINISH" : "TRIKI DIAL    /    2 OF 3    /    PRACTICE";
        title.Text = Complete ? "You made a selection" : "Try the wheel";
        primary.Text = Complete ? "&Finish setup" : "Start &over";
        secondary.Text = Complete ? "&Practice again" : "&Skip to Wheel";
        string selected = cfg.Items[Index].Name;
        if (selected.Length > 36) selected = selected[..35] + "…";
        (guidance, instruction.Text) = Step switch
        {
            _ when paused => ("Paused", "Return to this window to start again."),
            _ when NeedsRelease => ("Release now", $"Release the center, then press and hold again for {hold}."),
            _ when holding => ("Keep holding", "Button press received. Keep holding until the wheel opens, then release."),
            _ when release => ("Release now", "The wheel is open. Release the center button and keep Triki flat."),
            Stage.Opened when cfg.Items.Count == 1 => ("Click to select", "Your wheel has one action. Briefly press the center and release."),
            Stage.Opened => ("Turn to choose", "Keep Triki flat and turn until a different action lights up. Then click the center briefly."),
            Stage.Turned => ("Click to select", $"Highlighted {selected}. Stop turning, press the center briefly and release."),
            Stage.Cancelled => ($"Hold for {hold}", $"Wheel closed. Hold the center for {hold}, release and turn Triki flat to try again."),
            Stage.Missed => ($"Hold for {hold}", $"You clicked before turning. Hold the center for {hold}, release, then turn Triki flat."),
            Stage.Selected => ("Selected", $"Selected {selected} in practice. No action ran."),
            _ => ($"Hold for {hold}", $"Hold the center for {hold} until the wheel opens. Release, keep Triki flat and turn to choose an action.")
        };
        if (Complete)
        {
            var volume = cfg.Items.FirstOrDefault(item => item.Kind == Kind.Volume);
            string example = volume == null
                ? $"After Finish, hold for {hold}, release, turn and click to run an action. For keystrokes, switch to the target app first."
                : $"After Finish, hold for {hold}, release and select {volume.Name}. Turn to change volume, then click to exit.";
            hint.Text = example + "\nChoose Wheel → Add action or Edit to customize. Close to keep Triki running. Double-click its tray icon to return.";
        }
        else
        {
            hint.Text = "Only the controller moves this wheel. A short click tests a selection without running it. To cancel, hold again for 1 second or wait 18 seconds without moving.";
        }
        UpdateDial();
    }
}
