"""Build a portable Windows x64 preview using the current Studio sources."""
import hashlib
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

HOST = Path(__file__).resolve().parent
ROOT = HOST.parent
STUDIO = ROOT / "Studio"
OUTPUT = ROOT / "dist"
ARCHIVE = "Hive-Windows-x64-preview.zip"
APP = "Hive Studio/"
LOADER = "runtimes/win-x64/native/WebView2Loader.dll"


def require(value, message):
    if not value:
        raise ValueError(message)


def check_x64(data, name):
    require(data.startswith(b"MZ"), f"{name} is not a Windows binary")
    offset = struct.unpack_from("<I", data, 0x3C)[0]
    require(data[offset:offset + 6] == b"PE\0\0\x64\x86", f"Expected x64 for {name}")


def verify(archive):
    """Check the actual ZIP, including each source byte and third-party license."""
    with ZipFile(archive) as package:
        require(package.testzip() is None, "Corrupt ZIP")
        expected = {
            "HiveStudio.exe", "HiveStudio.exe.config", LOADER,
            "Microsoft.Web.WebView2.Core.dll", "Microsoft.Web.WebView2.WinForms.dll",
            "Licenses/WebView2-LICENSE.txt", "Licenses/WebView2-NOTICE.txt", "Readme.txt",
        }
        expected.update("Licenses/" + file.name for file in (STUDIO / "assets").glob("*.txt"))
        names = sorted(APP + file for file in expected)
        require(sorted(package.namelist()) == names, "Missing or unexpected files in Windows ZIP")
        exe = package.read(APP + "HiveStudio.exe")
        check_x64(exe, "HiveStudio.exe")
        check_x64(package.read(APP + LOADER), LOADER)
        require(b"/Users/" not in exe and b"\\Users\\" not in exe, "Build machine user path in executable")

        required = ("index.html", "main.js", "styles.css", "assets/hive.svg")
        for path in required:
            require((STUDIO / path).is_file(), f"Missing Studio/{path}")
        for file in STUDIO.rglob("*"):
            if file.suffix.lower() not in {".html", ".js", ".css", ".svg", ".woff2", ".png"}:
                continue
            key = "studio/" + file.relative_to(STUDIO).as_posix()
            data = file.read_bytes()
            require(key.encode() in exe and data and data in exe, f"Missing or outdated embedded {key}")
        for file in (STUDIO / "assets").glob("*.txt"):
            require(file.read_bytes() == package.read(APP + "Licenses/" + file.name),
                    f"Outdated font license {file.name}")


def build():
    OUTPUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".windows-", dir=OUTPUT) as scratch:
        work = Path(scratch)
        binaries = work / "bin"
        subprocess.run(["dotnet", "restore", "HiveStudio.csproj", "--locked-mode"], cwd=HOST, check=True)
        subprocess.run(["dotnet", "build", "HiveStudio.csproj", "-c", "Release", "--no-restore",
                        "--output", str(binaries)], cwd=HOST, check=True)
        bundle = work / ARCHIVE
        with ZipFile(bundle, "w", compression=ZIP_DEFLATED, compresslevel=9) as package:
            for name in ("HiveStudio.exe", "HiveStudio.exe.config", LOADER,
                         "Microsoft.Web.WebView2.Core.dll", "Microsoft.Web.WebView2.WinForms.dll"):
                package.write(binaries / name, APP + name)
            for file in sorted((binaries / "Licenses").glob("*.txt")):
                package.write(file, APP + "Licenses/" + file.name)
            package.write(HOST / "Readme.txt", APP + "Readme.txt")
        verify(bundle)
        checksum = work / (ARCHIVE + ".sha256")
        digest = hashlib.sha256(bundle.read_bytes()).hexdigest()
        checksum.write_bytes(f"{digest}  {ARCHIVE}\n".encode())
        os.replace(bundle, OUTPUT / ARCHIVE)
        os.replace(checksum, OUTPUT / checksum.name)
        print(f"Built and checked {OUTPUT / ARCHIVE}\nSHA-256 {digest}")


if __name__ == "__main__":
    try:
        if len(sys.argv) == 1:
            if not shutil.which("dotnet"):
                sys.exit("Install the .NET 10 SDK or put it on PATH. See Windows/README.md.")
            build()
        elif len(sys.argv) == 3 and sys.argv[1] == "--verify":
            path = Path(sys.argv[2])
            expected = hashlib.sha256(path.read_bytes()).hexdigest()
            require(path.with_suffix(".zip.sha256").read_text().split() == [expected, path.name],
                    "Checksum or ZIP filename mismatch")
            verify(path)
            print(f"Verified {path} against the Studio checkout")
        else:
            sys.exit("Usage: python Windows/package.py [--verify path/to/archive.zip]")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
