#!/usr/bin/env python3
"""Check a real SwiftPM client and the onboarding commands from outside the checkout."""
import argparse
import json
import platform
from pathlib import Path
import re
import socket
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "hive"
STARTER = ROOT / "Examples/Starter"
PIP = ROOT / "Examples/Pip/Pip.hivepack"


def run(folder, *args, failure=False):
    result = subprocess.run(
        args, cwd=folder, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=360
    )
    if (failure and result.returncode not in (1, 2)) or (not failure and result.returncode != 0):
        raise RuntimeError(f"{args} returned {result.returncode}\n{result.stdout}\n{result.stderr}")
    return result.stderr if failure else result.stdout


def expect(text, *phrases):
    for phrase in phrases:
        if phrase not in text:
            raise RuntimeError(f"Expected {phrase!r} in {text!r}")


def typecheck_docs(folder, binary, flags=()):
    # Each block must be self-contained. A preceding block cannot supply missing imports.
    for source, expected in [("README.md", 1), ("Docs/iOS.md", 1), ("Docs/Playback.md", 2)]:
        content = (ROOT / source).read_text(encoding="utf-8")
        blocks = re.findall(r"^```swift\n(.*?)^```$", content, re.MULTILINE | re.DOTALL)
        if len(blocks) != expected:
            raise RuntimeError(f"{source} should contain {expected} standalone Swift examples")
        for index, block in enumerate(blocks, 1):
            snippet = folder / f"{Path(source).stem}-{index}.swift"
            snippet.write_text(block, encoding="utf-8")
            run(folder, "xcrun", "swiftc", "-swift-version", "6", "-typecheck", "-warnings-as-errors",
                "-I", binary / "Modules", "-I", binary / "HiveEngine.build", *flags, snippet)
        print(f"PASS {source} ({len(blocks)} Swift code blocks checked)")


def check(folder):
    if (STARTER / "Sources/HiveStarter/Pip.hivepack").read_bytes() != PIP.read_bytes():
        raise RuntimeError("Refresh the starter asset from Examples/Pip/Pip.hivepack")
    expect(run(folder, CLI, "help"), "./hive check", "./hive inspect", "./hive web", "./hive studio")
    expect(run(folder, CLI, "doctor"), "Ready for native")
    expect(run(folder, CLI, "doctor", "web"), "Ready to serve")
    expect(run(folder, CLI, "doctor", "wat", failure=True), "./hive doctor")
    expect(run(folder, CLI, "web", "65536", failure=True), "port")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        sock.listen()
        port = str(sock.getsockname()[1])
        expect(run(folder, CLI, "web", port, failure=True), f"Port {port} is in use.", "./hive web")
        expect(run(folder, CLI, "studio", port, failure=True), f"Port {port} is in use.", "./hive studio")
    expect(run(folder, CLI, "inspect", failure=True), "FILE")
    expect(run(folder, CLI, "inspect", "missing.hive", failure=True), "readable")
    output = run(folder, CLI, "check")
    expect(output, "PASS HiveKit", "Hello → Hop → Hello")
    print(output.strip())
    path = folder / "Pip in a folder.hivepack"
    path.write_bytes(PIP.read_bytes())
    result = run(folder, CLI, "inspect", path.name)
    expect(result, 'Selected "Pip"', '"Hello", "Hop", "Listen"', 'player.fire("Jump")',
           'player.set("Hover", to: 1)')
    expect(run(folder, CLI, "inspect", path, "pip", failure=True), "Unknown artboard", '"Pip"')
    if path.read_bytes() != PIP.read_bytes():
        raise RuntimeError("Inspect modified a project")
    original = json.loads((ROOT / "Tests/HiveTests/Fixtures/Projects/Legacy.hive").read_text())
    original["boards"].append(dict(original["boards"][0], id="second", name="Second scene"))
    path = folder / "Multiple boards.hive"
    path.write_text(json.dumps(original))
    expect(run(folder, CLI, "inspect", path.name, "Second scene"),
           'Artboards "First", "Second scene"', 'Selected "Second scene"', "No inputs")
    path.write_bytes(b"broken JSON")
    expect(run(folder, CLI, "inspect", path, failure=True), "Expected valid Hive JSON")
    print("PASS Command help, setup, project inspection, exact names and failure messages")
    binary = Path(run(folder, "swift", "build", "--package-path", STARTER, "--show-bin-path").strip())
    typecheck_docs(folder, binary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios", action="store_true", help="Typecheck against Scripts/check-ios.sh output")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="Hive docs ") as temp:
        folder = Path(temp)
        if args.ios:
            target = f"{platform.machine()}-apple-ios17.0-simulator"
            sdk = run(ROOT, "xcrun", "--sdk", "iphonesimulator", "--show-sdk-path").strip()
            binary = Path(run(ROOT, "swift", "build", "--triple", target, "--sdk", sdk, "--show-bin-path").strip())
            typecheck_docs(folder, binary, ["-sdk", sdk, "-target", target])
        else:
            check(folder)
