// check-storage.ps1 compiles this file against an unchanged copy of ProjectFile.cs.
// These deterministic transfer and revision checks run once per test session,
// independently of the number of cross-process races.
using System.Text;
using HiveStudio;

internal static class ProjectStorageCases
{
    private enum Scenario
    {
        RotateBackup, ReplacedWithIdenticalBytes, SameSizeAndTimestamp, RemovedDestination,
        EmptyDownload, ShortDownload, TrailingBytes, VanishedDownload, ReusedOldRevision
    }

    private static readonly byte[] Original = Encoding.UTF8.GetBytes(new string('a', 65536) + "A");
    private static readonly byte[] External = Encoding.UTF8.GetBytes(new string('a', 65536) + "B");
    private static readonly byte[] Earlier = Encoding.UTF8.GetBytes("earlier revision");
    private static readonly byte[] Edited = Encoding.UTF8.GetBytes("edited Ω");
    private static readonly byte[] Next = Encoding.UTF8.GetBytes("next edit");

    internal static void Run(string folder)
    {
        int passed = 0;
        foreach (var opened in new[] { true, false })
        foreach (var scenario in Enum.GetValues<Scenario>())
        {
            string source = opened ? "FromOpen" : "Select";
            RunCase(source + "-" + scenario, path => ExistingFile(path, opened, scenario));
        }
        RunCase("SaveAs-New", path => FirstSave(path, false));
        RunCase("SaveAs-AnotherWriterCreatedFile", path => FirstSave(path, true));
        Console.WriteLine($"PASS {passed} independent file and download scenarios.");

        void RunCase(string name, Action<string> run)
        {
            var path = Path.Combine(folder, name + ".hive");
            try
            {
                run(path);
                if (File.Exists(path + ".lock") || Directory.EnumerateFiles(folder, ".hive-stage-*").Any())
                    throw new IOException("Stale lock or staged download.");
                passed++;
            }
            catch (Exception ex)
            {
                throw new IOException($"Storage scenario {name} failed. {ex.Message}", ex);
            }
            finally
            {
                File.Delete(path);
                File.Delete(path + ".bak");
            }
        }
    }

    private static void ExistingFile(string path, bool opened, Scenario scenario)
    {
        File.WriteAllBytes(path, Original);
        File.WriteAllBytes(path + ".bak", Earlier);
        var revision = opened
            ? ProjectFile.FromOpen("document", path, File.ReadAllBytes(path))
            : ProjectFile.Select("document", path);

        switch (scenario)
        {
            case Scenario.RotateBackup:
                var nextRevision = Save(revision, Edited);
                AssertPair(path, Edited, Original);
                Save(nextRevision, Next);
                AssertPair(path, Next, Edited);
                break;
            case Scenario.ReplacedWithIdenticalBytes:
                File.Delete(path);
                File.WriteAllBytes(path, Original);
                Save(revision, Edited);
                AssertPair(path, Edited, Original);
                break;
            case Scenario.SameSizeAndTimestamp:
                var before = File.GetLastWriteTimeUtc(path);
                File.WriteAllBytes(path, External);
                File.SetLastWriteTimeUtc(path, before);
                if (File.GetLastWriteTimeUtc(path) != before)
                    throw new IOException("The test volume did not preserve the timestamp.");
                Reject(revision, Edited);
                AssertPair(path, External, Earlier);
                var fresh = ProjectFile.Select("reopened", path);
                Save(fresh, Next);
                AssertPair(path, Next, External);
                break;
            case Scenario.RemovedDestination:
                File.Delete(path);
                Reject(revision, Edited);
                AssertPair(path, null, Earlier);
                break;
            case Scenario.ReusedOldRevision:
                Save(revision, Edited);
                Reject(revision, Next);
                AssertPair(path, Edited, Original);
                break;
            default:
                // Retry using the same revision only after confirming the
                // failed transfer changed neither the original nor its backup.
                switch (scenario)
                {
                    case Scenario.EmptyDownload: Reject(revision, Array.Empty<byte>()); break;
                    case Scenario.ShortDownload: Reject(revision, Edited[..^1], Edited.Length); break;
                    case Scenario.TrailingBytes: Reject(revision, Edited, Edited.Length - 1); break;
                    case Scenario.VanishedDownload: Reject(revision, null, Edited.Length); break;
                    default: throw new InvalidOperationException("Unknown transfer case.");
                }
                AssertPair(path, Original, Earlier);
                Save(revision, Edited);
                AssertPair(path, Edited, Original);
                break;
        }
    }

    private static void FirstSave(string path, bool competing)
    {
        var target = ProjectFile.Select("new", path);
        if (competing)
        {
            File.WriteAllBytes(path, External);
            Reject(target, Edited);
            AssertPair(path, External, null);
        }
        else
        {
            var first = Save(target, Edited);
            AssertPair(path, Edited, null);
            Save(first, Next);
            AssertPair(path, Next, Edited);
        }
    }

    private static ProjectFile Save(ProjectFile target, byte[] bytes)
    {
        var result = Transfer(target, bytes, bytes.Length, false);
        if (result.DocumentId != target.DocumentId || result.Destination != target.Destination)
            throw new IOException("The returned revision no longer points to this document.");
        return result;
    }

    private static void Reject(ProjectFile target, byte[] bytes, long? size = null) =>
        Transfer(target, bytes, size ?? bytes.LongLength, true);

    private static ProjectFile Transfer(ProjectFile target, byte[] bytes, long size, bool expectFailure)
    {
        var staged = target.StagingPath();
        if (bytes != null) File.WriteAllBytes(staged, bytes);
        try
        {
            var saved = target.Commit(staged, size);
            if (expectFailure) throw new InvalidOperationException("An unsafe commit succeeded.");
            return saved;
        }
        catch (IOException) when (expectFailure) { return null; }
        finally { ProjectFile.RemoveStage(staged); }
    }

    private static void AssertPair(string path, byte[] expected, byte[] previous)
    {
        AssertBytes(path, expected);
        AssertBytes(path + ".bak", previous);
    }

    private static void AssertBytes(string path, byte[] bytes)
    {
        bool matches = bytes == null ? !File.Exists(path) : File.ReadAllBytes(path).SequenceEqual(bytes);
        if (!matches) throw new IOException("Unexpected contents for " + Path.GetFileName(path));
    }
}
