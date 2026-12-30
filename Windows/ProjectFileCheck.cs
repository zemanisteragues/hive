using System;
using System.IO;

namespace HiveStudio;

// Exercised by --check-installation inside its own isolated test directory.
internal static class ProjectFileCheck
{
    internal static void Run(string folder)
    {
        var path = Path.Combine(folder, "Test project Ω.hive");
        var first = ProjectFile.Select("first", path);
        var stale = ProjectFile.Select("other", path);
        var saved = Write(first, "v1");
        ExpectConflict(stale, "v1"); // another process created this file first
        var competing = ProjectFile.Select("other", path);
        saved = Write(saved, "v2");
        ExpectConflict(competing, "v2"); // existing file changed by another editor
        if (File.ReadAllText(path + ".bak") != "v1") throw new IOException("Earlier revision was lost.");

        File.WriteAllText(path + ".lock", "other editor");
        ExpectConflict(saved, "v2");
        if (File.ReadAllText(path + ".lock") != "other editor")
            throw new IOException("A competing lock was modified.");
        File.Delete(path + ".lock");
        ExpectConflict(saved, "v2", incomplete: true);
        saved = Write(saved, "v3");
        if (File.ReadAllText(path + ".bak") != "v2") throw new IOException("Backup did not rotate.");

        File.Delete(path);
        ExpectConflict(saved, null); // a missing destination must not be silently recreated
        if (Directory.GetFiles(folder, ".hive-stage-*").Length > 0 || File.Exists(path + ".lock"))
            throw new IOException("Project save left temporary files.");
    }

    private static ProjectFile Write(ProjectFile project, string content, bool incomplete = false)
    {
        string staged = project.StagingPath();
        try
        {
            File.WriteAllText(staged, content);
            var length = new FileInfo(staged).Length;
            return project.Commit(staged, incomplete ? length + 1 : length);
        }
        finally { ProjectFile.RemoveStage(staged); }
    }

    private static void ExpectConflict(ProjectFile project, string expected, bool incomplete = false)
    {
        try { Write(project, "conflicting", incomplete); }
        catch (IOException)
        {
            var actual = File.Exists(project.Destination) ? File.ReadAllText(project.Destination) : null;
            if (actual == expected) return;
            throw new IOException("Failed save modified the destination.");
        }
        throw new IOException("Conflicting or incomplete save was accepted.");
    }
}
