using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace HiveStudio;

internal sealed class EditorWindow : Form
{
    private const string AppName = "Hive Studio";
    private readonly WebView2 view;
    private readonly InstallationCheck check;
    private readonly string profile;
    private readonly HashSet<CoreWebView2DownloadOperation> pendingSaves = new();
    private bool closing;
    private bool checkingClose;

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        var test = args.Length == 1 && args[0] == "--check-installation";
        var window = new EditorWindow(test);
        using (window) Application.Run(window);
        window.check?.CleanUp();
        return window.ExitCode;
    }

    private int ExitCode { get; set; }

    private EditorWindow(bool test)
    {
        Text = AppName;
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        MinimumSize = new Size(660, 500);
        Size = new Size(1360, 880);
        WindowState = FormWindowState.Maximized;
        BackColor = Color.FromArgb(23, 22, 30);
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
            if (check != null)
            {
                await check.Run(core);
                ExitCode = 0;
                Close();
            }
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
        bool isProject = false;
        try
        {
            // Leave WebView2's event callback before starting a modal Windows dialog.
            await Task.Yield();
            var file = Path.GetFileName(e.ResultFilePath);
            var extension = Path.GetExtension(file).ToLowerInvariant();
            isProject = extension == ".hive";
            if (IsDisposed)
            {
                e.Cancel = true;
                return;
            }
            if (!download.Uri.StartsWith("blob:" + StudioResources.Home, StringComparison.Ordinal) ||
                extension is not (".hive" or ".svg" or ".png" or ".webm"))
                throw new InvalidDataException("Unrecognized export type or source.");

            string destination = check == null
                ? PickDestination(file, extension)
                : Path.Combine(check.Folder, "Saved" + extension);
            if (destination == null)
            {
                e.Cancel = true;
                Text = AppName + " — Save cancelled";
                return;
            }
            e.ResultFilePath = destination;
            Text = AppName + " — Saving…";
            pendingSaves.Add(download);
            download.StateChanged += Finished;
        }
        catch (Exception ex)
        {
            e.Cancel = true;
            ReportSaveError(ex.Message);
        }
        finally
        {
            if (e.Cancel && isProject) NotifyUnsaved();
            deferral.Complete();
            // Small Blob downloads can finish while the Save As dialog is open.
            if (pendingSaves.Contains(download)) Finished(download, EventArgs.Empty);
        }
    }

    private void NotifyUnsaved()
    {
        if (IsDisposed || view.CoreWebView2?.Source != StudioResources.Home) return;
        _ = view.CoreWebView2.ExecuteScriptAsync("window.dispatchEvent(new Event('hive-save-cancelled'))");
    }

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

    private void Finished(object sender, object args)
    {
        var download = (CoreWebView2DownloadOperation)sender;
        if (download.State == CoreWebView2DownloadState.InProgress || !pendingSaves.Remove(download)) return;
        download.StateChanged -= Finished;
        if (download.State == CoreWebView2DownloadState.Completed)
        {
            Text = $"{AppName} — Saved {Path.GetFileName(download.ResultFilePath)}";
            check?.Saved.TrySetResult(download.ResultFilePath);
        }
        else
        {
            if (String.Equals(Path.GetExtension(download.ResultFilePath), ".hive", StringComparison.OrdinalIgnoreCase))
                NotifyUnsaved();
            ReportSaveError(download.InterruptReason.ToString());
        }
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
        if (!closing && check == null && e.CloseReason == CloseReason.UserClosing)
        {
            if (pendingSaves.Count > 0)
            {
                e.Cancel = true;
                MessageBox.Show(this, "Wait for the save to finish before closing.", AppName);
            }
            else if (view.CoreWebView2?.Source == StudioResources.Home)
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
            var read = view.CoreWebView2.ExecuteScriptAsync("document.body?.dataset.dirty === 'true'");
            clean = await Task.WhenAny(read, Task.Delay(3000)) == read && await read == "false";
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
        if (!IsDisposed && pendingSaves.Count == 0 && (clean || ConfirmDiscard())) FinishClose();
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
