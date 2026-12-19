using static Triki.Dashboard;

namespace Triki;

internal sealed class Editor : Form
{
    internal Entry Result { get; private set; }
    public Editor(Entry entry)
    {
        Result = entry;
        Text = "Triki Dial - Wheel action";
        BackColor = Overlay.Panel; ForeColor = Color.White; Font = new Font("Segoe UI", 10);
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(496, 380); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = false;
        var body = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(20), FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true };
        Controls.Add(body);
        var name = new TextBox { Width = 430, Text = entry.Name, PlaceholderText = "Name shown on the wheel" };
        var type = new ComboBox { Width = 240, DropDownStyle = ComboBoxStyle.DropDownList };
        type.Items.AddRange(Enum.GetValues<Kind>().Cast<object>().ToArray());
        type.SelectedItem = entry.Kind;
        var icon = new ComboBox { Width = 240, DropDownStyle = ComboBoxStyle.DropDownList };
        icon.Items.AddRange(["Automatic", "Star", "Home", "Music", "Camera", "Folder", "Web", "Clock"]);
        icon.SelectedItem = entry.Icon;
        var target = new TextBox { Width = 300, Text = entry.Target, ReadOnly = true, PlaceholderText = "Choose a Windows shortcut (.lnk)" };
        var file = Dashboard.Button("Choose...", () =>
        {
            using var dialog = new OpenFileDialog
            {
                Title = "Choose a Windows shortcut",
                Filter = "Shortcuts|*.lnk",
                DereferenceLinks = false,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.Programs)
            };
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            if (target.Text == "" || name.Text == Path.GetFileNameWithoutExtension(target.Text)) name.Text = Path.GetFileNameWithoutExtension(dialog.FileName);
            target.Text = dialog.FileName;
        });
        var choose = Row(target, file);
        choose.Visible = entry.Kind == Kind.Shortcut;
        type.SelectedIndexChanged += (_, _) =>
        {
            var k = (Kind)type.SelectedItem!;
            choose.Visible = k == Kind.Shortcut;
            name.Text = k == entry.Kind ? entry.Name : k switch { Kind.PlayPause => "Play/Pause", Kind.Next => "Next track", Kind.Shortcut => Path.GetFileNameWithoutExtension(target.Text), _ => k.ToString() };
        };
        var save = Dashboard.Button("Save action", () =>
        {
            var k = (Kind)type.SelectedItem!;
            if (string.IsNullOrWhiteSpace(name.Text) || k == Kind.Shortcut && !Actions.IsShortcut(target.Text))
            {
                MessageBox.Show("Enter a name and a valid shortcut."); return;
            }
            Result = entry with { Name = name.Text.Trim(), Kind = k, Target = k == Kind.Shortcut ? target.Text : "", Icon = (string?)icon.SelectedItem ?? "Automatic" };
            DialogResult = DialogResult.OK;
        });
        body.Controls.AddRange([Caption("Action"), type, choose, Caption("Wheel label"), name, Caption("Icon"), icon, Row(save, Dashboard.Button("Cancel", () => Close()))]);
    }
}
