# AI Assistance Disclosure

In accordance with the 2026 MoonBit Hackathon Charter, this document records how AI coding tools were used and how engineering ownership, correctness, and compliance were maintained:

## Scope of AI Assistance

- Assisting with MoonBit module boilerplate, data structure scaffolding, JSON exchange codec serialization, and GitHub Actions CI configuration;
- Generating synthetic corner-case unit tests, mutation/corruption self-checks, and Python differential comparison harnesses;
- Drafting technical documentation (`README.md`, `docs/GUIDE.md`, `docs/NUMERICS.md`, `docs/REAL_DATASETS.md`, `docs/SCALE.md`, `docs/FINAL_REVIEW.md`, `docs/REGISTRY_RELEASE.md`).

## Human Engineering Control & Verification

- **Architecture & Scope**: Problem selection, ecological deduplication against `mooncakes.io`, explicit non-goals, and numerical contracts (catastrophic-cancellation-safe rolling moments, flat-window $\sqrt{m}$ / $0$ semantics, `NaN` isolation, transactional `Stumpi` sliding egress, and combinatorial `FLUSS` arc curve baseline) are explicitly specified and verified.
- **Independent Oracles**: Production MoonBit algorithms are checked against an independent NumPy reference (`tools/reference.py` with deliberate output-corruption negative checks) and optional `TDAmeritrade/stumpy` differential verification (`tools/stumpy_verify.py`).
- **Competition Proposal**: AI tools assisted in drafting the competition proposal from verified repository outputs; the participant defined the project scope, audited all claims and measured metrics against actual test logs, and finalized the submission.
