using static Triki.Dashboard;

namespace Triki;

internal sealed class Editor : Form
{
    internal Entry Result { get; private set; }
    public Editor(Entry entry)
    {
        Result = entry;
        Text = "Triki Dial - Wheel action"; BackColor = Overlay.Panel; ForeColor = Color.White; Font = new Font("Segoe UI", 10); StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(496, 340); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = false;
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
        void Sync()
        {
            var k = (Kind)type.SelectedItem!;
            file.Visible = k == Kind.File;
            target.Visible = k is Kind.Website or Kind.File or Kind.Keystroke;
            target.ReadOnly = k == Kind.Keystroke;
            target.Text = k == Kind.Keystroke ? (chord == Keys.None ? "" : new KeysConverter().ConvertToString(chord)) : entry.Kind == k ? entry.Target : "";
            if (name.Text is "" or "Volume" or "Play/Pause") name.Text = k == Kind.Volume ? "Volume" : k == Kind.PlayPause ? "Play/Pause" : "";
            caption.Text = k switch { Kind.File => "Choose a file or enter a folder path", Kind.Keystroke => "Focus the field and press your shortcut", Kind.Website => "Website address including https://", Kind.Volume => "Turn to adjust the active output", _ => "Toggle system media playback" };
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
            Result = entry with { Name = name.Text.Trim(), Kind = k, Target = k is Kind.File or Kind.Website ? value : "", Chord = k == Kind.Keystroke ? chord : Keys.None };
            DialogResult = DialogResult.OK;
        });
        body.Controls.AddRange([Caption("Action"), type, Caption("Display name"), name, caption, Row(target, file), Row(save, Dashboard.Button("Cancel", () => Close()))]);
        Sync();
    }
}
