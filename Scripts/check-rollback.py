#!/usr/bin/env python3
"""Exercise a site and Mac download rollback in a disposable directory."""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(*args, cwd=ROOT):
    return subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.PIPE).stdout


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(directory):
    return {p.relative_to(directory): digest(p) for p in directory.rglob("*") if p.is_file()}


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def download(site):
    page = (site / "index.html").read_text()
    # Only the Mac buttons opt into this rehearsal. Windows has a separate ZIP.
    links = re.findall(r'data-zip href="/?downloads/([\w.-]+\.zip)"', page)
    check(len(links) == 2 and links[0] == links[1], "Missing or inconsistent Mac download links")
    name = links.pop()
    check(f'downloads/{name}.sha256"' in page, "Checksum link does not match download")
    archive = site / "downloads" / name
    expected = archive.with_suffix(".zip.sha256").read_text().split()
    check(expected == [digest(archive), name], "Checksum mismatch")
    return archive


def rehearse(work, previous):
    # Materialize the previous tracked site independently from the working tree.
    ref = run("git", "rev-parse", "--verify", "--end-of-options", previous + "^{commit}").decode().strip()
    prior = work / "prior"
    prior.mkdir()
    subprocess.run(["tar", "-xf", "-", "-C", prior], check=True,
                   input=run("git", "archive", ref, "web"))
    prior = prior / "web"
    candidate = work / "candidate"
    shutil.copytree(ROOT / "web", candidate)
    prior_zip = download(prior)
    current_zip = download(candidate)
    staged_zip = candidate / "downloads/Hive-LOCAL-TEST.zip"
    run("ditto", "-c", "-k", "--keepParent", ROOT / "dist/Hive.app", staged_zip)
    staged_zip.with_suffix(".zip.sha256").write_text(f"{digest(staged_zip)}  {staged_zip.name}\n")
    index = candidate / "index.html"
    index.write_text(index.read_text().replace(current_zip.name, staged_zip.name))
    current = work / "current"

    def activate(site):
        download(site)
        pending = work / "pending"
        pending.symlink_to(site, target_is_directory=True)
        os.replace(pending, current)

    activate(prior)
    before = manifest(current)
    activate(candidate)
    check(download(current).name == staged_zip.name, "Candidate was not activated")
    check(manifest(current) != before, "Expected different site snapshots")
    # A broken staged download must be rejected without changing the active site.
    broken = work / "broken"
    shutil.copytree(candidate, broken)
    (broken / "downloads" / staged_zip.name).write_bytes(b"interrupted upload")
    try:
        activate(broken)
    except RuntimeError as error:
        if str(error) != "Checksum mismatch":
            raise
    else:
        raise RuntimeError("Incomplete release accepted")
    check(current.resolve() == candidate, "Incomplete release displaced the candidate")
    activate(prior)
    check(manifest(current) == before, "Restored site differs from the original")
    check(download(current).name == prior_zip.name, "Old ZIP link was not restored")
    # Inspect both bundles without launching the old preview or opening any project.
    for i, archive in enumerate([staged_zip, download(current)]):
        unpacked = work / f"unpacked-{i}"
        run("ditto", "-x", "-k", archive, unpacked)
        run("codesign", "--verify", "--deep", "--strict", unpacked / "Hive.app")
        executable = unpacked / "Hive.app/Contents/MacOS/Hive"
        check(executable.is_file(), "Missing app executable")
        if i == 0:
            check(digest(executable) == digest(ROOT / "dist/Hive.app/Contents/MacOS/Hive"),
                  "Local candidate differs from packaged executable")
    print(f"PASS local rollback to {ref[:12]} with {len(before)} identical files, {prior_zip.name} restored")
    print("Incomplete release rejected. No deployment, Gatekeeper assessment or project downgrade performed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--previous", default="d427383", help="Prior trusted Git revision with a complete web/ release")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="hive-rollback-") as directory:
        rehearse(Path(directory).resolve(), args.previous)
