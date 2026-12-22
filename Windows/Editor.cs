using static Triki.Dashboard;

namespace Triki;

internal sealed class Editor : Form
{
    internal Entry Result { get; private set; }
    public Editor(Entry entry, List<Entry>? items = null)
    {
        Result = entry;
        Text = "Triki Dial - Wheel action"; BackColor = Overlay.Panel; ForeColor = Color.White; Font = new Font("Segoe UI", 10); StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(496, 540); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = false;
        var body = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(20), FlowDirection = FlowDirection.TopDown, WrapContents = false };
        Controls.Add(body);
        var name = new TextBox { Width = 440, Text = entry.Name, PlaceholderText = "Name shown on the wheel" };
        var type = new ComboBox { Width = 240, DropDownStyle = ComboBoxStyle.DropDownList };
        type.Items.AddRange(Enum.GetValues<Kind>().Cast<object>().ToArray());
        type.SelectedItem = entry.Kind;
        var target = new TextBox { Width = 310, Text = entry.Target };
        var file = Dashboard.Button("Choose...", () =>
        {
            using var dialog = new OpenFileDialog { Title = "Choose an app or file" };
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            target.Text = dialog.FileName;
            if (name.Text.Length == 0) name.Text = Path.GetFileNameWithoutExtension(dialog.FileName);
        });
        var caption = Caption("");
        var chord = entry.Chord;
        var dials = new FlowLayoutPanel { Width = 450, Height = 240, AutoScroll = true, FlowDirection = FlowDirection.TopDown, WrapContents = false };
        var dial = entry.Dial ?? new Dial(Keys.None, Keys.None);
        var slots = new[] { dial.Left, dial.Right, dial.Tap, dial.Twice };
        string[] labels = ["Left", "Right", "Click", "Double click"];
        for (int i = 0; i < 4; i++)
        {
            int index = i;
            var input = new TextBox { ReadOnly = true, Width = 230, Text = slots[index] == Keys.None ? "" : slots[index].ToString(), PlaceholderText = i < 2 ? "Press keys" : "Optional" };
            input.KeyDown += (_, e) =>
            {
                e.SuppressKeyPress = true;
                if (e.KeyCode is Keys.Menu or Keys.ControlKey or Keys.ShiftKey or Keys.LWin or Keys.RWin) return;
                slots[index] = e.KeyData;
                input.Text = e.KeyData.ToString();
            };
            var title = Caption(labels[i]); title.AutoSize = false; title.Width = 100; title.Height = 32;
            dials.Controls.Add(Row(title, input, Dashboard.Button("Clear", () => { input.Clear(); slots[index] = Keys.None; })));
        }
        var speed = new NumericUpDown { Minimum = .5M, Maximum = 3, Increment = .25M, DecimalPlaces = 2, Value = (decimal)dial.Speed, Width = 70 };
        var delay = new NumericUpDown { Minimum = 2, Maximum = 20, Value = dial.Timeout, Width = 70 };
        dials.Controls.Add(Row(Caption("Sensitivity"), speed, Caption("Timeout (s)"), delay));
        var sequence = new FlowLayoutPanel { Width = 445, Height = 200, FlowDirection = FlowDirection.TopDown };
        var options = new ComboBox { Width = 250, DropDownStyle = ComboBoxStyle.DropDownList };
        var steps = new ListBox { Width = 430, Height = 140 };
        options.Items.AddRange((items ?? []).Where(x => x.SequenceSafe && x.Id != entry.Id).ToArray());
        if (options.Items.Count > 0) options.SelectedIndex = 0;
        foreach (var id in entry.Steps ?? []) if (items?.Find(a => a.Id == id) is Entry step) steps.Items.Add(step);
        sequence.Controls.Add(Row(options, Dashboard.Button("Add", () => { if (steps.Items.Count < 12 && options.SelectedItem != null) steps.Items.Add(options.SelectedItem); }),
            Dashboard.Button("Remove", () => { if (steps.SelectedIndex >= 0) steps.Items.RemoveAt(steps.SelectedIndex); })));
        sequence.Controls.Add(steps);
        void Sync()
        {
            var k = (Kind)type.SelectedItem!;
            dials.Visible = k == Kind.Dial; sequence.Visible = k == Kind.Sequence;
            file.Visible = k == Kind.File;
            target.Visible = k is Kind.Website or Kind.File or Kind.Keystroke;
            target.ReadOnly = k == Kind.Keystroke;
            target.Text = k == Kind.Keystroke ? (chord == Keys.None ? "" : new KeysConverter().ConvertToString(chord)) : entry.Kind == k ? entry.Target : "";
            if (name.Text is "" or "Volume" or "Play/Pause") name.Text = k == Kind.Volume ? "Volume" : k == Kind.PlayPause ? "Play/Pause" : "";
            caption.Text = k switch { Kind.File => "Choose a file or enter a folder path", Kind.Keystroke => "Focus the field and press your shortcut", Kind.Website => "Website address including https://", Kind.Volume => "Turn to adjust the active output", Kind.Dial => "Select a field and press your shortcut", Kind.Dictate => "Start Windows voice typing (Win + H)", Kind.Agents => "Browse the local Agent Sessions service", Kind.Sequence => "Run up to 12 existing actions in order", Kind.Focus => "Turn to choose minutes, then click to start", _ => k.ToString() };
        }
        type.SelectedIndexChanged += (_, _) => Sync();
        target.KeyDown += (_, e) =>
        {
            if (!target.ReadOnly) return;
            e.SuppressKeyPress = true;
            if (e.KeyCode is Keys.Menu or Keys.ControlKey or Keys.ShiftKey or Keys.LWin or Keys.RWin) return;
            chord = e.KeyData; target.Text = new KeysConverter().ConvertToString(chord);
        };
        var save = Dashboard.Button("Save action", () =>
        {
            var k = (Kind)type.SelectedItem!;
            string value = target.Text.Trim();
            if (string.IsNullOrWhiteSpace(name.Text) || k == Kind.Keystroke && chord == Keys.None ||
                k == Kind.Website && !Actions.Web(value) || k == Kind.File && !File.Exists(value) && !Directory.Exists(value))
            {
                MessageBox.Show("Enter a name and a valid target."); return;
            }
            Dial? input = k == Kind.Dial ? new(slots[0], slots[1], slots[2], slots[3], (double)speed.Value, (int)delay.Value) : null;
            if (input?.Valid == false || k == Kind.Sequence && steps.Items.Count == 0) { MessageBox.Show("Add both turn shortcuts or select sequence steps."); return; }
            Result = entry with { Dial = input, Steps = k == Kind.Sequence ? steps.Items.Cast<Entry>().Select(a => a.Id).ToArray() : null, Name = name.Text.Trim(), Kind = k, Target = k is Kind.File or Kind.Website ? value : "", Chord = k == Kind.Keystroke ? chord : Keys.None };
            DialogResult = DialogResult.OK;
        });
        body.Controls.AddRange([Caption("Action"), type, Caption("Display name"), name, caption, Row(target, file), dials, sequence, Row(save, Dashboard.Button("Cancel", () => Close()))]);
        Sync();
    }
}
