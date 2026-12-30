using System;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Web.WebView2.Core;

namespace HiveStudio;

internal sealed class ProjectOpen
{
    // Mirrors Studio/model.js limits.fileBytes, including the HivePack envelope.
    private const int Limit = 8 * 1024 * 1024 + 65536;
    private readonly byte[] bytes;
    internal string SourcePath { get; }

    internal ProjectOpen(string requested)
    {
        var path = Path.GetFullPath(requested);
        string extension = Path.GetExtension(path).ToLowerInvariant();
        if (extension is not (".hive" or ".hivepack") ||
            path.StartsWith(@"\\.\", StringComparison.Ordinal) ||
            path.StartsWith(@"\\?\", StringComparison.Ordinal) ||
            path.IndexOf(':', 2) != -1)
            throw new InvalidDataException("Select a .hive or .hivepack project.");
        SourcePath = path;
        using var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        long length = input.Length;
        if (length <= 0 || length > Limit)
            throw new InvalidDataException("The project is empty or exceeds Studio’s file size limit.");
        using var reader = new BinaryReader(input);
        bytes = reader.ReadBytes((int)length);
        if (bytes.Length != length) throw new EndOfStreamException("The project changed during opening.");
    }

    internal ProjectFile SaveTarget(string documentId) =>
        SourcePath.EndsWith(".hive", StringComparison.OrdinalIgnoreCase)
            ? ProjectFile.FromOpen(documentId, SourcePath, bytes)
            : null; // A HivePack is imported. Save its editable copy as a separate .hive.

    internal async Task<string> Send(CoreWebView2 core)
    {
        // The only interpolated values are random hex and base64. Never evaluate
        // a project name, path or contents as script. Bounded chunks also avoid
        // sending one multi-megabyte JavaScript string through the COM boundary.
        string token = Guid.NewGuid().ToString("N");
        const int chunk = 192 * 1024; // multiple of 3, only the last chunk has padding
        if (core.Source != StudioResources.Home) throw new IOException("Editor unavailable.");
        await core.ExecuteScriptAsync("window.hiveIncoming = []; true");
        for (int offset = 0; offset < bytes.Length; offset += chunk)
        {
            var data = Convert.ToBase64String(bytes, offset, Math.Min(chunk, bytes.Length - offset));
            if (core.Source != StudioResources.Home ||
                await core.ExecuteScriptAsync("window.hiveIncoming.push('" + data + "'); true") != "true")
                throw new IOException("Could not transfer this project to the editor.");
        }
        await core.ExecuteScriptAsync(
            "(() => {const base64=window.hiveIncoming.join(''); delete window.hiveIncoming; " +
            "window.dispatchEvent(new CustomEvent('hive-open-project',{detail:{base64,token:'" + token + "'}}))})()");

        // Poll for this exact request. JavaScript can take time to unpack the file
        // or ask about unsaved edits. No page-to-native message bridge is enabled.
        var json = new JavaScriptSerializer();
        for (int attempt = 0; attempt < 480; attempt++)
        {
            var result = await core.ExecuteScriptAsync(
                "((d) => [d.openResult,d.openDocumentId,d.documentId])(document.body.dataset)");
            var fields = json.Deserialize<string[]>(result);
            if (fields?.Length == 3 && fields[0]?.StartsWith(token + ":", StringComparison.Ordinal) == true)
            {
                if (fields[0] != token + ":ok" || fields[1] != fields[2]) return null;
                if (Guid.TryParseExact(fields[1], "N", out var id)) return id.ToString("N");
                throw new InvalidDataException("Invalid project acknowledgement.");
            }
            await Task.Delay(250);
        }
        throw new TimeoutException("Project opening timed out. Verify the current project before saving.");
    }
}
