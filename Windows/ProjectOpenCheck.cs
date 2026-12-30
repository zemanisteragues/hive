using System;
using System.IO;

namespace HiveStudio;

internal static class ProjectOpenCheck
{
    internal static void Run(string folder)
    {
        var path = Path.Combine(folder, "Quoted ' sample & animation.hive");
        File.WriteAllText(path, "version one");
        var source = new ProjectOpen(path);
        File.WriteAllText(path, "version two");
        var target = source.SaveTarget("document");
        string staged = target.StagingPath();
        File.WriteAllText(staged, "edit");
        bool conflict = false;
        try { target.Commit(staged, new FileInfo(staged).Length); }
        catch (IOException) { conflict = true; }
        finally { ProjectFile.RemoveStage(staged); }
        if (!conflict || File.ReadAllText(path) != "version two")
            throw new IOException("An external edit during project opening was not protected.");

        var packed = path + "pack";
        File.Copy(path, packed);
        if (new ProjectOpen(packed).SaveTarget("document") != null)
            throw new IOException("An imported HivePack must require a new destination.");
        using (var large = File.Create(path)) large.SetLength(9 * 1024 * 1024);
        AssertRejected(path);
        AssertRejected(path + ".exe");
        var missing = path + ".missing.hive";
        try { _ = new ProjectOpen(missing); }
        catch (FileNotFoundException) { return; }
        throw new IOException("The missing project was accepted.");
    }

    private static void AssertRejected(string path)
    {
        try { _ = new ProjectOpen(path); }
        catch (InvalidDataException) { return; }
        throw new IOException("An invalid path or oversized file was accepted.");
    }
}
