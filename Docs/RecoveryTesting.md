# Recovery and shared-folder verification

Run `Scripts/check-storage.sh` from the repository root on a logged-in Mac with Xcode. It builds a test executable against Hive and uses synthetic files in a unique temporary directory. These checks never open the user's normal recovery directory. They exercise the real editor and storage implementations in separate processes.

| Check | Required outcome |
| --- | --- |
| Abrupt exit | After a completed autosave and another pending edit, a worker exits via SIGKILL. A fresh process recovers the last completed draft to a separate file. |
| Partial writes | A per-process file-size limit interrupts a draft replacement and a manual save via SIGXFSZ. Both leave the original document and last completed draft intact. |
| Write error | A worker handling the write limit as an error keeps its unsaved state, undo history and prior recovery file. |
| Quit | A windowless AppKit process chooses Discard and must remove its draft before termination completes. |
| Independent editors | A second process saves. The first process detects a stale revision and retains local edits. |
| Interrupted publication | A worker exits after writing a new archive while replacing the manifest. The previous manifest still works and the next writer can acquire the lock. |
| Shared review | A second process sees a busy lock. After release, an independent publication and stale merge keep both edits and the original revision. Replacing or temporarily moving the review directory rejects stale writes. Restoring the original preserves history. |

Run `swift test --filter 'DocumentLifecycleTests|ReviewConcurrencyTests|ReviewTests'` for the in-process cases, including cancelling Quit during a drag, failed saves on exit and independent drafts.

A file-size limit exercises partial writes and failure handling without consuming the disk. Sudden power loss and disconnection from a real server still require separate testing. A process interrupted during publication can leave an unreferenced archive. The manifest remains authoritative. Preserve all files during backup and recovery.

## Optional full-volume check

Run `Scripts/check-exhaustion.sh` on a Mac that permits mounting disk images and has at least 256 MiB free after building Hive. The check accepts no paths. It creates and mounts a temporary 128 MiB APFS image and verifies the volume name, mount root and capacity before creating a bounded filler file. Both the synthetic project and its recovery directory live on that image. The script detaches the image and removes its files on exit. The default suite never mounts an image.

The probe requires a real out-of-space error, visible save and recovery errors, unchanged bytes for the original and previous draft, and retained edits and undo. It removes the filler and checks that saving, reopening and removing the draft work again. The system volume still has space throughout this test.

## Optional mounted-volume check

On a Mac with a writable network test directory already mounted, run the following command using that directory’s absolute path.

```sh
Scripts/check-storage.sh --mount "/Volumes/Team Test/Hive QA"
```

The command verifies that macOS reports a network volume, creates a unique test subdirectory and removes only that subdirectory. It checks competing document saves, process locks, publication, merge, temporarily unavailable paths, replaced review identity and restoration. Process interruption tests run only in the default local mode. The command leaves mounts, network settings and credentials alone.

A pass establishes behavior for clients running on one Mac. For release qualification, repeat on each supported server and filesystem, record client and server versions and verify from two independent Macs that locks propagate. Test concurrent publication, a real disconnect and reconnect during publication, and a restore from backup using a disposable review. Compare the manifest, comments, every referenced archive and local unsaved edits after each scenario. See [Review storage and limits](Review.md#storage-and-limits).
