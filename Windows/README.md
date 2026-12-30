# Hive Studio for Windows

This test build runs the [Studio editor](../Studio/) in a Windows Forms window. Projects, keyframes, playback and exports use the same JavaScript modules as the browser. The app embeds the editor and fonts in `HiveStudio.exe`. It works offline once its prerequisites are installed. You can move a supported `.hive` project between the two editors by saving a copy and opening it on the other device.

## Open the Windows preview

Use Windows 11 x64 with .NET Framework 4.8 or later and the [Microsoft Edge WebView2 Evergreen Runtime](https://developer.microsoft.com/microsoft-edge/webview2/). The runtime normally comes with Windows 11. See [Microsoft’s distribution guide](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution) for options on managed PCs.

1. Download `Hive-Windows-x64-preview.zip` and its `.zip.sha256` file into the same folder. Run the PowerShell commands below there. A matching digest checks download integrity. This preview has no publisher signature, so Windows or an organization’s policy may block it. Keep your protections enabled. If the app is blocked, use the web editor.
2. Choose **Extract All**. Open **Hive Studio → HiveStudio.exe** in the extracted folder. Keep both WebView2 DLLs and the `runtimes` folder with the executable.
3. Use **File → Open project** to choose a local file or try the bundled animation. Use **Save** or **Ctrl+S** to choose a `.hive` destination. The title bar confirms the saved filename. Choose **Export** for an animated SVG or a PNG of the current frame.
4. Reopen your copy and verify it before removing an older project. The last local draft and editor preferences are in a separate profile under `%LOCALAPPDATA%\Hive Studio\WebView2`. A browser on the same PC has its own storage. Save a project file before clearing the profile.

```powershell
$zip = 'Hive-Windows-x64-preview.zip'
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash
if ((Get-Content -Raw "$zip.sha256").Trim() -ne "$hash  $zip") { throw 'Download mismatch' }
Write-Output 'Checksum OK'
```

## Native windows and files

Use **File → Open Project** or Ctrl+O to open a local project with its original path. The portable app also accepts one quoted path on the command line, for example `.\HiveStudio.exe "C:\Projects\Animation.hive"`. The native opener can update a `.hive` in place. Imported `.hivepack` files, drag-and-drop copies and files opened in the embedded editor’s Hive menu need a destination on the first save.

**File → Open Recent** shows up to eight paths on this PC. Clearing Hive’s list does not clear Windows recent items. Ctrl+N opens another window. One window maintains the startup draft, while the others have their own recovery snapshots. Saving a copy is still necessary for durable storage.

See [Distribution](Distribution.md) for the experimental ARM64 build, MSIX package verification, signing, file associations and update rehearsal.

## Saving and recovery

For new projects Ctrl+S chooses a destination on the first save. Ctrl+Shift+S always opens Save As. Subsequent saves to the current destination check whether another writer changed or deleted the file. Use Save As to preserve both versions if a conflict is reported. A save only clears the unsaved warning for the revision Windows confirmed. Newer edits remain unsaved.

Hive writes a temporary file beside the destination, checks its length and flushes the file. A short-lived lock coordinates Hive writers. Replacing an existing project keeps its last on-disk revision with an extra `.bak` suffix. Copy that file to a new `.hive` name to open it. A share that lacks file locking or replacement support may reject saves. Use a local copy. Do not remove another editor’s lock or rely on a sync provider to merge simultaneous edits.

Choose **Hive → Recover versions** to open recent local snapshots. These copies are bounded and stored in your WebView2 profile. Save to a separate folder before clearing the profile, reinstalling or testing a rollback.

## Build and test

Install Python 3.9+ and the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0). The SDK can compile the portable x64 ZIP on Windows, macOS or Linux. Windows is required to launch and exercise WebView2. Run from a trusted repository checkout with all the Studio files present.

```sh
python3 Windows/package.py
python3 Windows/package.py --verify dist/Hive-Windows-x64-preview.zip
```

Use `python` on Windows if needed. The build restores locked NuGet packages, compiles with warnings as errors, and checks the archive structure, x64 machine type, licenses and embedded Studio files. It creates the ZIP and adjacent checksum under `dist/`. The build leaves private symbols in `Windows/obj/`. No signing, publishing or system installation occurs.

For a clean startup check, run in PowerShell on Windows after building.

```powershell
./Windows/check-installation.ps1
```

The script verifies the checksum, relocates the full ZIP to a new temporary path containing spaces and launches `HiveStudio.exe --check-installation`. This uses a fresh WebView2 profile, checks for the example, waits for playback to advance, keys the position of a new rectangle and saves to a temporary folder through the normal download handler. It parses the saved project and checks the saved layer and track. The check bypasses the interactive Save As dialog. Before distribution, also verify the system file picker, cancellation, overwrite prompt, unsaved-close warning and reopening a saved file on a real PC.

[Windows CI](../.github/workflows/windows-studio.yml) builds from source on a hosted Windows runner. When the website preview ZIP is tracked, CI also checks and launches that exact archive. Refresh it together with its checksum after changing bundled editor files. To test another trusted archive locally, pass `-Archive path\to\Hive-Windows-x64-preview.zip` to the PowerShell script.

## Implementation and troubleshooting

- **Static files.** [StudioResources.cs](StudioResources.cs) answers requests for `https://studio.hive.invalid/` from the assembly manifest. It restricts navigation and blocks outside resources. The app starts no server and exposes no Windows object to JavaScript. To add an asset type, update the project resource list, MIME map and package checks together.
- **File operations.** A file input invokes Windows’ picker. The host accepts Blob downloads from the bundled editor, presents a Save As dialog and checks the final extension. If you add an export format, update the allowlist in [EditorWindow.cs](EditorWindow.cs) and the integration check. No project file is sent to a server.
- **Missing runtime or DLL.** Confirm that the entire ZIP was extracted. If the app mentions WebView2, install Microsoft’s Evergreen Runtime for x64. If policy prevents installation, use the browser editor. A developer building with a different SDK should retry with the documented SDK and package lock.
- **Startup or saves fail.** Check free disk space and access to the local profile and save directory. Try a local writable folder outside any network sync service. Keep the window open and save another copy if a write fails.
- **Icon and licenses.** The app icon uses the same 16, 32, 64, 128 and 256 pixel artwork as [the Mac icon generator](../Scripts/AppIcon.swift). WebView2 notices and the licenses for the bundled fonts ship under `Licenses/` in the ZIP.

## Windows verification

The [desktop workflow](../.github/workflows/windows-desktop.yml) launches the actual download in a fresh Windows runner profile. It opens a test project from the command line, edits via UI Automation, cancels Save As, declines an unsaved close, confirms an overwrite and checks the backup. It then opens the original through the Windows file picker and closes the clean document. The script takes input focus and is restricted to disposable hosted Windows VMs.

The [hardware checklist and measurement script](PhysicalQA.md) cover real PCs, high DPI, Narrator, tablet input, longer runs and storage scenarios. Hosted measurements count visible SVG transform changes. Verifying presented frames needs a separate display trace. Use the matching [Studio guide](../Docs/Studio.md) for transitions, media and rig authoring.
