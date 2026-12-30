"""Build a portable Windows x64 or ARM64 preview using the current Studio sources."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
from zipfile import ZIP_DEFLATED, BadZipFile, ZipFile

HOST = Path(__file__).resolve().parent
ROOT = HOST.parent
STUDIO = ROOT / "Studio"
OUTPUT = ROOT / "dist"
VERSION = (HOST / "VERSION").read_text().strip()
APP = "Hive Studio/"
MACHINE = {"x64": 0x8664, "arm64": 0xAA64}


def require(value, message):
    if not value:
        raise ValueError(message)


def native_version():
    """Bind an archive to its native code too, even if Studio files didn't change."""
    digest = hashlib.sha256()
    sources = [*HOST.glob("*.cs"), HOST / "PerformanceProbe.js", HOST / "Hive.ico", HOST / "app.manifest",
               HOST / "HiveStudio.csproj", HOST / "packages.lock.json"]
    for source in sorted(sources, key=lambda path: path.name):
        data = source.read_bytes()
        if source.suffix != ".ico":
            data = data.replace(b"\r\n", b"\n")
        digest.update(source.name.encode() + b"\0" + hashlib.sha256(data).digest())
    return VERSION + "+" + digest.hexdigest()


def loader(arch):
    return f"runtimes/win-{arch}/native/WebView2Loader.dll"


def check_arch(data, name, arch):
    require(len(data) >= 64 and data.startswith(b"MZ"), f"{name} is not a Windows binary")
    offset = struct.unpack_from("<I", data, 0x3C)[0]
    require(data[offset:offset + 6] == b"PE\0\0" + struct.pack("<H", MACHINE[arch]),
            f"Expected {arch} for {name}")


def verify(archive, arch):
    """Check the actual ZIP, including each source byte and third-party license."""
    with ZipFile(archive) as package:
        require(package.testzip() is None, "Corrupt ZIP")
        expected = {
            "HiveStudio.exe", "HiveStudio.exe.config", loader(arch),
            "Microsoft.Web.WebView2.Core.dll", "Microsoft.Web.WebView2.WinForms.dll",
            "Licenses/WebView2-LICENSE.txt", "Licenses/WebView2-NOTICE.txt", "Readme.txt",
        }
        expected.update("Licenses/" + file.name for file in (STUDIO / "assets").glob("*.txt"))
        names = sorted(APP + file for file in expected)
        require(sorted(package.namelist()) == names, "Missing or unexpected files in Windows ZIP")
        exe = package.read(APP + "HiveStudio.exe")
        check_arch(exe, "HiveStudio.exe", arch)
        require(native_version().encode() in exe, "Outdated Windows host or version, rebuild the ZIP")
        require((HOST / "Readme.txt").read_bytes() == package.read(APP + "Readme.txt"), "Outdated preview guide")
        check_arch(package.read(APP + loader(arch)), loader(arch), arch)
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


def build(arch):
    archive = f"Hive-Windows-{arch}-preview.zip"
    OUTPUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".windows-", dir=OUTPUT) as scratch:
        work = Path(scratch)
        binaries = work / "bin"
        subprocess.run(["dotnet", "restore", "HiveStudio.csproj", "--locked-mode"], cwd=HOST, check=True)
        subprocess.run(["dotnet", "build", "HiveStudio.csproj", "-c", "Release", "--no-restore",
                        f"-p:RuntimeIdentifier=win-{arch}", f"-p:InformationalVersion={native_version()}",
                        "-p:IncludeSourceRevisionInInformationalVersion=false", "--output", str(binaries)], cwd=HOST, check=True)
        bundle = work / archive
        with ZipFile(bundle, "w", compression=ZIP_DEFLATED, compresslevel=9) as package:
            for name in ("HiveStudio.exe", "HiveStudio.exe.config", loader(arch),
                         "Microsoft.Web.WebView2.Core.dll", "Microsoft.Web.WebView2.WinForms.dll"):
                package.write(binaries / name, APP + name)
            for file in sorted((binaries / "Licenses").glob("*.txt")):
                package.write(file, APP + "Licenses/" + file.name)
            package.write(HOST / "Readme.txt", APP + "Readme.txt")
        verify(bundle, arch)
        checksum = work / (archive + ".sha256")
        digest = hashlib.sha256(bundle.read_bytes()).hexdigest()
        checksum.write_bytes(f"{digest}  {archive}\n".encode())
        os.replace(bundle, OUTPUT / archive)
        os.replace(checksum, OUTPUT / checksum.name)
        print(f"Built and checked {OUTPUT / archive}\nSHA-256 {digest}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", choices=MACHINE, default="x64")
    parser.add_argument("--verify", type=Path, metavar="ZIP")
    args = parser.parse_args()
    try:
        if args.verify:
            path = args.verify
            expected = hashlib.sha256(path.read_bytes()).hexdigest()
            require(Path(str(path) + ".sha256").read_text().split() == [expected, path.name],
                    "Checksum or ZIP filename mismatch")
            verify(path, args.arch)
            print(f"Verified {path} against Hive Studio {VERSION} ({args.arch})")
        else:
            if not shutil.which("dotnet"):
                sys.exit("Install the .NET 10 SDK or put it on PATH. See Windows/README.md.")
            build(args.arch)
    except (OSError, ValueError, BadZipFile, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
