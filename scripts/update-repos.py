#!/usr/bin/env python3
"""Creates or updates a website that people can install the iPhone app from. It's
a source for AltStore and SideStore, and a repo for Sileo and Zebra, in one.

Apps and packages that are attached to a GitHub release are downloaded from
there. Only the ones that aren't yet are put in the site. So for a release:

  1. Run this with --build. It makes the packages in dist.
  2. Attach them to the GitHub release, along with the .ipa files.
  3. Run this again, without --build. Then upload the site folder.

The folder remembers the earlier versions, so keep it, or download the live one
before an update.

The release notes come from GitHub too. The address and descriptions are in
scripts/repos/info.json.
Pictures are in scripts/repos/assets.
"""

from __future__ import annotations

import argparse
import bz2
import datetime
import gzip
import hashlib
import html
import json
import lzma
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONFIG = ROOT / "scripts" / "repos"
ASSETS = CONFIG / "assets"
DIST = ROOT / "dist"

# The two kinds of jailbreak. Rootless ones can't change the system, and keep
# everything in /var/jb, including the shell that runs the install scripts.
JAILBREAKS = {
    "iphoneos-arm": ("rootful", ""),
    "iphoneos-arm64": ("rootless", "/var/jb"),
}

APP_FOLDER = "FlappyBird.app"


def fail(message: str):
    sys.exit(f"error: {message}")


def run(*command, **options) -> str:
    result = subprocess.run(
        [str(part) for part in command], capture_output=True, text=True, **options
    )
    if result.returncode != 0:
        fail(f"{command[0]} failed: {result.stderr.strip() or result.stdout.strip()}")
    return result.stdout


def write(path: Path, content: str | bytes):
    """Replaces a file in one step, so it's never half written."""
    data = content.encode() if isinstance(content, str) else content
    if path.exists() and path.read_bytes() == data:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".new")
    temporary.write_bytes(data)
    temporary.chmod(0o644)
    temporary.replace(path)


def to_json(value) -> str:
    return json.dumps(value, indent=2, ensure_ascii=False) + "\n"


def digest(kind: str, data: bytes) -> str:
    return hashlib.new(kind, data).hexdigest()


# MARK: - GitHub


def plain_notes(markdown: str) -> str:
    """Release notes as text, with a • before every item. AltStore doesn't show
    Markdown."""
    # GitHub adds these by itself.
    markdown = re.split(r"^(?:#+ *What's Changed|#+ *New Contributors|\*\*Full Changelog)",
                        markdown.replace("\r", ""), flags=re.MULTILINE)[0]
    lines = []
    for line in markdown.splitlines():
        line = re.sub(r"^\s*[*+-]\s+", "• ", line.rstrip())
        line = re.sub(r"^#+\s*", "", line)
        line = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", line)
        lines.append(re.sub(r"\*\*|__|`", "", line))
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()


class Releases:
    """The files attached to the project's releases on GitHub."""

    def __init__(self, repository: str):
        address = f"https://api.github.com/repos/{repository}/releases?per_page=100"
        self.files = {}  # by release and name
        self.links = {}  # by checksum
        self.notes = {}  # by release

        for release in json.loads(self.download(address)):
            self.notes[release["tag_name"]] = plain_notes(release["body"] or "")
            for asset in release["assets"]:
                self.files[release["tag_name"], asset["name"]] = asset
                # Old ones don't have a checksum.
                if asset.get("digest"):
                    self.links[asset["digest"]] = asset["browser_download_url"]

    @staticmethod
    def download(address: str) -> bytes:
        request = urllib.request.Request(address, headers={"User-Agent": "update-repos"})
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except OSError as error:
            fail(f"couldn't download {address}: {error}")

    def link(self, data: bytes) -> str | None:
        """Where to get exactly this file."""
        return self.links.get("sha256:" + digest("sha256", data))

    def fetch(self, version: str, name: str) -> Path | None:
        """A copy of a file in the release of a version, if it's there."""
        asset = self.files.get((version, name))
        if not asset:
            return None

        for path in (DIST / name, ROOT / "build" / "releases" / version / name):
            if path.exists() and "sha256:" + digest("sha256", path.read_bytes()) == asset.get("digest"):
                return path

        print(f"Downloading {name} from GitHub")
        write(path, self.download(asset["browser_download_url"]))
        return path


