# Project review

Hive supports an asynchronous review workflow in a directory shared by the editors. Each revision contains the complete project. Comments and review history stay in the review directory.

## Start or join

1. Choose **File → Project review** or the people icon in the toolbar. Enter a display name.
2. Choose **Start review** and select a parent folder where everyone on the team has read and write access. Hive creates a **Hive Review** subdirectory and stores the first revision there. Reviewers with access to that folder can read embedded assets and all published versions.
3. In another Hive instance, choose **Join review** and select that same parent or its **Hive Review** directory. Save any pending work when prompted. Joining opens the latest published copy.
4. Choose **Done** to keep working. Reopen review to see discussion and history. **Leave** disconnects the editor and keeps its current project. Rejoin after reopening the app.

A normal Save writes your local file. **Publish revision** shares the current project. Each publication has a display name, timestamp and message. Display names are labels. Access is controlled by the filesystem. There is no account verification, invitation service or hosted storage.

## Discuss a change

Select a layer, clip and playhead position before opening review. Write a comment and choose **Post**. The thread records the artboard, clip, optional layer and frame. Choose its target to return to that point. Removed targets show a warning. You can reply, resolve and reopen a thread. Replying reopens it.

The panel refreshes discussion and history every two seconds while open. A new revision appears in **History** and leaves your local edits in place. Use **Open latest** to load it. To bring back a past version, select **Restore copy**, review the changes and publish a new revision. Local revision changes can be undone.

## Resolve concurrent edits

Hive compares the local copy and the latest shared revision with their common starting revision. Edits to different layers, separate timelines or different board settings can merge. A layer, a timeline and a graph each count as one unit for conflicts. Concurrent structure changes such as reordering and editing a sibling may conflict. Both parties making the same change is safe.

Runner rules and the ordered courses on one artboard count as a single unit. If one editor changes the starting lives and another renames the project, publishing keeps both edits. If one changes the lives and the other edits a course on the same board, Hive stops and reports a conflict. This also protects a course edit when another reviewer removes the game. Games on separate artboards can change independently.

If a conflict is reported, the shared history remains unchanged. Save your local copy separately, open the latest shared revision, apply the intended edits and publish again. Hive does not continuously stream changes or exchange live cursors.

## Storage and limits

- Use a single mounted filesystem that honors advisory directory locks and atomic file replacement. Independently synchronized copies, including offline cloud replicas, can diverge. A busy lock reports a retryable error.
- The directory contains **Review.json** plus an immutable UUID-named HivePack per revision. Each write locks the directory, rereads the manifest and updates it atomically. A publication writes its archive before adding it to the manifest.
- Keep these files together. Back up the whole directory. Shared history grows with every distinct revision. The manifest is limited to 8 MiB. Start a new review in another folder when it becomes full.
- Tests use temporary local directories with separate clients. Behavior on a particular NAS, file-sharing protocol or offline service needs validation on that system.

Run `swift test --filter Review` for merging, history, stale bases, competing publishers, replies, conflict handling and damaged archives.
