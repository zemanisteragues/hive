using System;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Web.WebView2.Core;

namespace HiveStudio;

// Exercises the same WebView, offline assets and download handler as an editor session.
// Only the save dialog is bypassed, always inside a fresh private test folder.
internal sealed class InstallationCheck
{
    internal string Folder { get; } = Path.Combine(Path.GetTempPath(), "HiveStudio-" + Guid.NewGuid().ToString("N"));
    internal TaskCompletionSource<string> Saved { get; private set; } =
        new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);

    internal static Task WaitForEditor(CoreWebView2 core) =>
        WaitFor(core, "document.body?.dataset.ready === 'true'", "The offline editor did not start.");

    internal async Task Run(CoreWebView2 core, Func<string, Task<bool>> open)
    {
        await WaitFor(core, "!!document.querySelector('#scene [data-layer]')",
            "Local editor scripts did not load the example.");
        await core.ExecuteScriptAsync("document.querySelector('#play').click()");
        await WaitFor(core, "document.querySelector('#play').getAttribute('aria-pressed') === 'true'" +
            " && document.querySelector('#scrub').valueAsNumber > 0", "Playback did not advance.");
        await core.ExecuteScriptAsync("document.querySelector('#play').click()");
        const string count = "document.querySelectorAll('#scene [data-layer]').length";
        int initial = int.Parse(await core.ExecuteScriptAsync(count));
        await core.ExecuteScriptAsync("document.querySelector('#add-rect').click()");
        await WaitFor(core, count + " > " + initial + " && document.body.dataset.dirty === 'true'",
            "The rectangle did not appear or the editor failed to record the change.");
        await core.ExecuteScriptAsync("document.querySelector('#add-key').click()");
        await WaitFor(core, "!!document.querySelector('#rows .chosen [data-frame]')", "No position key appeared.");
        await core.ExecuteScriptAsync("document.querySelector('#save').click()");
        if (await Task.WhenAny(Saved.Task, Task.Delay(15000)) != Saved.Task)
            throw new TimeoutException("No .hive file reached the Windows download handler.");

        string path = await Saved.Task;
        if (path != Path.Combine(Folder, "Saved.hive"))
            throw new IOException("Unexpected project download path.");
        await WaitFor(core, "document.body.dataset.dirty === 'false' && !document.body.dataset.saveToken",
            "The editor did not acknowledge the saved revision.");
        var project = new JavaScriptSerializer().Deserialize<Project>(File.ReadAllText(path));
        if (project?.version != 1 || project.boards?.Length != 1 || project.boards[0].layers?.Length != initial + 1)
            throw new InvalidDataException("The exported project did not include the edit.");
        var board = project.boards[0];
        var added = board.layers[initial];
        if (added.type != "rect" || !Array.Exists(board.clips[0].tracks, track =>
                track.layerId == added.id && track.prop == "x" && track.keys?.Length > 0))
            throw new InvalidDataException("Missing rectangle or keyframe in the saved project.");
        string previous = await core.ExecuteScriptAsync("document.body.dataset.documentId");
        if (!await open(path) ||
            await core.ExecuteScriptAsync("document.body.dataset.documentId") == previous ||
            await core.ExecuteScriptAsync(count) != (initial + 1).ToString())
            throw new IOException("Native project opening failed to restore the edited scene.");
        ProjectFileCheck.Run(Folder);
        ProjectOpenCheck.Run(Folder);
        await CheckExport(core, "png", new byte[]{137,80,78,71});
        await CheckExport(core, "svg", new byte[]{60,115,118,103});
        await CheckExport(core, "gif", new byte[]{71,73,70,56});
        Console.WriteLine("PASS Hive Studio played, saved, reopened the project and exported PNG, SVG and GIF.");
    }

    private async Task CheckExport(CoreWebView2 core, string extension, byte[] header)
    {
        Saved = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        if (extension == "gif")
        {
            await core.ExecuteScriptAsync("""
                (() => {
                  const button = id => document.getElementById(id).click();
                  button('new');
                  const form = document.querySelector('#settings form');
                  form.elements.width.value = 128;
                  form.elements.height.value = 96;
                  form.elements.duration.value = 6;
                  form.requestSubmit();
                  button('add-rect');
                  button('movie');
                  document.getElementById('movie-format').value = 'gif';
                  button('movie-submit');
                })()
                """);
        }
        else await core.ExecuteScriptAsync("document.getElementById('" + extension + "').click()");
        var saved = Saved.Task;
        if (await Task.WhenAny(saved, Task.Delay(20000)) != saved)
        {
            var status = await core.ExecuteScriptAsync(
                "['message','media-status'].map(id => document.getElementById(id).textContent)");
            throw new TimeoutException("No Windows " + extension + " export completed. " + status);
        }
        string path = await saved;
        if (path != Path.Combine(Folder, "Saved." + extension)) throw new IOException("Unexpected export path.");
        using var stream = File.OpenRead(path);
        foreach (byte expected in header)
            if (stream.ReadByte() != expected) throw new IOException("Invalid " + extension + " export.");
    }

    private static async Task WaitFor(CoreWebView2 core, string expression, string message)
    {
        for (int attempt = 0; attempt < 150; attempt++)
        {
            await Task.Delay(100);
            if (core.Source == StudioResources.Home && await core.ExecuteScriptAsync(expression) == "true") return;
        }
        throw new TimeoutException(message);
    }

    internal void CleanUp()
    {
        // The WebView2 browser can keep its profile open briefly after disposal.
        for (int attempt = 0; attempt < 20 && Directory.Exists(Folder); attempt++)
        {
            try { Directory.Delete(Folder, true); }
            catch (IOException) { System.Threading.Thread.Sleep(100); }
            catch (UnauthorizedAccessException) { break; }
        }
    }

    private sealed class Project
    {
        public int version { get; set; }
        public Board[] boards { get; set; }
    }

    private sealed class Board
    {
        public Layer[] layers { get; set; }
        public Clip[] clips { get; set; }
    }

    private sealed class Layer
    {
        public string id { get; set; }
        public string type { get; set; }
    }

    private sealed class Clip
    {
        public Track[] tracks { get; set; }
    }

    private sealed class Track
    {
        public string prop { get; set; }
        public string layerId { get; set; }
        public object[] keys { get; set; }
    }
}
