# Pre-push security review

Review date: 2026-11-02

Reviewed image: `opsguard/sample-service:local`

Image digest: `sha256:3bc8fc49036ed223f59da37484c8b8b342dca07f627101efdec0c6a3207098e7`

Scanner: Docker Scout CLI 1.27.0

## Result

Docker Scout reported zero critical and seven high-severity records across four package names. This review found no confirmed vulnerability reachable through the running order API or load-generator request path. The records consist of:

- five records for two libraries vendored inside the runtime copy of pip but not imported by OpsGuard;
- three msgpack records that require its compiled extension, while pip vendors only the pure-Python fallback;
- one setuptools SBOM false positive caused by pip's vendor manifest naming code that is not shipped;
- one installed zlib advisory whose applicability to Debian Trixie's upstream 1.3.1 code is disputed and whose affected API is not used by OpsGuard.

This is a reachability assessment, not a reason to hide scanner output. The raw Scout count remains part of the documented project limitations.

## Finding-by-finding assessment

| Scout record | Component evidence | Affected path | OpsGuard assessment | Safe remediation |
| --- | --- | --- | --- | --- |
| `GHSA-6v7p-g79w-8964` | `pip._vendor.msgpack` reports 1.1.2. `Packer` and `Unpacker` resolve to `pip._vendor.msgpack.fallback`; `_cmsgpack` is absent. | Reusing the compiled streaming `Unpacker` after an error. | Not applicable. The affected C extension is absent, and OpsGuard does not deserialize MessagePack. | Upgrade to a base containing pip 26.3 or newer, which vendors msgpack 1.2.3, during the next image refresh. |
| `CVE-2026-57585` | Same package and code path as the GHSA above. | Same compiled `Unpacker` reuse flaw. | Duplicate scanner record for the same underlying issue; not applicable for the same reason. | Same as above. Do not count this as a second independent flaw when explaining risk. |
| `CVE-2026-114613` | `pip._vendor.msgpack` is present, but only its pure-Python fallback is importable. | Memory leak and stale parser references in `msgpack._cmsgpack`. The upstream advisory states the pure-Python fallback did not reproduce the leak. | Not applicable because `_cmsgpack` is absent. OpsGuard also never imports pip or msgpack. | Upgrade to pip 26.3 or newer at a planned base-image refresh. |
| `CVE-2026-97689` | `pip._vendor.urllib3` 2.7.0 is present. Top-level `urllib3` is absent. | Streaming a malicious chunked HTTP response through `HTTPResponse.stream()` or `read_chunked()`. | Vulnerable code is present in the image, but it is not reachable from OpsGuard. The service has no urllib3 dependency; the load generator uses the standard library `urllib.request`; pip is not executed after image build. | Prefer a base with pip 26.3 or newer, which vendors urllib3 2.8.0. Alternatively remove pip from the final runtime image after dependency installation, after testing image maintainability. |
| `CVE-2026-97687` | Same vendored urllib3 2.7.0 copy. | Incorrect TLS-policy separation for specifically configured HTTPS forwarding proxies. | Vulnerable code is present but not reachable. OpsGuard does not create an urllib3 proxy manager, configure an HTTPS proxy, or make application outbound HTTPS requests. | Same pip 26.3/base refresh. No emergency application change is justified. |
| `CVE-2026-85091` | Debian `zlib1g` and Python's zlib module report 1.3.1. | Heap overflow in non-blocking `gzwrite` handling through `gzprintf` or `gzvprintf` after a stalled write. | Conservatively unresolved, but not reachable in OpsGuard. Debian's tracker marks Trixie vulnerable; a Debian security-list analysis notes that upstream 1.3.1 predates the `gz_vacate` code introduced in 1.3.1.2. OpsGuard does not use non-blocking `gzwrite`, `gzprintf`, or `gzvprintf`. | Track the Debian Trixie security package and rebuild when an official fixed base is published. Do not import an unstable Debian package or replace the base solely to silence the scanner. |
| `CVE-2025-47273` | Scout reports setuptools 70.3.0 because pip's `vendor.txt` names it. `importlib` cannot find `setuptools` or `pip._vendor.setuptools`; no setuptools files or distribution metadata exist in the merged runtime filesystem. | Path traversal in `setuptools.package_index.PackageIndex.download`. | SBOM false positive. The affected distribution and API are absent. `pip._vendor.pkg_resources` is a different, trimmed compatibility module. | No runtime fix required. Retain this evidence; use a VEX statement if publishing signed image attestations rather than adding a blanket scanner ignore. |

Scout lists seven records, but `GHSA-6v7p-g79w-8964` and `CVE-2026-57585` describe the same msgpack defect. There are six independent advisory subjects.

## Runtime evidence

The following checks were executed against the running application container:

```text
msgpack top-level import: absent
pip._vendor.msgpack: present, version 1.1.2
msgpack Packer/Unpacker: pip._vendor.msgpack.fallback
pip._vendor.msgpack._cmsgpack: absent

urllib3 top-level import: absent
pip._vendor.urllib3: present, version 2.7.0

setuptools import: absent
pip._vendor.setuptools import: absent
setuptools files and dist-info: absent

zlib runtime and compile version: 1.3.1
Debian zlib1g package: 1:1.3.dfsg+really1.3.1-1+b1
```

Repository searches found no application imports or calls involving pip, msgpack, urllib3, setuptools, or zlib. The only pip calls are build-time dependency installation in the Dockerfile.

## Repository exposure review

- All 37 tracked files were reviewed by name.
- Only `artifacts/incidents/.gitkeep` is tracked below the incident evidence directory.
- Both generated incident directories and every raw JSON/log file below them are ignored by `.gitignore`.
- No `.env`, private-key, certificate, password-database, IDE, or Python cache file is tracked.
- Assignment-style credential scans and common GitHub, AWS, Google, and private-key signature scans found no matches in tracked files, Git history, or ignored incident evidence.
- Every relative README link resolves to a tracked local file.
- No Git remote is configured, so nothing has been pushed.

## Pre-push decisions

1. Do not suppress the seven Scout records globally.
2. Treat setuptools as an SBOM false positive supported by filesystem evidence.
3. Treat the msgpack C-extension records as not applicable, not as missing packages.
4. Treat urllib3 as present but unreachable, and remove it through a normal pip/base refresh rather than modifying application dependencies.
5. Track the official Debian disposition for zlib and rebuild when a fixed Trixie base is available.
6. Re-run Scout after any Python base or pip change.

The current commits use the author's personal email address. GitHub will expose it publicly. Before the first push, either accept that disclosure or rewrite the four local commit authors using a verified GitHub no-reply address.

## Advisory references

- [msgpack Unpacker reuse advisory](https://github.com/advisories/GHSA-6v7p-g79w-8964)
- [msgpack C-extension memory leak advisory](https://github.com/advisories/GHSA-j586-36cw-2gc2)
- [urllib3 unbounded chunk-size advisory](https://github.com/advisories/GHSA-vxq7-64xx-v4gw)
- [urllib3 HTTPS proxy TLS advisory](https://github.com/advisories/GHSA-8988-9cw3-xx77)
- [setuptools path traversal advisory](https://github.com/advisories/GHSA-5rjg-fvgr-3xxf)
- [Debian zlib tracker entry](https://security-tracker.debian.org/tracker/CVE-2026-85091)
- [Debian security-list applicability analysis](https://lists.debian.org/debian-security-tracker/2026/10/msg00002.html)
- [pip vendored-library policy](https://pip.pypa.io/en/latest/development/vendoring-policy/)
