#!/usr/bin/env python3
"""tinybar.app に入る第三者の成果物の一覧を SPDX 2.3 の JSON で書き出す。

    scripts/sbom.py build/tinybar-v0.1.0.spdx.json

ライセンス本文の同梱(scripts/third-party-licenses.sh)と同じく、Package.resolved を正とする。
標準ライブラリだけで書く(リリースの runner に何も足さないため)。
"""

import datetime
import json
import os
import re
import subprocess
import sys

NAME = "tinybar"
REPO = "akiym/tinybar"
LICENSE = "MIT"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# SwiftPM の依存のライセンス。Package.resolved には書かれていないので、依存を足したらここにも足す
SWIFTPM_LICENSES = {
    "tomldecoder": "MIT",
}

# ソースに写して同梱しているもの。(名前, 取ってきた commit, ライセンス, 置き場所)
VENDORED = [
    (
        "pwntools",
        "https://github.com/Gallopsled/pwntools",
        "1238fc359eb72313d3f82849b2effdb7063ab429",
        "MIT",
        "Sources/TinybarCore/Resources/safeeval.py",
    ),
]


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def git(*args):
    return subprocess.run(
        ["git", "-C", ROOT, *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def spdx_id(*parts):
    return "SPDXRef-" + "-".join(re.sub(r"[^A-Za-z0-9.]+", "-", p).strip("-") for p in parts)


def package(ident, name, version, license_, location, comment=None, purl=None):
    p = {
        "SPDXID": ident,
        "name": name,
        "downloadLocation": location or "NOASSERTION",
        "filesAnalyzed": False,
        "licenseConcluded": license_ or "NOASSERTION",
        "licenseDeclared": license_ or "NOASSERTION",
        "copyrightText": "NOASSERTION",
    }
    if version:
        p["versionInfo"] = version
    if comment:
        p["comment"] = comment
    if purl:
        p["externalRefs"] = [
            {"referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": purl}
        ]
    return p


def own_version():
    for dirpath, _, files in os.walk(os.path.join(ROOT, "Sources")):
        if "Version.swift" in files:
            text = open(os.path.join(dirpath, "Version.swift"), encoding="utf-8").read()
            m = re.search(r'^ *public static let version = "([^"]*)"$', text, re.M)
            if m:
                return m.group(1)
    fail("cannot read the version from Sources/*/Version.swift")


def swiftpm(packages, relationships, root_id):
    resolved = json.load(open(os.path.join(ROOT, "Package.resolved"), encoding="utf-8"))
    for pin in resolved["pins"]:
        identity = pin["identity"]
        if identity not in SWIFTPM_LICENSES:
            fail(f"{identity} is not in SWIFTPM_LICENSES of scripts/sbom.py")
        state = pin["state"]
        version = state.get("version") or state["revision"]
        location = pin["location"].removesuffix(".git")
        ident = spdx_id("swiftpm", identity)
        packages.append(
            package(
                ident,
                location.rsplit("/", 1)[-1],
                version,
                SWIFTPM_LICENSES[identity],
                f"git+{location}@{state['revision']}",
                purl=f"pkg:swift/{location.removeprefix('https://')}@{version}",
            )
        )
        relationships.append((root_id, "STATIC_LINK", ident))


def vendored(packages, relationships, root_id):
    for name, location, revision, license_, path in VENDORED:
        if not os.path.exists(os.path.join(ROOT, path)):
            fail(f"{path} is listed in VENDORED of scripts/sbom.py but does not exist")
        ident = spdx_id("vendored", name)
        packages.append(
            package(
                ident,
                name,
                revision,
                license_,
                f"git+{location}@{revision}",
                comment=f"Only {path} is derived from this project. It is shipped as a resource.",
                purl=f"pkg:github/{location.removeprefix('https://github.com/')}@{revision}",
            )
        )
        relationships.append((root_id, "CONTAINS", ident))


def main():
    if len(sys.argv) != 2:
        print("usage: sbom.py OUTPUT", file=sys.stderr)
        sys.exit(2)
    version = own_version()
    commit = git("rev-parse", "HEAD")
    # 同じ commit からは同じ内容が出るよう、作成時刻は commit の時刻にする
    created = datetime.datetime.fromtimestamp(int(git("log", "-1", "--format=%ct")), datetime.timezone.utc)

    root_id = spdx_id(NAME)
    packages = [
        package(
            root_id,
            NAME,
            version,
            LICENSE,
            f"git+https://github.com/{REPO}@{commit}",
            purl=f"pkg:github/{REPO}@v{version}",
        )
    ]
    relationships = [("SPDXRef-DOCUMENT", "DESCRIBES", root_id)]
    swiftpm(packages, relationships, root_id)
    vendored(packages, relationships, root_id)

    document = {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": f"{NAME}-v{version}",
        "documentNamespace": f"https://github.com/{REPO}/sbom/{NAME}-v{version}-{commit}",
        "creationInfo": {
            "created": created.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "creators": [f"Tool: {NAME}-scripts-sbom"],
        },
        "packages": packages,
        "relationships": [
            {"spdxElementId": a, "relationshipType": kind, "relatedSpdxElement": b} for a, kind, b in relationships
        ],
    }
    with open(sys.argv[1], "w", encoding="utf-8") as f:
        json.dump(document, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"wrote {sys.argv[1]} ({len(packages)} packages)")


if __name__ == "__main__":
    main()
