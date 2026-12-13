#!/usr/bin/env python3
"""Create an AltStore source manifest whose metadata is read from the finished IPA."""

import argparse
import datetime
import hashlib
import json
import os
import plistlib
import re
import zipfile
from urllib.parse import quote


def fail(message):
    raise SystemExit(f"AltStore manifest error: {message}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ipa")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY"), required=False)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--out", default="altstore-source.json")
    args = parser.parse_args()

    if not args.repo or not re.fullmatch(r"[^/]+/[^/]+", args.repo):
        fail("--repo must be OWNER/REPOSITORY")

    try:
        with zipfile.ZipFile(args.ipa) as archive:
            app_plists = [
                name for name in archive.namelist()
                if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)
            ]
            if len(app_plists) != 1:
                fail(f"expected one Payload/*.app/Info.plist, found {len(app_plists)}")
            info = plistlib.loads(archive.read(app_plists[0]))
    except (OSError, zipfile.BadZipFile, KeyError, plistlib.InvalidFileException) as exc:
        fail(f"could not read IPA: {exc}")

    bundle_id = info.get("CFBundleIdentifier")
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion", version)
    min_os = info.get("MinimumOSVersion", "16.0")
    if not bundle_id or not version:
        fail("IPA is missing CFBundleIdentifier or CFBundleShortVersionString")

    privacy = {
        key: value for key, value in info.items()
        if key.endswith("UsageDescription") and isinstance(value, str)
    }
    size = os.path.getsize(args.ipa)
    digest = hashlib.sha256()
    with open(args.ipa, "rb") as ipa_file:
        for chunk in iter(lambda: ipa_file.read(1024 * 1024), b""):
            digest.update(chunk)

    filename = os.path.basename(args.ipa)
    download_url = (
        f"https://github.com/{args.repo}/releases/download/"
        f"{quote(args.tag, safe='()')}/{quote(filename)}"
    )
    website = f"https://github.com/{args.repo}"
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    description = (
        "A local-first iPhone music practice app. Import audio you are authorized to use, "
        "practice with playback controls and a metronome, and run on-device instrument "
        "separation. This is an early development build."
    )
    version_info = {
        "version": str(version),
        "buildVersion": str(build),
        "date": date,
        "localizedDescription": "Development build for testing.",
        "downloadURL": download_url,
        "size": size,
        "sha256": digest.hexdigest(),
        "minOSVersion": str(min_os),
    }
    icon_url = "https://placehold.co/512x512/1f264e/ffffff.png?text=Music+Practice"
    app = {
        "beta": True,
        "name": "Music Practice",
        "bundleIdentifier": str(bundle_id),
        "developerName": "IStoleThis",
        "subtitle": "On-device music practice",
        "localizedDescription": description,
        "category": "other",
        "iconURL": icon_url,
        "versions": [version_info],
        "appPermissions": {"entitlements": [], "privacy": privacy},
        # Compatibility fields used by older AltStore / SideStore versions.
        "version": str(version),
        "versionDate": date,
        "versionDescription": "Development build for testing.",
        "downloadURL": download_url,
        "size": size,
    }
    source = {
        "name": "Music Practice Builds",
        "iconURL": icon_url,
        "nsfw": False,
        "identifier": "io.github.istolethis.music-practice",
        "subtitle": "Development releases",
        "description": description,
        "website": website,
        "apps": [app],
        "news": [],
    }

    with open(args.out, "w", encoding="utf-8") as output:
        json.dump(source, output, indent=2)
        output.write("\n")

    print(f"Manifest: {args.out}")
    print(f"App: {bundle_id} {version} ({build}), iOS {min_os}+")
    print(f"IPA: {filename} ({size} bytes)")
    print(f"SHA-256: {digest.hexdigest()}")
    print(f"Download: {download_url}")
    print(f"Icon: {icon_url}")


if __name__ == "__main__":
    main()
