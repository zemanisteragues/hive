#Requires -Version 5.1
# Run this only on a fresh GitHub-hosted Windows VM. It takes keyboard focus.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Archive)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ARCH -cne 'X64' -or !$env:RUNNER_TEMP) {
    throw 'Native dialog tests require a disposable x64 GitHub-hosted Windows desktop.'
}
if ($PSVersionTable.PSEdition -ne 'Desktop' -or [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Run with Windows PowerShell 5.1 using powershell.exe -NoProfile -STA -File'
}
$local = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Hive Studio'
if ((Test-Path -LiteralPath $local) -or (Get-Process -Name HiveStudio -ErrorAction SilentlyContinue)) {
    throw 'The desktop is already in use by Hive. A fresh hosted runner is required.'
}
$zip = (Resolve-Path -LiteralPath $Archive).ProviderPath
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
if ((Get-Content -LiteralPath "$zip.sha256" -Raw).Trim() -ne "$hash  $([IO.Path]::GetFileName($zip))") {
    throw 'Archive digest or name mismatch.'
}

# Use the native common-dialog controls for path selection. All input
# goes to the verified foreground Hive frame or its own modal dialog.
Add-Type -AssemblyName System.Windows.Forms,UIAutomationClient,UIAutomationTypes,WindowsBase
$references = @(
    [Windows.Forms.SendKeys].Assembly.Location
    [Windows.Automation.AutomationElement].Assembly.Location
    [Windows.Automation.ControlType].Assembly.Location
    [Windows.Rect].Assembly.Location
)
Add-Type -ReferencedAssemblies $references -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;

public static class HiveDialogDriver
{
    private delegate bool Visit(IntPtr hwnd, IntPtr ignored);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Visit visit, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern int GetWindowThreadProcessId(IntPtr hwnd, out int owner);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int length);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder text, int length);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr hwnd, int id);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr hwnd, int msg, IntPtr w, IntPtr l);

    private static string Caption(IntPtr hwnd)
    {
        var text = new StringBuilder(512);
        GetWindowText(hwnd, text, text.Capacity);
        return text.ToString();
    }

    private static bool IsDialog(IntPtr hwnd)
    {
        var kind = new StringBuilder(128);
        GetClassName(hwnd, kind, kind.Capacity);
        return kind.ToString() == "#32770";
    }

    private static bool Owned(Process app, IntPtr hwnd)
    {
        int owner;
        GetWindowThreadProcessId(hwnd, out owner);
        return !app.HasExited && owner == app.Id && IsWindowVisible(hwnd);
    }

    public static IntPtr Wait(Process app, string title, bool dialog, int timeout)
    {
        var watch = Stopwatch.StartNew();
        var seen = new List<string>();
        while (watch.ElapsedMilliseconds < timeout)
        {
            if (app.HasExited) throw new Exception("Hive exited while waiting for " + title + ". Exit code " + app.ExitCode);
            IntPtr found = IntPtr.Zero;
            seen.Clear();
            EnumWindows(delegate(IntPtr hwnd, IntPtr unused) {
                if (Owned(app, hwnd))
                {
                    string caption = Caption(hwnd);
                    seen.Add(caption);
                    if (IsDialog(hwnd) == dialog && IsWindowEnabled(hwnd) &&
                        (dialog ? caption == title : caption.EndsWith(title, StringComparison.Ordinal)))
                    {
                        found = hwnd;
                        return false;
                    }
                }
                return true;
            }, IntPtr.Zero);
            if (found != IntPtr.Zero) return found;
            Thread.Sleep(120);
        }
        throw new TimeoutException("Expected " + title + ". Visible Hive windows: " + string.Join(" | ", seen.ToArray()));
    }

    public static void Keys(Process app, IntPtr frame, string keys)
    {
        if (!Owned(app, frame) || IsDialog(frame)) throw new Exception("Missing editor frame.");
        for (int i = 0; i < 12; i++)
        {
            if (GetForegroundWindow() == frame && IsWindowEnabled(frame))
            {
                SendKeys.SendWait(keys);
                Thread.Sleep(300);
                return;
            }
            SetForegroundWindow(frame);
            Thread.Sleep(150);
        }
        throw new Exception("No focused editor on this runner desktop. Refusing to send shortcuts.");
    }

    public static void DrawRectangle(Process app, IntPtr frame)
    {
        if (!Owned(app, frame) || IsDialog(frame)) throw new Exception("Missing editor frame.");
        // WebView2 can publish the initial accessible toolbar before focus
        // and the document-specific accessibility tree have settled.
        Thread.Sleep(750);
        var draw = new PropertyCondition(AutomationElement.NameProperty, "Add rectangle (R)");
        var undo = new PropertyCondition(AutomationElement.NameProperty, "Undo (Ctrl Z)");
        var rectangle = new PropertyCondition(AutomationElement.NameProperty, "Lock Rectangle");
        bool requested = false;
        for (int i = 0; i < 40; i++)
        {
            var root = AutomationElement.FromHandle(frame);
            if (!requested)
            {
                var button = root.FindFirst(TreeScope.Descendants, draw);
                if (button != null && button.Current.IsEnabled)
                {
                    ((InvokePattern)button.GetCurrentPattern(InvokePattern.Pattern)).Invoke();
                    requested = true;
                }
            }
            else
            {
                var button = root.FindFirst(TreeScope.Descendants, undo);
                if (button != null && button.Current.IsEnabled) return;
                if (root.FindFirst(TreeScope.Descendants, rectangle) != null) return;
                // No Undo or layer after several seconds. Try the supported
                // keyboard command once. The saved file must have exactly one
                // rectangle, so a late duplicate cannot silently pass.
                if (i == 18) Keys(app, frame, "r");
            }
            Thread.Sleep(200);
        }
        throw new Exception(requested ? "The edit did not enable Undo." : "No accessible rectangle tool found.");
    }

    public static void EnterPath(Process app, IntPtr dialog, string path)
    {
        if (!Owned(app, dialog) || !IsDialog(dialog)) throw new Exception("Not a Hive file dialog.");
        var root = AutomationElement.FromHandle(dialog);
        var edits = new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit);
        var names = new List<string>();
        for (int attempt = 0; attempt < 20; attempt++)
        {
            names.Clear();
            foreach (AutomationElement field in root.FindAll(TreeScope.Descendants, edits))
            {
                string name = field.Current.Name;
                names.Add(name);
                if (!name.StartsWith("File name", StringComparison.OrdinalIgnoreCase) || !field.Current.IsEnabled) continue;
                object pattern;
                if (!field.TryGetCurrentPattern(ValuePattern.Pattern, out pattern)) continue;
                var value = (ValuePattern)pattern;
                // SetValue alone can change the visible edit text without
                // notifying the shell's filename parser. Use a real paste.
                field.SetFocus();
                Thread.Sleep(150);
                if (GetForegroundWindow() != dialog || !field.Current.HasKeyboardFocus)
                    throw new Exception("Filename control did not receive focus.");
                Clipboard.SetText(path);
                SendKeys.SendWait("^a");
                SendKeys.SendWait("^v");
                Thread.Sleep(500);
                if (!String.Equals(value.Current.Value, path, StringComparison.OrdinalIgnoreCase))
                    throw new Exception("Native file dialog did not accept the isolated path.");
                if (GetForegroundWindow() != dialog || !field.Current.HasKeyboardFocus)
                    throw new Exception("Filename control lost focus.");
                SendKeys.SendWait("{ENTER}");
                Thread.Sleep(350);
                return;
            }
            Thread.Sleep(150);
        }
        throw new Exception("Missing file name edit. Accessible edit controls: " + string.Join(", ", names.ToArray()));
    }

    public static void Press(Process app, IntPtr dialog, int id)
    {
        if (!Owned(app, dialog) || !IsDialog(dialog) || !IsWindowEnabled(dialog))
            throw new Exception("Dialog unavailable for button " + id);
        IntPtr button = GetDlgItem(dialog, id);
        // Use the real pushbutton when it has a window handle. Vista-style
        // dialogs can also implement buttons as UI Automation providers.
        if (button != IntPtr.Zero && IsWindowVisible(button) && IsWindowEnabled(button))
        {
            if (!PostMessage(button, 0x00F5, IntPtr.Zero, IntPtr.Zero)) throw new Exception("Button click failed.");
        }
        else
        {
            var root = AutomationElement.FromHandle(dialog);
            string label = id == 6 ? "Yes" : id == 7 ? "No" : id == 2 ? "Cancel"
                : Caption(dialog).StartsWith("Open") ? "Open" : "Save";
            var condition = new AndCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button),
                new PropertyCondition(AutomationElement.NameProperty, label));
            var element = root.FindFirst(TreeScope.Descendants, condition);
            if (element == null) throw new Exception("Missing " + label + " button on " + Caption(dialog));
            ((InvokePattern)element.GetCurrentPattern(InvokePattern.Pattern)).Invoke();
        }
        Thread.Sleep(350);
    }

    public static void Close(Process app, IntPtr frame)
    {
        if (!Owned(app, frame) || IsDialog(frame) || !IsWindowEnabled(frame) ||
            !PostMessage(frame, 0x0010, IntPtr.Zero, IntPtr.Zero)) throw new Exception("Could not close editor.");
    }
}
'@

