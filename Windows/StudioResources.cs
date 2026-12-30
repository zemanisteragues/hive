using System;
using System.IO;
using Microsoft.Web.WebView2.Core;

namespace HiveStudio;

// The HTTPS origin is private to this control. There is no network listener,
// filesystem URL, shared secret, or JavaScript bridge into Windows.
internal static class StudioResources
{
    internal const string Home = "https://studio.hive.invalid/";

    private const string Policy = "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; " +
        "font-src 'self'; img-src 'self' data: blob:; connect-src 'self' blob:; worker-src 'self' blob:; " +
        "base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

    internal static void Install(CoreWebView2 core)
    {
        core.Settings.AreHostObjectsAllowed = false;
        core.Settings.IsWebMessageEnabled = false;
        core.Settings.AreBrowserAcceleratorKeysEnabled = false;
        core.Settings.AreDevToolsEnabled = false;
        core.Settings.IsGeneralAutofillEnabled = false;
        core.Settings.IsPasswordAutosaveEnabled = false;
        core.Settings.AreDefaultContextMenusEnabled = false;
        core.Settings.IsStatusBarEnabled = false;
        core.Settings.IsSwipeNavigationEnabled = false;
        core.Settings.IsBuiltInErrorPageEnabled = false;

        core.NavigationStarting += (_, e) => e.Cancel = e.Uri != Home;
        core.FrameNavigationStarting += (_, e) => e.Cancel = true;
        core.NewWindowRequested += (_, e) => e.Handled = true;
        core.PermissionRequested += (_, e) =>
        {
            // Successive exports (and renders which outlast a user gesture)
            // still go through EditorWindow's source, format and picker checks.
            // Permit only the embedded editor to request another download.
            e.SavesInProfile = false;
            bool exports = e.PermissionKind == CoreWebView2PermissionKind.MultipleAutomaticDownloads &&
                core.Source == Home && Uri.TryCreate(e.Uri, UriKind.Absolute, out var requester) &&
                requester.AbsoluteUri == Home;
            e.State = exports ? CoreWebView2PermissionState.Allow : CoreWebView2PermissionState.Deny;
        };
        core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.All);
        core.WebResourceRequested += (_, e) => Resolve(core.Environment, e);
    }

    private static void Resolve(CoreWebView2Environment environment, CoreWebView2WebResourceRequestedEventArgs e)
    {
        var url = e.Request.Uri;
        // Blob URLs are produced by the editor for local image previews and downloads.
        if (url.StartsWith("blob:" + Home, StringComparison.Ordinal) ||
            url.StartsWith("data:image/", StringComparison.Ordinal)) return;

        if (e.Request.Method == "GET" && url.StartsWith(Home, StringComparison.Ordinal))
        {
            var path = url == Home ? "index.html" : url.Substring(Home.Length);
            var type = Path.GetExtension(path) switch
            {
                ".html" => "text/html; charset=utf-8",
                ".js" => "text/javascript; charset=utf-8",
                ".css" => "text/css; charset=utf-8",
                ".svg" => "image/svg+xml",
                ".png" => "image/png",
                ".woff2" => "font/woff2",
                _ => null
            };
            // Exact manifest names only. A URI can never select an OS path.
            var content = typeof(StudioResources).Assembly.GetManifestResourceStream("studio/" + path);
            if (type != null && content != null)
            {
                e.Response = environment.CreateWebResourceResponse(content, 200, "OK",
                    "Content-Type: " + type + "\r\nCache-Control: no-store\r\n" +
                    "X-Content-Type-Options: nosniff\r\nContent-Security-Policy: " + Policy);
                return;
            }
            content?.Dispose();
        }
        e.Response = environment.CreateWebResourceResponse(Stream.Null, 404, "Not Found", "Cache-Control: no-store");
    }
}
