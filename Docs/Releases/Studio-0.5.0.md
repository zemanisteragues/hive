# Hive Studio 0.5.0 preview

Extract the Windows x64 ZIP and open `HiveStudio.exe`, or [use the current web editor](https://hive.vimanyusharma.com/studio). This ZIP is an unsigned preview for Windows 11 x64 with .NET Framework 4.8+ and WebView2 Evergreen. Keep Windows protections enabled.

- Open a project from the native File menu, Ctrl+O or a command line with the path as one quoted argument. Ctrl+N opens a second editor window. File → Open Recent offers the last eight paths.
- Native opens protect the original revision from external edits. Ctrl+S updates an opened `.hive`, while a `.hivepack` import saves to a new `.hive`. Keep separate backups.
- Choose Hive → Appearance to cycle dark, light and system settings. The editor also handles forced colors separately from the artwork.
- The build pipeline now checks the installer layouts for x64 and ARM64, including association metadata and update feeds. The portable ZIP registers no associations and has no automatic updater. ARM64 is cross-built only. Trusted installer distribution and Microsoft Store publication require a publisher identity.

Hosted Windows validation exercises opening a saved project through the native host. Physical hardware, actual shell associations, Narrator, tablet input, installed upgrades and interactive dialogs still need manual checks. To go back, extract the previous preview into its own folder after saving a copy of each project.
