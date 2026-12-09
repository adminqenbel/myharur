"""Describe the APKs shipped by CI using their compiled Android metadata."""
import hashlib
import argparse
import json
import os
from pathlib import Path
import re
import subprocess


root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument('--preview', action='store_true', help='Allow a different signer for unpublished preview artifacts only')
args = parser.parse_args()
signing = json.loads((root / 'tools/release-signing.json').read_text())
sdk = Path(os.environ.get("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
build_tools = max(
    (sdk / "build-tools").iterdir(),
    key=lambda path: tuple(int(part) for part in re.findall(r"\d+", path.name)),
)
aapt = build_tools / ("aapt.exe" if os.name == "nt" else "aapt")
apksigner = build_tools / ("apksigner.bat" if os.name == "nt" else "apksigner")
artifacts = [root / "myharur.apk", *sorted((root / "build/app/outputs/flutter-apk").glob("*.apk"))]
if len(artifacts) != 5:
    raise SystemExit("Expected the universal download, app-release.apk and three ABI APKs")

files = []
for artifact in artifacts:
    metadata = subprocess.check_output([str(aapt), "dump", "badging", str(artifact)], text=True)
    package = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", metadata)
    minimum = re.search(r"sdkVersion:'(\d+)'", metadata)
    if package is None or minimum is None or package[1] != signing['package_id']:
        raise SystemExit(f"Unexpected package metadata in {artifact.name}")
    signature = subprocess.check_output(
        [str(apksigner), "verify", "--print-certs", str(artifact)], text=True,
    )
    fingerprints = set(re.findall(r"certificate SHA-256 digest: ([A-Fa-f0-9]+)", signature))
    if len(fingerprints) != 1:
        raise SystemExit(f"Missing signing certificate in {artifact.name}")
    fingerprint = fingerprints.pop().lower()
    if not args.preview and fingerprint != signing['signer_sha256']:
        raise SystemExit(
            f"Release blocked: {artifact.name} is not signed with the certificate used by "
            f"{signing['reference_release']}. Publishing it would prevent existing users updating in place."
        )
    abis = re.findall(r"'([^']+)'", next(line for line in metadata.splitlines() if line.startswith("native-code:")))
    expected_abis = {
        "app-arm64-v8a-release.apk": ["arm64-v8a"],
        "app-armeabi-v7a-release.apk": ["armeabi-v7a"],
        "app-x86_64-release.apk": ["x86_64"],
    }.get(artifact.name, ["arm64-v8a", "armeabi-v7a", "x86_64"])
    if sorted(abis) != sorted(expected_abis):
        raise SystemExit(f"Unexpected native architectures in {artifact.name}")
    with artifact.open("rb") as stream:
        checksum = hashlib.file_digest(stream, "sha256").hexdigest()
    files.append({
        "file": artifact.name,
        "version": package[3],
        "build": int(package[2]),
        "min_sdk": int(minimum[1]),
        "bytes": artifact.stat().st_size,
        "sha256": checksum,
        "abis": abis,
        "signer_sha256": fingerprint,
    })

if len({(file["version"], file["build"], file["signer_sha256"]) for file in files}) != 1:
    raise SystemExit("Release APKs must share one version, build number and signing certificate")
(root / "release-manifest.json").write_text(json.dumps({
    "package_id": signing['package_id'],
    "production_compatible": all(file['signer_sha256'] == signing['signer_sha256'] for file in files),
    "expected_signer_sha256": signing['signer_sha256'],
    "release_tag": (f"v{files[0]['version']}+{files[0]['build']}-{os.environ['GITHUB_RUN_NUMBER']}"
                    if os.environ.get('GITHUB_RUN_NUMBER') else None),
    "files": files,
}, indent=2) + "\n")
(root / "SHA256SUMS").write_text("".join(f"{file['sha256']}  {file['file']}\n" for file in files))
print(f"Verified package metadata, signing certificate and checksums for {len(files)} APKs")