def host(releases: Releases, site: Path, url: str, path: str, data: bytes) -> str:
    """Returns the address of a file. It's only kept on the site if it isn't on
    GitHub."""
    link = releases.link(data)
    if link:
        (site / path).unlink(missing_ok=True)
        return link
    write(site / path, data)
    return f"{url}/{path}"


# MARK: - The app


class App:
    """What there is to know about an .ipa."""

    def __init__(self, ipa: Path):
        self.ipa = ipa

        if not zipfile.is_zipfile(ipa):
            fail(f"{ipa} isn't an .ipa")

        with zipfile.ZipFile(ipa) as archive:
            names = archive.namelist()
            plists = [n for n in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
            if len(plists) != 1:
                fail(f"{ipa} doesn't have exactly one app in it")

            self.folder = plists[0].rsplit("/", 1)[0]
            if f"{self.folder}/embedded.mobileprovision" in names:
                fail(f"{ipa} is signed for a developer account. Use one from scripts/package.sh")

            plist = plistlib.loads(archive.read(plists[0]))
            self.timestamp = max(
                int(datetime.datetime(*item.date_time).timestamp()) for item in archive.infolist()
            )

        if "iPhoneOS" not in plist.get("CFBundleSupportedPlatforms", []):
            fail(f"{ipa} isn't an iPhone app")

        self.bundle_id = plist["CFBundleIdentifier"]
        self.executable = plist["CFBundleExecutable"]
        self.version = plist["CFBundleShortVersionString"]
        self.build = plist["CFBundleVersion"]
        self.minimum_os = plist["MinimumOSVersion"]
        self.privacy = {k: v for k, v in plist.items() if k.endswith("UsageDescription")}
        self.file_name = f"FlappyBird-{self.version}-{self.build}"

    def extract(self, folder: Path) -> Path:
        # Python's zipfile drops links and permissions.
        run("unzip", "-q", self.ipa, "-d", folder)
        return folder / self.folder

    def entitlements(self, app: Path) -> list[str]:
        """AltStore refuses apps that have any its source doesn't list."""
        output = subprocess.run(
            ["ldid", "-e", app / self.executable], capture_output=True
        ).stdout.strip()
        found = plistlib.loads(output) if output else {}
        implied = {"application-identifier", "com.apple.developer.team-identifier"}
        return sorted(set(found) - implied)


def find_ipa(releases: Releases, build: bool) -> Path:
    settings = (ROOT / "Version.xcconfig").read_text()
    match = re.search(r"^MARKETING_VERSION\s*=\s*(\S+)", settings, re.MULTILINE)
    if not match:
        fail("couldn't read MARKETING_VERSION from Version.xcconfig")

    # A watch app would need signing too, which sideloading tools often can't do.
    version = match[1]
    name = f"FlappyBird-{version}-no-watch.ipa"

    if build:
        if (version, name) in releases.files:
            fail(f"{version} is already on GitHub. Leave out --build to use that one, or\n"
                 "       raise MARKETING_VERSION in Version.xcconfig")
        if subprocess.run([ROOT / "scripts" / "package.sh", "ios"]).returncode != 0:
            sys.exit(1)
        print()

    path = releases.fetch(version, name) or DIST / name
    if not path.exists():
        fail(f"{name} isn't in dist or on GitHub. Run this with --build to make it")
    return path


# MARK: - AltStore


def version_key(entry: dict):
    def numbers(text: str):
        return [int(n) for n in re.findall(r"\d+", text)]

    return numbers(entry["version"]), numbers(entry["buildVersion"])


def update_altstore(
    site: Path, app: App, info: dict, entitlements: list[str], releases: Releases
) -> list[dict]:
    """Returns every version there is, newest first."""
    url = info["site"]["url"]
    source_path = site / "apps.json"
    versions = []
    permissions = {"entitlements": entitlements, "privacy": app.privacy}
    listed_permissions = permissions

    if source_path.exists():
        for listed in json.loads(source_path.read_text())["apps"]:
            if listed["bundleIdentifier"] == app.bundle_id:
                versions = listed["versions"]
                listed_permissions = listed["appPermissions"]

    data = app.ipa.read_bytes()
    is_this = lambda v: (v["version"], v["buildVersion"]) == (app.version, app.build)
    previous = next(filter(is_this, versions), None)

    if previous and previous["sha256"] != digest("sha256", data):
        print(
            f"warning: this replaces {app.version} ({app.build}) with a different build. People\n"
            "         who already have it won't be offered an update. If it's already\n"
            "         published, raise CURRENT_PROJECT_VERSION in Version.xcconfig instead."
        )

    versions = [v for v in versions if not is_this(v)]
    versions.append(
        {
            "version": app.version,
            "buildVersion": app.build,
            "marketingVersion": app.version,
            "date": previous["date"] if previous else datetime.date.today().isoformat(),
            "localizedDescription": previous["localizedDescription"] if previous else "",
            "downloadURL": host(releases, site, url, f"apps/{app.file_name}.ipa", data),
            "size": len(data),
            "sha256": digest("sha256", data),
            "minOSVersion": app.minimum_os,
        }
    )
    # AltStore takes the first one for the latest.
    versions.sort(key=version_key, reverse=True)

    # They have to match the latest version, which may not be this one.
    if not is_this(versions[0]):
        permissions = listed_permissions

    for entry in versions:
        # It may have been added to GitHub since.
        if entry["downloadURL"].startswith(url):
            path = entry["downloadURL"][len(url) + 1 :]
            entry["downloadURL"] = host(releases, site, url, path, (site / path).read_bytes())

        # So that notes can be corrected later.
        if releases.notes.get(entry["version"]):
            entry["localizedDescription"] = releases.notes[entry["version"]]

    write(
        source_path,
        to_json(
            {
                "name": info["site"]["name"],
                "subtitle": info["site"]["subtitle"],
                "iconURL": f"{url}/assets/icon.png",
                "headerURL": f"{url}/assets/header.png",
                "website": info["website"],
                "tintColor": info["tintColor"],
                "featuredApps": [app.bundle_id],
                "apps": [
                    {
                        "name": info["name"],
                        "bundleIdentifier": app.bundle_id,
                        "developerName": info["developer"],
                        "subtitle": info["subtitle"],
                        "localizedDescription": info["description"],
                        "iconURL": f"{url}/assets/icon.png",
                        "tintColor": info["tintColor"],
                        "category": "games",
                        "screenshots": [f"{url}/assets/{s}" for s in screenshots()],
                        "versions": versions,
                        "appPermissions": permissions,
                    }
                ],
                "news": [],
            }
        ),
    )

    return versions


# MARK: - Sileo and Zebra


def build_deb(app: App, unpacked: Path, architecture: str, info: dict, output: Path):
    """The same input always makes the same package."""
    url = info["site"]["url"]
    _, prefix = JAILBREAKS[architecture]

    with tempfile.TemporaryDirectory() as temporary:
        package = Path(temporary) / "package"
        installed = package / f"{prefix}/Applications".lstrip("/") / APP_FOLDER
        shutil.copytree(unpacked, installed, symlinks=True)
        shutil.rmtree(installed / "Watch", ignore_errors=True)

        # Jailbroken devices run apps with a signature from nobody, but not
        # without any. From the inside out, like a real one.
        for framework in sorted((installed / "Frameworks").glob("*.framework")):
            run("ldid", "-S", framework / framework.stem)
        run("ldid", "-S", installed / app.executable)

        size = sum(f.stat().st_size for f in installed.rglob("*") if f.is_file())
        depiction = f"{url}/depictions/{app.bundle_id}"
        fields = {
            "Package": app.bundle_id,
            "Name": info["name"],
            "Version": f"{app.version}-{app.build}",
            "Architecture": architecture,
            "Maintainer": info["developer"],
            "Author": info["developer"],
            "Section": "Games",
            "Priority": "optional",
            "Installed-Size": str(-(-size // 1024)),
            "Depends": f"firmware (>= {app.minimum_os})",
            "Homepage": info["website"],
            "Icon": f"{url}/assets/icon.png",
            "Depiction": f"{depiction}/",
            "SileoDepiction": f"{depiction}/sileo.json",
            "Description": info["subtitle"],
        }

        control = package / "DEBIAN"
        control.mkdir()
        (control / "control").write_text("".join(f"{k}: {v}\n" for k, v in fields.items()))

        # Puts the icon on the home screen, and takes it off again.
        path = f'export PATH="{prefix}/usr/bin:{prefix}/bin:$PATH"\n' if prefix else ""
        icon = f'"{prefix}/Applications/{APP_FOLDER}"'
        shell = f"#!{prefix}/bin/sh\n{path}"
        (control / "postinst").write_text(f"{shell}uicache -p {icon} || true\nexit 0\n")
        (control / "prerm").write_text(
            f'{shell}[ "$1" = upgrade ] || uicache -u {icon} || true\nexit 0\n'
        )

        for item in [package, *package.rglob("*")]:
            if item.is_symlink():
                continue
            runs = (
                item.is_dir()
                or item.name in ("postinst", "prerm", app.executable)
                or item.parent.name == item.name + ".framework"
            )
            item.chmod(0o755 if runs else 0o644)
        for item in [package, *package.rglob("*")]:
            os.utime(item, (app.timestamp, app.timestamp), follow_symlinks=False)

        deb = Path(temporary) / output.name
        # Every package manager can open gzip.
        run(
            "dpkg-deb", "--root-owner-group", "-Zgzip", "-b", package, deb,
            env={**os.environ, "SOURCE_DATE_EPOCH": str(app.timestamp)},
        )
        write(output, deb.read_bytes())


def find_deb(app: App, unpacked: Path, architecture: str, info: dict, releases: Releases) -> bytes:
    name = f"FlappyBird-{app.version}-{JAILBREAKS[architecture][0]}.deb"
    published = releases.fetch(app.version, name)

    if published:
        version, built_for = (run("dpkg-deb", "-f", published, f).strip() for f in ("Version", "Architecture"))
        if (version, built_for) == (f"{app.version}-{app.build}", architecture):
            return published.read_bytes()
        print(f"warning: {name} on GitHub is {version} for {built_for}, so it isn't used")

    build_deb(app, unpacked, architecture, info, DIST / name)
    return (DIST / name).read_bytes()


def describe(deb: bytes, address: str) -> str:
    """An entry for the package list."""
    with tempfile.NamedTemporaryFile(suffix=".deb") as file:
        file.write(deb)
        file.flush()
        control = run("dpkg-deb", "-f", file.name).strip()

    return (
        f"{control}\n"
        f"Filename: {address}\n"
        f"Size: {len(deb)}\n"
        f"MD5sum: {digest('md5', deb)}\n"
        f"SHA1: {digest('sha1', deb)}\n"
        f"SHA256: {digest('sha256', deb)}\n"
    )


def field(entry: str, name: str) -> str:
    return re.search(rf"^{name}: (.*)$", entry, re.MULTILINE)[1]


def update_packages(site: Path, url: str, debs: list[bytes], releases: Releases) -> str:
    """Adds packages to the list, or replaces them. Returns the new list."""
    path = site / "Packages"
    entries = {}

    def add(deb: bytes):
        entry = describe(deb, "")
        version, architecture = field(entry, "Version"), field(entry, "Architecture")
        name = f"debs/{field(entry, 'Package')}_{version}_{architecture}.deb"
        address = host(releases, site, url, name, deb)
        # Sileo and Zebra take the address of another site here, but Cydia and apt
        # don't. Jailbreaks for the iOS versions the game needs come with the first two.
        entries[version, architecture] = describe(deb, address.removeprefix(f"{url}/"))

    if path.exists():
        for entry in path.read_text().split("\n\n"):
            address = field(entry, "Filename")
            if address.startswith("https://"):
                key = field(entry, "Version"), field(entry, "Architecture")
                entries[key] = entry.strip() + "\n"
            else:
                # It may have been added to GitHub since.
                add((site / address).read_bytes())

    for deb in debs:
        add(deb)

    order = lambda key: ([int(n) for n in re.findall(r"\d+", key[0])], key[1])
    return "\n".join(entries[key] for key in sorted(entries, key=order, reverse=True))


def update_release(site: Path, info: dict, packages: str, key: str | None):
    index = packages.encode()
    files = {
        "Packages": index,
        "Packages.gz": gzip.compress(index, mtime=0),
        "Packages.bz2": bz2.compress(index),
        "Packages.xz": lzma.compress(index),
    }
    fields = [
        f"Origin: {info['site']['name']}",
        f"Label: {info['site']['name']}",
        "Suite: stable",
        "Version: 1.0",
        "Codename: ios",
        f"Architectures: {' '.join(JAILBREAKS)}",
        "Components: main",
        f"Description: {info['site']['subtitle']}",
    ]
    for title, kind in (("MD5Sum", "md5"), ("SHA1", "sha1"), ("SHA256", "sha256")):
        fields.append(f"{title}:")
        fields += [f" {digest(kind, data)} {len(data)} {name}" for name, data in files.items()]

    release = site / "Release"
    signatures = [site / "InRelease", site / "Release.gpg"]
    is_signed = all(s.exists() for s in signatures)

    def without_date(text: str) -> list[str]:
        return [line for line in text.splitlines() if not line.startswith("Date:")]

    is_same = release.exists() and without_date(release.read_text()) == fields

    for name, data in files.items():
        write(site / name, data)

    if not is_same:
        now = datetime.datetime.now(datetime.timezone.utc)
        fields.insert(5, f"Date: {now:%a, %d %b %Y %H:%M:%S} +0000")
        write(release, "\n".join(fields) + "\n")

    if key and not (is_same and is_signed):
        for signature, mode in zip(signatures, (["--clearsign"], ["--armor", "--detach-sign"])):
            run("gpg", "--yes", "--local-user", key, *mode, "--output", signature, release)
        write(site / "key.asc", run("gpg", "--armor", "--export", key))


def notes_markdown(notes: str) -> str:
    # Without an empty line, a list is taken for a part of its heading.
    return re.sub(r"^(?!• )(.+)\n(?=• )", r"\1\n\n", notes, flags=re.MULTILINE).replace("• ", "- ")


def sileo_depiction(info: dict, versions: list[dict]) -> dict:
    url = info["site"]["url"]

    def table(title: str, text: str) -> dict:
        return {"class": "DepictionTableTextView", "title": title, "text": text}

    changes = []
    for entry in versions:
        changes.append({"class": "DepictionSubheaderView", "title": entry["version"], "useBoldText": True})
        changes.append(
            {
                "class": "DepictionMarkdownView",
                "markdown": notes_markdown(entry["localizedDescription"]) or "No release notes.",
            }
        )

    return {
        "minVersion": "0.4",
        "class": "DepictionTabView",
        "headerImage": f"{url}/assets/header.png",
        "tintColor": info["tintColor"],
        "tabs": [
            {
                "class": "DepictionStackView",
                "tabname": "Details",
                "views": [
                    {"class": "DepictionMarkdownView", "markdown": info["description"]},
                    {
                        "class": "DepictionScreenshotsView",
                        "itemCornerRadius": 12,
                        "itemSize": "{160, 348}",
                        "screenshots": [
                            {"url": f"{url}/assets/{s}", "accessibilityText": "Screenshot"}
                            for s in screenshots()
                        ],
                    },
                    {"class": "DepictionSeparatorView"},
                    table("Version", versions[0]["version"]),
                    table("Released", versions[0]["date"]),
                    table("Needs", f"iOS {versions[0]['minOSVersion']} or later"),
                    table("Developer", info["developer"]),
                    {
                        "class": "DepictionTableButtonView",
                        "title": "Source Code",
                        "action": info["website"],
                    },
                ],
            },
            {"class": "DepictionStackView", "tabname": "Changelog", "views": changes},
        ],
    }


def update_jailbreak(
    site: Path,
    app: App,
    unpacked: Path,
    info: dict,
    versions: list[dict],
    releases: Releases,
    key: str | None,
):
    url = info["site"]["url"]

    debs = [find_deb(app, unpacked, a, info, releases) for a in JAILBREAKS]

    # Where Sileo and Zebra look for the repo's icon.
    write(site / "CydiaIcon.png", (ASSETS / "icon.png").read_bytes())
    write(
        site / "sileo-featured.json",
        to_json(
            {
                "class": "FeaturedBannersView",
                "itemSize": "{263, 148}",
                "itemCornerRadius": 10,
                "banners": [
                    {
                        "url": f"{url}/assets/header.png",
                        "title": info["name"],
                        "package": app.bundle_id,
                        "hideShadow": False,
                    }
                ],
            }
        ),
    )

    depictions = site / "depictions" / app.bundle_id
    write(depictions / "sileo.json", to_json(sileo_depiction(info, versions)))
    write(depictions / "index.html", page(info, info["subtitle"], versions))
    update_release(site, info, update_packages(site, url, debs, releases), key)


# MARK: - Web pages


def screenshots() -> list[str]:
    return [f"screenshots/{p.name}" for p in sorted((ASSETS / "screenshots").glob("*.png"))]


def copy_assets(site: Path):
    for name in ["icon.png", "header.png", *screenshots()]:
        write(site / "assets" / name, (ASSETS / name).read_bytes())


def update_landing_page(site: Path, info: dict, versions: list[dict]):
    url = info["site"]["url"]
    source = f"{url}/apps.json"
    links = [
        ("Add to AltStore", f"altstore://source?url={source}"),
        ("Add to SideStore", f"sidestore://source?url={source}"),
        ("Add to Sileo", f"sileo://source/{url}/"),
        ("Add to Zebra", f"zbra://sources/add/{url}/"),
        ("Download the .ipa", versions[0]["downloadURL"]),
    ]
    addresses = [("AltStore and SideStore", source), ("Sileo and Zebra", f"{url}/")]
    write(site / "index.html", page(info, info["site"]["subtitle"], versions, links, addresses))


def page(
    info: dict,
    subtitle: str,
    versions: list[dict],
    buttons: list[tuple[str, str]] = [],
    addresses: list[tuple[str, str]] = [],
) -> str:
    """The landing page, or a depiction if there is nothing to add."""
    text = html.escape
    images = "".join(f'<img src="/assets/{s}" alt="Screenshot">' for s in screenshots())
    links = "".join(f'<a class="button" href="{text(link)}">{text(name)}</a>' for name, link in buttons)
    paragraphs = "".join(f"<p>{text(p)}</p>" for p in info["description"].split("\n\n"))
    copy = "".join(
        f"<p>Address for {text(name)}:<br><code>{text(address)}</code></p>"
        for name, address in addresses
    )
    changes = ""
    for entry in versions:
        notes = ""
        for line in filter(None, entry["localizedDescription"].splitlines()):
            is_item = line.startswith("• ")
            notes += f"<li>{text(line[2:])}</li>" if is_item else f"<p>{text(line)}</p>"
        notes = re.sub(r"((?:<li>.*?</li>)+)", r"<ul>\1</ul>", notes)
        changes += f"<h3>{text(entry['version'])} <small>{entry['date']}</small></h3>{notes}"

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{text(info['name'])}</title>
<link rel="icon" href="/assets/icon.png">
<style>
:root {{ color-scheme: light dark; --tint: {info['tintColor']}; }}
body {{ font: 17px/1.5 -apple-system, system-ui, sans-serif; margin: 0 auto; max-width: 720px; }}
main {{ padding: 0 20px 40px; }}
header img {{ display: block; width: 100%; image-rendering: pixelated; }}
.button {{ display: block; margin: 10px 0; padding: 13px; border-radius: 12px; background: var(--tint);
  color: #fff; font-weight: 600; text-align: center; text-decoration: none; }}
.shots {{ display: flex; gap: 12px; overflow-x: auto; margin: 24px 0; }}
.shots img {{ height: 380px; border-radius: 16px; }}
code {{ overflow-wrap: anywhere; }}
small, .quiet {{ opacity: .6; font-weight: normal; }}
</style>
</head>
<body>
<header><img src="/assets/header.png" alt=""></header>
<main>
<h1>{text(info['name'])}</h1>
<p class="quiet">{text(subtitle)} Needs iOS {text(versions[0]['minOSVersion'])} or later.</p>
{links}{copy}
<div class="shots">{images}</div>
{paragraphs}
<h2>What's new</h2>
{changes}
<p><a href="{text(info['website'])}">Source code</a></p>
</main>
</body>
</html>
"""


# MARK: - Checks


def check_links(site: Path, url: str):
    """Everything the site says is there has to be there."""
    for file in site.rglob("*"):
        if file.suffix not in (".json", ".html") and file.name != "Packages":
            continue
        content = file.read_text()
        links = re.findall(re.escape(url) + r"/([^\s\"<>\\]*)", content)
        links += re.findall(r'src="/([^"]+)"', content)
        for link in links:
            path = site / link
            if not (path / "index.html" if path.is_dir() else path).exists():
                fail(f"{file} links to /{link}, which doesn't exist")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--build", action="store_true", help="make the .ipa and packages for a new version")
    parser.add_argument("--ipa", type=Path, help="publish this file, not the current version")
    parser.add_argument("--output", type=Path, default=ROOT / "site", help="where the website goes")
    parser.add_argument("--sign-key", metavar="KEY", help="sign the jailbreak repo with this GPG key")
    options = parser.parse_args()

    for tool in ["dpkg-deb", "ldid", *(["gpg"] if options.sign_key else [])]:
        if not shutil.which(tool):
            package = {"dpkg-deb": "dpkg", "gpg": "gnupg"}.get(tool, tool)
            fail(f"{tool} is missing. Install it with: brew install {package}")

    if options.build and options.ipa:
        fail("use either --build or --ipa")

    info = json.loads((CONFIG / "info.json").read_text())
    releases = Releases(info["github"])
    ipa = options.ipa or find_ipa(releases, options.build)
    if not ipa.is_file():
        fail(f"{ipa} doesn't exist")

    app = App(ipa)
    made = datetime.datetime.fromtimestamp(app.timestamp)
    print(f"Publishing {info['name']} {app.version} ({app.build}), built {made:%b %d at %H:%M}")

    if not releases.notes.get(app.version):
        print(f"warning: {app.version} has no release notes on GitHub yet")

    site = options.output.resolve()

    if (site / "InRelease").exists() and not options.sign_key:
        fail("the jailbreak repo is signed, and would stop working for people without a\n"
             "       new signature. Pass the same key again with --sign-key")

    with tempfile.TemporaryDirectory() as temporary:
        unpacked = app.extract(Path(temporary))
        versions = update_altstore(site, app, info, app.entitlements(unpacked), releases)
        update_jailbreak(site, app, unpacked, info, versions, releases, options.sign_key)

    copy_assets(site)
    update_landing_page(site, info, versions)
    check_links(site, info["site"]["url"])

    hosted = [*(site / "apps").glob("*.ipa"), *(site / "debs").glob("*.deb")]
    if hosted:
        print("\nNot on GitHub, so your site has to serve them:")
        for file in sorted(hosted):
            print(f"  {file.name} ({file.stat().st_size / 1e6:.1f} MB)")
        print(
            f"To change that, attach the {app.version} .ipa and .deb files in dist to its release\n"
            "on GitHub, and run this again without --build."
        )

    print(f"\nUpload {site}\n    to {info['site']['url']}")
    print(f"\n{len(versions)} version(s), the latest is {versions[0]['version']} ({versions[0]['buildVersion']})")


if __name__ == "__main__":
    main()
