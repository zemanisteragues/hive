# Windows distribution and release checks

The website preview is an unsigned portable ZIP. Windows CI runs the x64 editor in an isolated WebView2 profile. It also cross-compiles an experimental ARM64 build and validates both MSIX layouts with the Windows SDK. These checks require no private key. Only use the signed distribution steps below when the publisher has a trusted signing identity. Neither packaging script installs software, publishes files or registers an app on the Store.

## Prerequisites

- x64 requires Windows 11 and .NET Framework 4.8 or later.
- ARM64 requires Windows 11 on Arm with [.NET Framework 4.8.1](https://learn.microsoft.com/en-us/windows/arm/add-arm-support) or later. The ARM64 installer targets build 22621 and above. Check it on a physical Arm device before recommending that build.
- Both use the [WebView2 Evergreen Runtime](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution). On a managed or offline device, provide Microsoft's matching Evergreen Standalone Installer through your usual software deployment channel. If the runtime is missing, Hive displays setup instructions. The ZIP and MSIX do not include a browser runtime.
- To build, install the .NET 10 SDK, Python 3.9+ and PowerShell 7.2+. Use a Windows 11 build machine with the Windows 11 SDK and its x64 MakeAppx and SignTool executables for packaging. For App Installer feeds, verify that Microsoft App Installer and organizational deployment policy permit installation from the chosen HTTPS origin.

## Reproduce the release checks

Work from a trusted clean checkout with original file line endings. Run the following in PowerShell at the repository root.

```powershell
foreach ($arch in 'x64', 'arm64') {
    python Windows/package.py --arch $arch
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $arch" }
    python Windows/package.py --arch $arch --verify "dist/Hive-Windows-$arch-preview.zip"
    if ($LASTEXITCODE -ne 0) { throw "Verification failed for $arch" }
}
./Windows/check-distribution.ps1
./Windows/msix.ps1 -Arch x64
./Windows/msix.ps1 -Arch arm64
```

The metadata check is portable. It checks the project extensions, quoted activation path, app version, package identities and update endpoints using the reserved `validation.invalid` host. MakeAppx runs on Windows and packs each ZIP's payload with a Start menu icon and file associations. Each package is unpacked and compared with its input files. The unsigned test outputs in `dist/validation/` are for inspection only. An MSIX must be signed by a trusted publisher to deploy normally.

Check the portable build on a matching Windows machine using `./Windows/check-installation.ps1` for x64 or `./Windows/check-installation.ps1 -Archive dist/Hive-Windows-arm64-preview.zip` for ARM64. The launch test bypasses interactive file dialogs. Complete the manual checks below as well.

`Windows/VERSION` is the Studio semantic version used by the executable. MSIX uses `(major + 1).minor.patch.0` so Studio 0.5.0 maps to 1.5.0.0. This keeps the first field positive and reserves the final field for the [Store](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/app-package-requirements). Bump Studio's patch version for every changed public package. Retain the same package name, publisher and stable feed URL between releases.

## Signed direct distribution

Use an authorized release machine and a trusted code-signing certificate installed for the current user. Keep the private key out of the repository and CI logs. Build and test fresh ZIPs from the intended release commit on that machine. The command below reads the certificate by thumbprint from `Cert:\CurrentUser\My`. Provide a SHA-256 timestamp endpoint from your signing provider and an HTTPS update directory ending in `/`.

```powershell
./Windows/msix.ps1 -Arch x64 -Thumbprint $env:HIVE_SIGNING_THUMBPRINT `
    -BaseUrl $env:HIVE_UPDATE_DIRECTORY -TimestampUrl $env:HIVE_TIMESTAMP_URL
```

The script uses the certificate's subject as the publisher, signs the MSIX and checks its signature and timestamp with SignTool. It writes a versioned MSIX, a SHA-256 sidecar and an architecture-specific App Installer file to `dist/signed/`. Review the exact issuer and publisher before release. Read [Microsoft's signing guidance](https://learn.microsoft.com/en-us/windows/msix/package/signing-package-overview) when selecting credentials. A Store submission requires a reserved identity and a separate Partner Center review. The default name `HiveStudio.Desktop` is for direct distribution.

1. Test the signed package in a staging channel on a fresh Windows profile. Confirm that Windows displays the expected verified publisher.
2. Upload the immutable versioned package and its digest first. Serve `.msix` as `application/msix` and `.appinstaller` as `application/appinstaller` over HTTPS. Check the downloaded bytes, signature, architecture and installation before updating the feed.
3. Replace only the matching architecture's feed and ensure caches revalidate it. Install through the `.appinstaller` file to enable [automatic updates](https://learn.microsoft.com/en-us/windows/msix/app-installer/auto-update-and-repair--overview). On launch, the feed requests an update check at most once every 24 hours. Existing portable ZIP users must opt into the installer separately.
4. Keep the last accepted commit, binaries, digest and feed per architecture. If a release regresses, withdraw the new feed, restore the previous one for fresh installs, then rebuild the known-good source with a higher patch version. Restoring a feed alone will not downgrade already updated machines. Verify that the recovery build opens new and old project copies before updating the feed again.

## Acceptance and rollback rehearsal

- Start with a clean standard-user account. Test missing runtime guidance, normal startup and offline restart. Check the Start menu name and icon. Verify Windows Settings lists the package and its version.
- In Explorer, use **Open with → Hive Studio** on test files named `Storm at dusk.hive` and `夜空.hivepack`. Check that the intended file opens. Windows lets the user choose the default application. The portable ZIP does not register associations.
- Test Open, Save, Save As, cancel, overwrite, a locked destination, an interrupted save and reopening the saved file. Verify a recent recovery copy and compare exported PNG and SVG output with the editor.
- On a disposable staging profile, install an older signed package through its feed. Update to the new package, restart offline, then deploy the higher-version recovery build described above. Confirm that pre-existing project copies still open. Record OS build, CPU, runtime version and package digests.
- Save local drafts to project files outside package storage before uninstalling. Uninstall from Windows Settings and confirm the Start menu item and Explorer registration disappear. Verify saved projects remain usable after reinstalling.
