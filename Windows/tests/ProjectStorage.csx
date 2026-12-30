// Compiled as Program.cs with the production ProjectFile.cs by check-storage.ps1.
using System.Diagnostics;
using System.Text;
using HiveStudio;

const string name = "Test document Ω.hive";
const int rejected = 11;
if (args.Length == 3 && args[0] == "--writer")
    return Write(args[1], args[2]);
if (args.Length != 2 || !Directory.Exists(args[0]) ||
    !int.TryParse(args[1], out var rounds) || rounds is < 1 or > 50)
    throw new ArgumentException("Expected existing test parent and round count.");

var folder = Path.Combine(Path.GetFullPath(args[0]), "HiveStorage-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(folder);
var path = Path.Combine(folder, name);
var backup = path + ".bak";
var gate = path + ".lock";
try
{
    string current = "original";
    File.WriteAllBytes(path, Revision(current));
    for (int i = 1; i <= rounds; i++)
    {
        var left = "left-" + i;
        var right = "right-" + i;
        var results = await Compete(new[] { left, right }, () => { });
        if (results.Count(code => code == 0) != 1 || results.Count(code => code == rejected) != 1)
            throw new IOException("Expected exactly one winner and one rejected commit.");
        AssertRevision(backup, current);
        current = results[0] == 0 ? left : right;
        AssertRevision(path, current);
        AssertClean();
        Console.WriteLine($"Round {i}: {current} committed, predecessor preserved.");
    }

    var predecessor = File.ReadAllBytes(backup);
    // Simulate an independent process already owning the destination lock.
    using (var owned = new FileStream(gate, FileMode.CreateNew, FileAccess.Write, FileShare.Read))
    {
        owned.Write(Revision("owner"));
        owned.Flush(true);
        AssertRejected(await Compete(new[] { "blocked" }, () => { }));
    }
    AssertRevision(gate, "owner");
    File.Delete(gate);
    AssertRevision(path, current);

    // Delete after the writer has selected the original and staged its edit.
    AssertRejected(await Compete(new[] { "deleted" }, () => File.Delete(path)));
    if (File.Exists(path)) throw new IOException("A deleted project was recreated.");
    if (!File.ReadAllBytes(backup).SequenceEqual(predecessor))
        throw new IOException("A failed commit changed the backup.");
    AssertClean();
    Console.WriteLine("PASS concurrent commits, rolling backups, independent lock and deletion conflict.");
    ProjectStorageCases.Run(folder);
    return 0;
}
finally
{
    // Remove only the synthetic project and backup. Never recursively delete a
    // shared test directory or remove a competing process's lock.
    File.Delete(path);
    File.Delete(backup);
    Directory.Delete(folder, recursive: false);
}

static byte[] Revision(string label) => Encoding.UTF8.GetBytes(label + "\n" + new string('.', 65536));

static void AssertRevision(string file, string expected)
{
    if (!File.ReadAllBytes(file).SequenceEqual(Revision(expected)))
        throw new IOException("Unexpected or torn revision in " + Path.GetFileName(file));
}

static void AssertRejected(int[] codes)
{
    if (codes.Length != 1 || codes[0] != rejected) throw new IOException("The write should have been rejected.");
}

void AssertClean()
{
    if (File.Exists(gate) || Directory.EnumerateFiles(folder, ".hive-stage-*").Any())
        throw new IOException("An unexpected staging or lock file remains.");
}

async Task<int[]> Compete(string[] labels, Action beforeCommit)
{
    var children = new List<Process>();
    using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(30));
    try
    {
        foreach (var label in labels)
        {
            var start = new ProcessStartInfo(Environment.ProcessPath) {
                UseShellExecute = false, RedirectStandardInput = true, RedirectStandardOutput = true
            };
            if (Path.GetFileNameWithoutExtension(Environment.ProcessPath).Equals("dotnet",StringComparison.OrdinalIgnoreCase))
                start.ArgumentList.Add(typeof(Program).Assembly.Location);
            start.ArgumentList.Add("--writer");
            start.ArgumentList.Add(folder);
            start.ArgumentList.Add(label);
            children.Add(Process.Start(start));
        }
        // A pipe barrier ensures both writers observed the same destination
        // revision and both staging files exist before either is released.
        foreach (var child in children)
            if (await child.StandardOutput.ReadLineAsync(deadline.Token) != "staged")
                throw new IOException("A writer did not reach the staging barrier.");
        beforeCommit();
        foreach (var child in children) child.StandardInput.WriteLine("commit");
        await Task.WhenAll(children.Select(p => p.WaitForExitAsync(deadline.Token)));
        return children.Select(p => p.ExitCode).ToArray();
    }
    finally
    {
        foreach (var child in children)
        {
            if (!child.HasExited)
            {
                child.StandardInput.Close();
                if (!child.WaitForExit(2000)) child.Kill();
            }
            child.Dispose();
        }
    }
}

static int Write(string directory, string label)
{
    string folderName = Path.GetFileName(directory);
    if (!folderName.StartsWith("HiveStorage-", StringComparison.Ordinal) ||
        !Guid.TryParseExact(folderName.Substring("HiveStorage-".Length), "N", out _))
        throw new ArgumentException("Expected isolated test directory.");
    var revision = ProjectFile.Select(label, Path.Combine(directory, name));
    var staged = revision.StagingPath();
    try
    {
        byte[] payload = Revision(label);
        File.WriteAllBytes(staged, payload);
        Console.WriteLine("staged");
        if (Console.ReadLine() != "commit") return 2;
        try { revision.Commit(staged, payload.Length); }
        catch (IOException ex) when (ex.Message.StartsWith("This project changed on disk", StringComparison.Ordinal) ||
                                     (ex.HResult & 65535) is 17 or 32 or 80 or 183)
        {
            return rejected;
        }
        return 0;
    }
    finally { ProjectFile.RemoveStage(staged); }
}
