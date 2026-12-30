using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Web.WebView2.Core;

namespace HiveStudio;

// Runs only in the private installation-check profile. The measurement
// process emits a report to redirected stdout and never opens a user's work.
internal static class PerformanceCheck
{
    private const double MiB = 1024 * 1024;
    private static readonly JavaScriptSerializer Json = new() { MaxJsonLength = 16 * 1024 * 1024 };

    internal static async Task Run(CoreWebView2 core)
    {
        using var host = Process.GetCurrentProcess();
        var launched = host.StartTime.ToUniversalTime();
        var readyMs = (DateTime.UtcNow - launched).TotalMilliseconds;
        int duration = Setting("HIVE_BENCH_SECONDS", 60, 10, 3600);
        int layers = Setting("HIVE_BENCH_LAYERS", 240, 50, 500);
        var app = typeof(PerformanceCheck).Assembly;
        using var source = new StreamReader(app.GetManifestResourceStream("HiveStudio.PerformanceProbe.js"));
        if (core.Source != StudioResources.Home || await core.ExecuteScriptAsync(source.ReadToEnd()) != "true")
            throw new IOException("Unable to install the Windows performance probe.");
        await Wait(core, "ready");
        var context = Json.DeserializeObject(await core.ExecuteScriptAsync("window.hivePerformance.context()"));
        var settledMs = (DateTime.UtcNow - launched).TotalMilliseconds;
        await Task.Delay(3000);
        var idle = await Measure(core, 10);
        var standard = await Scene(core, 24, 10);
        var heavy = await Scene(core, layers, duration);
        Console.WriteLine(Json.Serialize(new {
            schema = 1,
            appVersion = app.GetName().Version.ToString(3),
            webView2 = core.Environment.BrowserVersionString,
            logicalProcessors = Environment.ProcessorCount,
            launchedUtc = launched.ToString("O"),
            freshProfile = true,
            processStartToReadyMs = readyMs,
            processStartToFontsAndTwoCallbacksMs = settledMs,
            context, idle, standard, heavy,
            displayVerified = false,
            interpretation = "SVG transform changes and animation callbacks only. Displayed frame rate is unverified."
        }));
    }

    private static int Setting(string key, int fallback, int min, int max)
    {
        string raw = Environment.GetEnvironmentVariable(key);
        if (String.IsNullOrEmpty(raw)) return fallback;
        if (!int.TryParse(raw, out var value) || value < min || value > max)
            throw new ArgumentException("Invalid setting " + key);
        return value;
    }

    private static async Task Wait(CoreWebView2 core, string expected)
    {
        var timeout = Stopwatch.StartNew();
        while (timeout.Elapsed.TotalSeconds < 30)
        {
            var status = Json.Deserialize<string>(await core.ExecuteScriptAsync("window.hivePerformance.status"));
            if (status == expected) return;
            if (status != "loading") throw new IOException("Performance probe failed. " + status);
            await Task.Delay(50);
        }
        throw new TimeoutException("Keep the editor visible during the performance check.");
    }

    private static async Task<object> Scene(CoreWebView2 core, int count, int seconds)
    {
        await core.ExecuteScriptAsync("window.hivePerformance.prepare(" + count + ")");
        await Wait(core, "playing");
        await Task.Delay(3000); // scene construction and initial compilation are outside the sample
        if (await core.ExecuteScriptAsync("window.hivePerformance.start()") != "true")
            throw new IOException("Playback was interrupted. Leave the editor visible.");
        var processes = await Measure(core, seconds);
        var frames = Json.DeserializeObject(await core.ExecuteScriptAsync("window.hivePerformance.finish()"));
        if (frames == null) throw new IOException("Playback was interrupted. Leave the editor visible.");
        return new { processes, frames };
    }

    // GetProcessInfos includes all WebView2 processes for this isolated
    // environment except the crash reporter. A changing process set makes a
    // CPU delta incomplete. Keep that observation in the report but flag it.
    private sealed class Sample
    {
        internal readonly Dictionary<int, string> Processes = new();
        internal readonly Dictionary<int, double> Cpu = new();
        internal readonly double PrivateMiB;

        internal Sample(CoreWebView2 core)
        {
            using var host = Process.GetCurrentProcess();
            Processes[host.Id] = "Studio";
            foreach (var info in core.Environment.GetProcessInfos())
                Processes[info.ProcessId] = info.Kind.ToString();
            if (Processes.Count < 2) throw new IOException("WebView2 process list unavailable.");
            foreach (int pid in Processes.Keys)
            {
                using var process = Process.GetProcessById(pid);
                Cpu[pid] = process.TotalProcessorTime.TotalMilliseconds;
                PrivateMiB += process.PrivateMemorySize64 / MiB;
            }
        }
    }

    private static async Task<object> Measure(CoreWebView2 core, int seconds)
    {
        var utc = DateTime.UtcNow;
        var previous = new Sample(core);
        var known = new Dictionary<int, string>(previous.Processes);
        double start = previous.PrivateMiB, peak = start, cpu = 0;
        var samples = new List<object>();
        bool stable = true;
        var watch = Stopwatch.StartNew();
        for (int i = 1; i <= seconds; i++)
        {
            await Task.Delay(Math.Max(1, i * 1000 - (int)watch.ElapsedMilliseconds));
            var current = new Sample(core);
            if (current.Processes.Count != previous.Processes.Count) stable = false;
            foreach (var pair in current.Cpu)
            {
                known[pair.Key] = current.Processes[pair.Key];
                if (previous.Cpu.TryGetValue(pair.Key, out double before) && pair.Value >= before)
                    cpu += pair.Value - before;
                else stable = false;
            }
            peak = Math.Max(peak, current.PrivateMiB);
            samples.Add(new { elapsedMs = watch.ElapsedMilliseconds, privateMiB = current.PrivateMiB, cpuMs = cpu });
            previous = current;
        }
        double elapsed = watch.Elapsed.TotalMilliseconds;
        return new
        {
            startedUtc = utc.ToString("O"), elapsedMs = elapsed,
            processes = known.Select(p => new { pid = p.Key, kind = p.Value }).ToArray(),
            stableProcessSet = stable, cpuMs = cpu,
            cpuPercentOfMachine = 100 * cpu / elapsed / Environment.ProcessorCount,
            cpuPercentOfOneCore = 100 * cpu / elapsed,
            initialPrivateMiB = start, peakPrivateMiB = peak,
            endPrivateMiB = previous.PrivateMiB, growthMiB = previous.PrivateMiB - start,
            samples
        };
    }
}
