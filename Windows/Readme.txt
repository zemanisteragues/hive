Hive Studio 0.4.1 | Windows x64 test preview

This preview is unsigned. Windows may warn you before launch. Download only from
the Hive project, check its published SHA-256 digest and keep your system
protections enabled. Try the browser editor if your PC blocks the preview.

Extract the entire ZIP before opening HiveStudio.exe. Keep the runtimes folder
and both WebView2 DLLs alongside the executable. You need 64-bit Windows 11,
.NET Framework 4.8 or later and the Microsoft Edge WebView2 Evergreen Runtime.
If the runtime is missing, use Microsoft’s installer at
https://developer.microsoft.com/microsoft-edge/webview2/

Start with the example or use the File menu for a new project. Press Space to
play or pause. Choose Save to write an editable .hive file to a folder you
select. Ctrl+S updates the last destination for this project. Ctrl+Shift+S
chooses a new file. The previous version is kept as a .hive.bak file.
To recover it, copy it to a different filename ending in .hive and open it.
Use Hive > Recover versions for recent local edits. Save As if another
editor changed the project. Export an animated SVG or a PNG still image.

The editor runs locally. The Windows app keeps its own browser profile under
%LOCALAPPDATA%\Hive Studio\WebView2. Save your work before removing this folder
or switching devices. Keep a backup when testing an existing project.

The preview works with the same subset of project features as the web editor.
For more information see the Studio guides in the Hive repository.
https://github.com/zemanisteragues/hive
