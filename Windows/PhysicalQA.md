# Windows 11 release verification

Record the version, architecture, ZIP hash, Windows build and WebView2 version for every run. Keep the original JSON and any trace files together with the tester’s notes. Mark unavailable hardware or services **Untested**. These instructions contain no performance results.

## Measure an extracted Windows build

Use a trusted build from the same revision as the script. Check the ZIP and extract the entire folder. Open PowerShell at the repository root. Close other copies of Hive and leave the display awake. Plug in the PC, note the Windows power mode and monitor refresh rate, then keep the maximized editor visible and untouched until it closes.

```powershell
$exe = 'C:\HiveTest\Hive Studio\HiveStudio.exe'
.\Windows\check-performance.ps1 -Executable $exe -EnvironmentType Physical -OutputPath run-1.json
.\Windows\check-performance.ps1 -Executable $exe -EnvironmentType Physical -Seconds 1800 -Layers 500 -OutputPath soak.json -RecordOnly
.\Windows\check-performance.ps1 -Evaluate run-1.json -MaxHeavyGrowthMiB 96 -MinHeavyHz 35
```

- Use different names for each run. The script refuses to overwrite an existing report. Run once immediately after reboot, then repeat at least three times with identical settings. Keep all runs and distinguish the first run from subsequent attempts. Every run has an isolated profile. The OS and GPU caches may still be warm.
- The default run samples 10 seconds of idle time, 10 seconds at 24 layers and 60 seconds at 240 layers. Both animated scenes use a 1280 × 720 artboard, a 60 Hz timeline, a four-second loop and three animated properties per layer. Each phase settles for three seconds before sampling. Use `-Layers` from 50 to 500 and `-Seconds` from 10 to 3600 for heavy playback. Duration affects memory comparisons.
- The process timer ends when the editor reports ready. Detection can lag by about one 100 ms polling interval. A second timestamp includes fonts and two animation callbacks. Neither measures the first physically displayed frame.
- CPU includes the host and the processes returned by WebView2 for this profile. The crash reporter is excluded. The machine percentage divides CPU time by elapsed time and logical processor count. The one-core percentage can exceed 100%. If process membership changes, rerun and inspect the samples. One-second snapshots can miss short-lived processes. CPU percentages alone cannot establish energy efficiency.
- Private memory is the sum of private process bytes, sampled about once per second. Inspect the entire series and repeat a long soak before diagnosing a leak. A single growth value can include caching and garbage collection.
- The RAF series measures callbacks. The SVG series samples a moving layer’s transform once per callback. Both report rate, median, p95 and maximum interval. Percentiles use 0.1 ms bins capped at 1000 ms. **Displayed FPS remains unverified.** A stopped animation or hidden window invalidates collection.
- To correlate an external PresentMon capture, start it independently before the run. Preserve the trace, then match process IDs and phase start times in the JSON. Examine the actual swap chains for WebView2, including the GPU process. Supplying `-PresentMonCsv` records the CSV checksum at report creation. Use it only if the CSV will be finalized by then. If the capture continues longer, hash the final trace separately. A matching filename or checksum cannot establish displayed FPS. Review the trace for other applications and private information before sharing.
- The proposed default limits are 2,000 ms startup, 1% idle machine CPU, 54 Hz standard SVG updates, 30 Hz heavy SVG updates, a 67 ms heavy p95 interval and 128 MiB heavy private memory growth. Re-evaluate using `-MaxStartupMs`, `-MaxIdleCpuPercent`, `-MinStandardHz`, `-MinHeavyHz`, `-MaxHeavyP95Ms` and `-MaxHeavyGrowthMiB`. Collection errors always fail. Limit failures still save a report and raise an error unless `-RecordOnly` was selected. Re-evaluation leaves the original report intact.
- Run on at least one low-power integrated GPU and one discrete GPU. Include native ARM64 if distributing that build. Keep virtual machines and remote sessions separate from physical results. The environment type is supplied by the tester.

## Interactive acceptance checks

Use only disposable copies of sample projects. Record the exact steps, expected and observed behavior, severity and any issue reference for each failed check.

