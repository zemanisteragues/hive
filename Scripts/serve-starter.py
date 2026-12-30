"""Serve the animation editor or the web starter on loopback."""
import errno
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys


def serve(port, command="web"):
    directory, entry = {"web": ("Examples", "Web/"), "studio": ("Studio", "")}[command]
    root = Path(__file__).resolve().parents[1] / directory
    handler = partial(SimpleHTTPRequestHandler, directory=str(root))
    try:
        server = ThreadingHTTPServer(("127.0.0.1", port), handler)
    except OSError as error:
        if error.errno == errno.EADDRINUSE:
            alternate = 8000 if port == 8100 else 8100
            sys.exit(f"Port {port} is in use. Try ./hive {command} {alternate} or stop the existing server.")
        sys.exit(f"Could not start the local server on port {port}. {error.strerror}")
    with server:
        print(f"Open http://127.0.0.1:{server.server_port}/{entry} in a browser. Press Control-C to stop.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("Server stopped.")


if __name__ == "__main__":
    serve(int(sys.argv[1]), sys.argv[2] if len(sys.argv) > 2 else "web")
