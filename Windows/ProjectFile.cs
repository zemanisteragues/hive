using System;
using System.IO;
using System.Security.Cryptography;

namespace HiveStudio;

// The picker authorizes one path and one existing revision of that file.
// Only a successful commit becomes the destination of the next Ctrl+S.
internal sealed class ProjectFile
{
    internal string DocumentId { get; }
    internal string Destination { get; }
    private readonly string revision;

    private ProjectFile(string documentId, string destination, string revision)
    {
        DocumentId = documentId;
        Destination = destination;
        this.revision = revision;
    }

    internal static ProjectFile Select(string documentId, string destination) =>
        new(documentId, destination, ExistingRevision(destination));

    // Bind to the exact bytes the renderer accepted, even when another
    // program edited the source while the confirmation dialog was open.
    internal static ProjectFile FromOpen(string documentId, string path, byte[] bytes)
    {
        using var input = new MemoryStream(bytes, writable: false);
        return new ProjectFile(documentId, path, Digest(input));
    }

    internal string StagingPath() => Path.Combine(Path.GetDirectoryName(Destination),
        ".hive-stage-" + Guid.NewGuid().ToString("N") + ".hive");

    private static string ExistingRevision(string path)
    {
        try
        {
            using var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            return Digest(input);
        }
        catch (FileNotFoundException) { return null; }
    }

    private static string Digest(Stream stream)
    {
        using var hash = SHA256.Create();
        return Convert.ToBase64String(hash.ComputeHash(stream));
    }

    // Called off the UI thread. Keep staging, destination and backup on the
    // same volume. Do not fall back to truncating the original on a share
    // that doesn't support atomic replacement.
    internal ProjectFile Commit(string staged, long bytesReceived)
    {
        string updated;
        using (var data = new FileStream(staged, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
        {
            if (data.Length == 0 || data.Length != bytesReceived)
                throw new IOException("The downloaded project was incomplete.");
            data.Flush(true);
            updated = Digest(data);
        }

        // Serialize Hive writers across windows, processes and shared folders.
        // CreateNew never opens or removes another writer's lock file.
        using var gate = new FileStream(Destination + ".lock", FileMode.CreateNew, FileAccess.Write,
            FileShare.None, 1, FileOptions.DeleteOnClose);
        if (ExistingRevision(Destination) != revision)
            throw new IOException("This project changed on disk. Use Save As to keep a separate copy.");
        if (revision == null)
            File.Move(staged, Destination);
        else
            File.Replace(staged, Destination, Destination + ".bak");
        return new ProjectFile(DocumentId, Destination, updated);
    }

    internal static void RemoveStage(string staged)
    {
        try { File.Delete(staged); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