| Check | Expected evidence |
| --- | --- |
| Clean start | Extract the ZIP under a non-admin account in a folder containing spaces and non-ASCII characters. Launch offline with WebView2 installed. Play, pause and edit the example. Test a missing dependency on a clean disposable VM. An actionable error leaves existing projects alone. |
| Installation | For a trusted signed package, test installation, per-user launch, Open With for both extensions, upgrade and uninstall. Never weaken Windows protections to install a preview. A blocked unsigned build is a recorded limitation. |
| File lifecycle | Use Ctrl+O, edit, Ctrl+S, then Ctrl+Shift+S. Cancel native save and overwrite prompts. Compare both files after reopening. Recover the earlier version by copying the backup to a new .hive file. A HivePack needs a separate editable destination. |
| Concurrent work | Launch two windows with Ctrl+N. Edit the same file independently. Save one and try to save the other. Verify that the second save preserves the first change and offers a separate copy. Open another document during pending edits and cancel replacement. |
| Failure paths | Test read-only folders, a full disposable volume, a locked destination, a deleted original and a corrupt project. Preserve all original files and unsaved editing state. Interrupt a save by terminating only the disposable app. Verify the original or new revision is complete and a local recovery snapshot is available. |
| OneDrive | Use a dedicated test folder. Open a cloud-only project, wait for sync, edit on another computer, then try to save a stale local revision. Repeat offline and after reconnecting. Record sync conflicts and verify both versions remain recoverable. |
| UNC storage | On an authorized SMB test share use two independent clients. Test simultaneous writes, a dropped connection during replacement, reconnect, stale locks and read-only access. Validate actual file contents after each step. Record unsupported atomic replacement as a failed save and check the old project. |
| Keyboard and Narrator | Complete new project, layer selection, numeric edits, keyframing, playback, save, reopen and export with only the keyboard. Verify dialog titles, controls, values, disabled state, focus return and Escape with Narrator. Check Windows contrast themes and reduced motion. |
| Display and input | Test 100%, 125%, 150% and 200% scaling and move between displays while editing. Check canvas hit targets and text at each scale. On a physical pen or touch device draw, pan, drag keys, interrupt a stroke and resume. Verify no stuck pointer, lost edit or duplicate action. |
| Playback and output | Compare known frame poses, export SVG and PNG, check dimensions and reopen the saved project. Measure input-to-visible-response latency separately with high-speed video if making a latency claim. |
| Rollback | Preserve test projects and recovery data, reinstall the last trusted build in a disposable profile and open known compatible project copies. Check newer incompatible projects are refused without modification. |

## Harness development

```powershell
npm ci --prefix Examples/Piplo
node --test Windows/tests/check-performance.mjs
.\Windows\tests\check-thresholds.ps1
```

The browser test uses real SVG scenes served on an intercepted test origin. The PowerShell test uses synthetic measurements for boundary cases. Neither substitutes for a run of the extracted executable on Windows.
## Concurrent saves

Use PowerShell 7 and .NET 10. This check compiles the current `ProjectFile.cs` unchanged in a temporary console project. The default run uses a fresh temporary folder and needs no open editor or network share.

```powershell
pwsh -NoProfile -File Windows/tests/check-storage.ps1
```

Each round launches two independent writers. Both snapshot the same project and finish staging before the coordinator releases them. Exactly one must commit. The saved contents must match the winner byte for byte and the backup must match the predecessor. The test also checks that a held lock blocks the write, a deleted project stays deleted and no staging files remain.

The same command runs 20 file and download scenarios separately from the repeated races. It exercises opening an existing project and selecting a save destination, including external changes with identical size and timestamps, failed transfers, backup rotation, retry and first-save conflicts. A failure names the scenario so you can identify which path lost the expected revision.

To test the behavior of an existing **disposable** local OneDrive folder or an authorized SMB share, pass that test directory explicitly. The script creates a unique child folder under it. Build files stay local. A failed check may leave the child folder for inspection.

```powershell
pwsh -NoProfile -File Windows/tests/check-storage.ps1 -TestDirectory '\\server\qa\Hive' -Rounds 10
```

Both processes run on one client. Verify remote sync, stale copies, two independent clients and connection loss separately. The console harness uses .NET 10, so also exercise native saves from the shipped .NET Framework desktop application.
