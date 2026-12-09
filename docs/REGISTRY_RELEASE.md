# Registry Releases

This document records exact, immutable `mooncakes.io` publications of `ShiChengxu/moonstump` and their independent standalone verification results.

## 0.1.0 — Pending Publication Authorization

- Candidate version: `0.1.0` (`ShiChengxu/moonstump`).
- Publication policy: Do not publish until all four GitHub Actions CI jobs (`core (native)`, `core (js)`, `core (wasm-gc)`, `windows`) pass on the exact frozen candidate commit and the participant confirms publication.
- Independent verification command to execute immediately after `moon publish`:

```sh
python tools/registry_consumer.py --version 0.1.0 --source-ref <release_commit> --expected-sha256 <zip_sha256> --readme --portable-out docs/evidence/registry-0.1.0.json
```

Post-publication documentation or evidence commits do not replace an immutable published archive on `mooncakes.io`; any subsequent code change must publish under a new version.
