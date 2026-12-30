using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

namespace HiveStudio;

// Only files selected by the user or received from Windows enter this list.
// Paths stay on the native side, outside the WebView's origin and profile.
internal sealed class RecentProjects
{
    private const int Maximum = 8;
    private readonly string file;

    internal RecentProjects(string folder) => file = Path.Combine(folder, "recent-projects.txt");

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern void SHAddToRecentDocs(uint flags, [MarshalAs(UnmanagedType.LPWStr)] string path);

    internal List<string> Read()
    {
        var paths = new List<string>();
        try
        {
            using var input = new StreamReader(file);
            if (input.BaseStream.Length > 1024 * 1024) return paths;
            string path;
            while (paths.Count < Maximum && (path = input.ReadLine()) != null)
                if (path.Length > 0 && path.Length < 32768 &&
                    path.IndexOfAny(Path.GetInvalidPathChars()) < 0 && Path.IsPathRooted(path))
                    paths.Add(path);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return paths;
    }

    internal void Remember(string path)
    {
        // SHARD_PATHW lets Windows populate Recent Documents and Jump Lists
        // according to the user's file associations and privacy settings.
        SHAddToRecentDocs(3, path);
        Update(path);
    }

    internal void Clear() => Update(null);

    private void Update(string path)
    {
        // Losing an MRU update must not turn a successful project save into
        // an unsuccessful one. Serialize updates from independent windows.
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            using var gate = new FileStream(file + ".lock", FileMode.CreateNew, FileAccess.Write,
                FileShare.None, 1, FileOptions.DeleteOnClose);
            if (path == null)
            {
                File.Delete(file);
                return;
            }
            var entries = Read();
            entries.RemoveAll(entry => String.Equals(entry, path, StringComparison.OrdinalIgnoreCase));
            entries.Insert(0, path);
            if (entries.Count > Maximum) entries.RemoveRange(Maximum, entries.Count - Maximum);
            string temp = file + "." + Guid.NewGuid().ToString("N");
            try
            {
                File.WriteAllLines(temp, entries);
                if (File.Exists(file)) File.Replace(temp, file, null);
                else File.Move(temp, file);
            }
            finally { File.Delete(temp); }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