$folder = Join-Path $env:RUNNER_TEMP ('Hive Dialogs ' + [Guid]::NewGuid().ToString('N'))
$source = Join-Path $folder 'Source.hive'
$target = Join-Path $folder 'Target.hive'
$app = $null
$stage = 'extracting the isolated candidate'
New-Item -ItemType Directory -Path $folder | Out-Null
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $folder
    $exe = Join-Path $folder 'Hive Studio\HiveStudio.exe'
    $json = '{"version":1,"name":"Dialog test","boards":[{"id":"b","name":"Board","width":960,"height":600,"background":"#FFFFFF","layers":[],"clips":[{"id":"c","name":"Timeline","fps":30,"duration":90,"loop":"loop","tracks":[]}],"machine":{"entry":"","states":[],"inputs":[],"transitions":[],"listeners":[],"bindings":[]}}]}'
    [IO.File]::WriteAllText($source,$json)
    [IO.File]::WriteAllText($target,$json)
    # The default app profile was checked absent on this disposable VM above.
    # Exercise exactly the location used on a clean first launch.
    $stage = 'opening a new window and loading Source.hive'
    $app = Start-Process -FilePath $exe -ArgumentList ('"' + $source + '"') -WorkingDirectory $folder -PassThru
    $frame = [HiveDialogDriver]::Wait($app,' Source.hive',$false,30000)
    if (!(Test-Path -LiteralPath (Join-Path $local 'WebView2'))) { throw 'The new profile was not created.' }

    $stage = 'editing and cancelling Save As'
    [HiveDialogDriver]::DrawRectangle($app,$frame)
    [HiveDialogDriver]::Keys($app,$frame,'^+s')
    $save = [HiveDialogDriver]::Wait($app,'Save Hive project',$true,10000)
    [HiveDialogDriver]::Press($app,$save,2)
    $frame = [HiveDialogDriver]::Wait($app,'Save cancelled',$false,8000)
    if ([IO.File]::ReadAllText($source) -cne $json -or [IO.File]::ReadAllText($target) -cne $json) {
        throw 'Cancellation changed a project on disk.'
    }

    $stage = 'declining close with unsaved edits'
    Start-Sleep -Milliseconds 500
    [HiveDialogDriver]::Close($app,$frame)
    $warning = [HiveDialogDriver]::Wait($app,'Hive Studio',$true,8000)
    [HiveDialogDriver]::Press($app,$warning,7)
    $frame = [HiveDialogDriver]::Wait($app,'Save cancelled',$false,8000)

    $stage = 'saving a copy with a native overwrite prompt'
    [HiveDialogDriver]::Keys($app,$frame,'^+s')
    $save = [HiveDialogDriver]::Wait($app,'Save Hive project',$true,10000)
    [HiveDialogDriver]::EnterPath($app,$save,$target)
    $overwrite = [HiveDialogDriver]::Wait($app,'Confirm Save As',$true,8000)
    [HiveDialogDriver]::Press($app,$overwrite,6)
    $frame = [HiveDialogDriver]::Wait($app,'Saved Target.hive',$false,12000)
    $edited = [IO.File]::ReadAllText($target) | ConvertFrom-Json
    if ($edited.boards[0].layers.Count -ne 1 -or $edited.boards[0].layers[0].type -cne 'rect' -or
        [IO.File]::ReadAllText($source) -cne $json -or [IO.File]::ReadAllText("$target.bak") -cne $json) {
        throw 'The saved copy, original project or overwrite backup was incorrect.'
    }

    $stage = 'opening Source.hive via the native file picker'
    Start-Sleep -Milliseconds 500
    [HiveDialogDriver]::Keys($app,$frame,'^o')
    $open = [HiveDialogDriver]::Wait($app,'Open Hive project',$true,10000)
    [HiveDialogDriver]::EnterPath($app,$open,$source)
    $frame = [HiveDialogDriver]::Wait($app,' Source.hive',$false,10000)
    $stage = 'closing a clean document'
    [HiveDialogDriver]::Close($app,$frame)
    if (!$app.WaitForExit(7000) -or $app.ExitCode -ne 0) { throw 'Clean close did not exit successfully.' }
    Write-Output 'PASS Windows Save As cancellation, dirty-close warning, overwrite, backup, file picker and clean close.'
}
catch {
    $detail = $_.Exception.Message.Replace('%','%25').Replace([char]10,' ').Replace([char]13,' ')
    Write-Output "::error title=Windows dialog qualification failed::$stage. $detail"
    throw
}
finally {
    if ($app -and !$app.HasExited) {
        $app.Kill()
        [void]$app.WaitForExit(5000)
    }
    # WebView2 releases handles asynchronously. Scope removal to this run's
    # private directory. GitHub discards the runner and OS recent list.
    for ($i = 0; $i -lt 20 -and (Test-Path -LiteralPath $folder); $i++) {
        Remove-Item -LiteralPath $folder -Force -Recurse -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 250
    }
    if (Test-Path -LiteralPath $folder) { Write-Warning 'Runner cleanup must remove the private WebView2 profile.' }
}
