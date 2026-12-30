# Hive Studio 0.8.0 preview

[Open the current web editor](https://hive.vimanyusharma.com/studio). For Windows 11 x64 extract the full ZIP and run `HiveStudio.exe`. This is an unsigned test build requiring .NET Framework 4.8+ and WebView2 Evergreen. Keep Windows protections enabled.

- Group layers and animate parent transforms. Add bones and adjust vertex weights to deform vector and bitmap artwork.
- Use clip masks, glow and blend modes in Properties. Guide bones stay hidden during interaction previews and export.
- Test the result in SVG, PNG, GIF or a supported video format. Animated SVG samples changing mesh shapes and has a size limit. Complex curved paths, constraints and advanced scripts still need the Mac editor. Image meshes may show fine seams at some zoom settings.
- New browser and Mac fixtures check reopening projects from 0.4.1 through 0.8.0. Save a separate copy before using new features. Earlier Studio versions cannot read every new layer type.

The automated tests cover hosted Windows x64 and the shared editor. Physical Windows 11, ARM64 runtime and trusted install and upgrade testing remain outstanding.
