using System;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace HiveStudio;

internal sealed partial class EditorWindow
{
    private readonly RecentProjects recent;
    private readonly Stopwatch newWindowTimer = new();
    private bool opening;

    private void InstallMenus()
    {
        var menu = new MenuStrip { AccessibleName = "Hive Studio menu", RenderMode = ToolStripRenderMode.System };
        var file = new ToolStripMenuItem("&File");
        file.DropDownItems.Add(new ToolStripMenuItem("New &Window", null, (_, _) => NewWindow())
            { ShortcutKeyDisplayString = "Ctrl+N" });
        file.DropDownItems.Add(new ToolStripMenuItem("&Open Project…", null, (_, _) => Browse())
            { ShortcutKeyDisplayString = "Ctrl+O" });
        var history = new ToolStripMenuItem("Open &Recent");
        file.DropDownItems.Add(history);
        file.DropDownOpening += (_, _) => PopulateRecent(history);
        file.DropDownItems.Add(new ToolStripSeparator());
        file.DropDownItems.Add(new ToolStripMenuItem("&Save", null, (_, _) => InvokeCommand("#save"))
            { ShortcutKeyDisplayString = "Ctrl+S" });
        file.DropDownItems.Add(new ToolStripMenuItem("Save &As…", null, (_, _) => InvokeCommand("#save-as"))
            { ShortcutKeyDisplayString = "Ctrl+Shift+S" });
        file.DropDownItems.Add(new ToolStripSeparator());
        file.DropDownItems.Add(new ToolStripMenuItem("&Close Window", null, (_, _) => Close())
            { ShortcutKeyDisplayString = "Alt+F4" });

        var help = new ToolStripMenuItem("&Help");
        help.DropDownItems.Add(new ToolStripMenuItem("&Quick Guide", null, (_, _) => InvokeCommand("[data-help]"))
            { ShortcutKeyDisplayString = "F1" });
        help.DropDownItems.Add("&About Hive Studio", null, (_, _) =>
            MessageBox.Show(this, AppName + " " + typeof(EditorWindow).Assembly.GetName().Version.ToString(3) +
                "\nWindows preview\n\nYour projects and recovery files stay on this PC.", AppName));
        menu.Items.AddRange(new ToolStripItem[] { file, help });
        MainMenuStrip = menu;
        Controls.Add(menu);
        view.KeyDown += OnAccelerator;
        view.Focus();
    }

    private void PopulateRecent(ToolStripMenuItem menu)
    {
        while (menu.DropDownItems.Count != 0)
        {
            var old = menu.DropDownItems[0];
            menu.DropDownItems.RemoveAt(0);
            old.Dispose();
        }
        var files = recent.Read();
        menu.Enabled = files.Count > 0;
        foreach (var path in files)
        {
            var title = Path.GetFileName(path).Replace("&", "&&");
            var entry = new ToolStripMenuItem(title, null, (_, _) => OpenProject(path)) { ToolTipText = path };
            menu.DropDownItems.Add(entry);
        }
        menu.DropDownItems.Add(new ToolStripSeparator());
        menu.DropDownItems.Add("&Clear Hive Recent Projects", null, (_, _) => recent.Clear());
    }

    private void OnAccelerator(object sender, KeyEventArgs e)
    {
        Action command = e.KeyData switch
        {
            Keys.Control | Keys.O => Browse,
            Keys.Control | Keys.N => NewWindow,
            Keys.F1 => () => InvokeCommand("[data-help]"),
            _ => null
        };
        if (command == null) return;
        // WebView2 waits synchronously for the handler. Consume the key once
        // and return before invoking any modal dialog or another WebView API.
        e.Handled = e.SuppressKeyPress = true;
        BeginInvoke(command);
    }

    private async void InvokeCommand(string selector)
    {
        try
        {
            if (IsDisposed || view.CoreWebView2?.Source != StudioResources.Home) return;
            // Only fixed selectors from the menu above are sent to the page.
            await view.CoreWebView2.ExecuteScriptAsync(
                "if (!document.querySelector('dialog[open]')) document.querySelector('" + selector + "')?.click()");
        }
        catch (Exception ex) { ShellError(ex); }
    }

    private void NewWindow()
    {
        try
        {
            if (IsDisposed || check != null || newWindowTimer.IsRunning && newWindowTimer.ElapsedMilliseconds < 1000)
                return;
            newWindowTimer.Restart();
            using var process = Process.Start(new ProcessStartInfo(Application.ExecutablePath) { UseShellExecute = false });
        }
        catch (Exception ex) { ShellError(ex); }
    }

    private void Browse()
    {
        if (IsDisposed || opening || pendingSaves > 0 || check != null) return;
        using var picker = new OpenFileDialog
        {
            Title = "Open Hive project",
            Filter = "Hive projects|*.hive;*.hivepack",
            RestoreDirectory = true,
            CheckFileExists = true
        };
        if (picker.ShowDialog(this) == DialogResult.OK) OpenProject(picker.FileName);
    }

    private async void OpenProject(string path)
    {
        if (IsDisposed || opening || pendingSaves > 0) return;
        opening = true;
        try { await OpenProjectAsync(path); }
        catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
        {
            // A stale Jump List item must not block startup or replace a draft.
            if (!IsDisposed) Text = AppName + " — Project not found. Use File → Open Project.";
        }
        catch (Exception ex) { ShellError(ex); }
        finally { opening = false; }
    }

    private async Task<bool> OpenProjectAsync(string path)
    {
        var project = await Task.Run(() => new ProjectOpen(path));
        if (IsDisposed || closing) return false;
        var document = await project.Send(view.CoreWebView2);
        if (document == null || IsDisposed || closing) return false;
        // A save that started while the acknowledgement was in flight owns
        // its own target, including an explicit Save As.
        if (activeProjectSave == null && currentProject?.DocumentId != document)
            currentProject = project.SaveTarget(document);
        Text = $"{AppName} — {Path.GetFileName(project.SourcePath)}";
        if (check == null) recent.Remember(project.SourcePath);
        return true;
    }

    private void ShellError(Exception ex)
    {
        if (!IsDisposed && !closing)
            MessageBox.Show(this, ex.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
    }
}
