using System;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace HiveStudio;

internal sealed partial class EditorWindow : Form
{
    private const string AppName = "Hive Studio";
    private readonly WebView2 view;
    private readonly InstallationCheck check;
    private readonly string profile;
    private readonly string startupProject;
    private int pendingSaves;
    private string activeProjectSave;
    private ProjectFile currentProject;
    private bool closing;
    private bool checkingClose;
    private bool performance;

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        var benchmark = args.Length == 1 && args[0] == "--check-performance";
        var test = benchmark || (args.Length == 1 && args[0] == "--check-installation");
        var window = new EditorWindow(test, !test && args.Length == 1 ? args[0] : null) { performance = benchmark };
        using (window) Application.Run(window);
        window.check?.CleanUp();
        return window.ExitCode;
    }

    private int ExitCode { get; set; }

    private EditorWindow(bool test, string startupProject)
    {
        this.startupProject = startupProject;
        AutoScaleDimensions = new SizeF(96f, 96f);
        AutoScaleMode = AutoScaleMode.Dpi;
        Text = AppName;
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        MinimumSize = new Size(660, 500);
        Size = new Size(1360, 880);
        WindowState = FormWindowState.Maximized;
        BackColor = SystemInformation.HighContrast ? SystemColors.Window : Color.FromArgb(23, 22, 30);
        view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = BackColor };
        Controls.Add(view);

        if (test)
        {
            check = new InstallationCheck();
            profile = Path.Combine(check.Folder, "Profile");
            ExitCode = 1;
        }
        else
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            profile = Path.Combine(local, "Hive Studio", "WebView2");
        }
        recent = new RecentProjects(Path.GetDirectoryName(profile));
        Shown += Start;
    }

    private async void Start(object sender, EventArgs args)
    {
        try
        {
            var environment = await CoreWebView2Environment.CreateAsync(null, profile);
            if (IsDisposed) return;
            await view.EnsureCoreWebView2Async(environment);
            if (IsDisposed) return;
            var core = view.CoreWebView2;
            StudioResources.Install(core);
            core.DownloadStarting += Save;
            core.ProcessFailed += (_, e) =>
            {
                if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited ||
                    e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited)
                    BeginInvoke((Action)(() => Fail("The editor stopped. Reopen Hive Studio to recover your local draft.")));
            };
            core.NavigationCompleted += (_, e) =>
            {
                if (!e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
                    BeginInvoke((Action)(() => Fail("The packaged editor could not load. " + e.WebErrorStatus)));
            };
            core.Navigate(StudioResources.Home);
            await InstallationCheck.WaitForEditor(core);
            if (IsDisposed) return;
            InstallMenus();
            if (check != null)
            {
                if (performance) await PerformanceCheck.Run(core);
                else await check.Run(core, OpenProjectAsync);
                ExitCode = 0;
                Close();
            }
            else if (startupProject != null) OpenProject(startupProject);
        }
        catch (WebView2RuntimeNotFoundException)
        {
            Fail("Install the Microsoft Edge WebView2 Evergreen Runtime and reopen Hive Studio.\n\n" +
                "https://developer.microsoft.com/microsoft-edge/webview2/");
        }
        catch (Exception ex)
        {
            Fail("Hive Studio could not start. " + ex.Message);
        }
    }

    private void Fail(string message)
    {
        if (IsDisposed || closing) return;
        closing = true;
        ExitCode = 1;
        if (check != null) Console.Error.WriteLine(message);
        else MessageBox.Show(this, message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
        Close();
    }

    private async void Save(object sender, CoreWebView2DownloadStartingEventArgs e)
    {
        var download = e.DownloadOperation;
        e.Handled = true;
        var deferral = e.GetDeferral();
        pendingSaves++;
        bool started = false, success = false;
        string token = null, staged = null;
        try
        {
            // Leave WebView2's event callback before starting a modal Windows dialog.
            await Task.Yield();
            if (IsDisposed || closing) return;
            var file = Path.GetFileName(e.ResultFilePath);
            var extension = Path.GetExtension(file).ToLowerInvariant();
            if (!download.Uri.StartsWith("blob:" + StudioResources.Home, StringComparison.Ordinal) ||
                extension is not (".hive" or ".svg" or ".png" or ".webm" or ".mp4" or ".gif"))
                throw new InvalidDataException("Unrecognized export type or source.");

            ProjectFile project = null;
            string destination;
            if (extension == ".hive")
            {
                var name = Path.GetFileNameWithoutExtension(file);
                const string prefix = "hive-save-";
                if (!name.StartsWith(prefix, StringComparison.Ordinal) || !IsIdentifier(name.Substring(prefix.Length)))
                    throw new InvalidDataException("Unrecognized project save request.");
                token = name.Substring(prefix.Length);
                if (activeProjectSave != null)
                    throw new IOException("Wait for the previous project save to finish.");
                activeProjectSave = token;
                project = await GetProjectFile(token);
                destination = project?.Destination;
            }
            else destination = ChooseDestination(file, extension);

            if (destination == null)
            {
                Text = AppName + " — Save cancelled";
                return;
            }

            // The download must never write directly into an existing project.
            staged = project?.StagingPath();
            e.ResultFilePath = staged ?? destination;
            Text = AppName + " — Saving…";
            started = true;
            deferral.Complete();
            await WaitForDownload(download);
            if (project != null)
            {
                if (!String.Equals(download.ResultFilePath, staged, StringComparison.OrdinalIgnoreCase))
                    throw new IOException("Unexpected project download path.");
                // A stalled picker or download can outlive the editor's retry timer.
                if (await view.CoreWebView2.ExecuteScriptAsync("document.body.dataset.saveToken") != "\"" + token + "\"")
                    throw new IOException("The save expired. Save the project again.");
                long size = download.BytesReceived;
                currentProject = await Task.Run(() => project.Commit(staged, size));
                staged = null;
                if (check == null) recent.Remember(destination);
            }
            success = true;
            Text = $"{AppName} — Saved {Path.GetFileName(destination)}";
            check?.Saved.TrySetResult(destination);
        }
        catch (Exception ex)
        {
            ReportSaveError(ex.Message);
        }
        finally
        {
            try
            {
                if (!started)
                {
                    e.Cancel = true;
                    deferral.Complete();
                }
                if (staged != null) await Task.Run(() => ProjectFile.RemoveStage(staged));
                if (token != null) await NotifySaveResult(token, success);
            }
            catch (Exception ex)
            {
                ReportSaveError("Unable to confirm the save. " + ex.Message);
            }
            finally
            {
                if (activeProjectSave == token) activeProjectSave = null;
                pendingSaves--;
            }
        }
    }

    private static async Task WaitForDownload(CoreWebView2DownloadOperation download)
    {
        var end = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        void StateChanged(object sender, object args)
        {
            if (download.State != CoreWebView2DownloadState.InProgress) end.TrySetResult(true);
        }
        download.StateChanged += StateChanged;
        try
        {
            // A small Blob can finish before the handler was attached.
            StateChanged(download, EventArgs.Empty);
            await end.Task;
            if (download.State != CoreWebView2DownloadState.Completed)
                throw new IOException(download.InterruptReason.ToString());
        }
        finally { download.StateChanged -= StateChanged; }
    }

    private static bool IsIdentifier(string value) =>
        Guid.TryParseExact(value, "N", out var guid) && guid.ToString("N") == value;

    private async Task<ProjectFile> GetProjectFile(string token)
    {
        var core = view.CoreWebView2;
        if (core.Source != StudioResources.Home) throw new IOException("The editor has closed.");
        // Read only the live request. The page cannot specify a filesystem path.
        var json = await core.ExecuteScriptAsync(
            "((d) => [d.saveToken,d.documentId,d.saveName,d.saveAs])(document.body.dataset)");
        var fields = new JavaScriptSerializer().Deserialize<string[]>(json);
        if (fields?.Length != 4 || fields[0] != token || !IsIdentifier(fields[1]) ||
            fields[3] is not ("true" or "false"))
            throw new InvalidDataException("The requested save is no longer current.");
        var document = fields[1];
        if (fields[3] == "false" && currentProject?.DocumentId == document) return currentProject;

        var suggested = fields[2];
        if (String.IsNullOrWhiteSpace(suggested) || suggested.Length > 200 ||
            suggested.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
            !suggested.EndsWith(".hive", StringComparison.OrdinalIgnoreCase))
            suggested = "Project.hive";
        string path = ChooseDestination(suggested, ".hive");
        return path == null ? null : await Task.Run(() => ProjectFile.Select(document, path));
    }

    private async Task NotifySaveResult(string token, bool success)
    {
        if (IsDisposed || view.CoreWebView2?.Source != StudioResources.Home) return;
        // The only value interpolated from the renderer is constrained to 32 hex digits.
        await view.CoreWebView2.ExecuteScriptAsync(
            "window.dispatchEvent(new CustomEvent('hive-save-result',{detail:{token:'" +
            token + "',ok:" + (success ? "true" : "false") + "}}))");
    }

    private string ChooseDestination(string file, string extension) => check == null
        ? PickDestination(file, extension)
        : Path.Combine(check.Folder, "Saved" + extension);

    private string PickDestination(string file, string extension)
    {
        using var dialog = new SaveFileDialog
        {
            Title = extension == ".hive" ? "Save Hive project" : "Export animation",
            FileName = file,
            Filter = extension == ".hive" ? "Hive project|*.hive" : $"{extension.Substring(1).ToUpperInvariant()}|*{extension}",
            DefaultExt = extension.Substring(1),
            OverwritePrompt = true,
            RestoreDirectory = true
        };
        dialog.FileOk += (_, e) =>
        {
            if (!String.Equals(Path.GetExtension(dialog.FileName), extension, StringComparison.OrdinalIgnoreCase))
            {
                e.Cancel = true;
                MessageBox.Show(this, "Choose a file name ending in " + extension, AppName);
            }
        };
        return dialog.ShowDialog(this) == DialogResult.OK ? dialog.FileName : null;
    }

    private void ReportSaveError(string reason)
    {
        if (IsDisposed) return;
        Text = AppName + " — Save failed";
        if (check != null) check.Saved.TrySetException(new IOException(reason));
        else BeginInvoke((Action)(() => MessageBox.Show(this, "The file could not be saved. " + reason,
            AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning)));
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        // A direct WM_CLOSE can arrive with a different CloseReason from
        // Alt+F4. Protect both paths, including shell and automation requests.
        if (!closing && check == null && e.CloseReason != CloseReason.WindowsShutDown)
        {
            if (pendingSaves > 0)
            {
                e.Cancel = true;
                MessageBox.Show(this, "Wait for the save to finish before closing.", AppName);
            }
            else if (view.CoreWebView2 != null)
            {
                e.Cancel = true;
                if (!checkingClose) ConfirmClose();
            }
        }
        base.OnFormClosing(e);
    }

    private async void ConfirmClose()
    {
        checkingClose = true;
        bool clean = false;
        try
        {
            if (view.CoreWebView2?.Source == StudioResources.Home)
            {
                var read = view.CoreWebView2.ExecuteScriptAsync(
                    "document.body?.dataset.dirty === 'false' && !document.body.dataset.saveToken");
                clean = await Task.WhenAny(read, Task.Delay(3000)) == read && await read == "true";
            }
        }
        catch (InvalidOperationException)
        {
            // WebView2 is shutting down. Treat draft state as unknown.
        }
        catch (System.Runtime.InteropServices.COMException)
        {
            // The renderer did not answer. Confirm with the user below.
        }
        checkingClose = false;
        if (!IsDisposed && pendingSaves == 0 && (clean || ConfirmDiscard())) FinishClose();
    }

    private bool ConfirmDiscard() => MessageBox.Show(this,
        "This project may have unsaved changes. Close without saving a .hive file?",
        AppName, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) == DialogResult.Yes;

    private void FinishClose()
    {
        closing = true;
        BeginInvoke((Action)Close);
    }
}
