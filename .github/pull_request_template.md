## What changed

<!-- One or two sentences. If it fixes an issue, write "Fixes #12". -->

## Why

<!-- The behaviour that was wrong, or the gap that motivated the change. -->

## Checks

- [ ] `./scripts/check-license-headers.sh` passes
- [ ] The three schemes build: `ContainerKit`, `CKTestApp`, `ContainerKitTests`
- [ ] `./scripts/ftp-concurrency-check/run.sh` passes, if the FTP service was touched
- [ ] New source files carry a `Purpose:` line and `SPDX-License-Identifier: MIT`
- [ ] Documentation updated when behaviour changed (`README.md`, `docs/`, `DIAGRAMS.md`)

## Protocol changes

<!-- For FTP work: which commands, which reply codes, and which client was used to verify.
     Delete this section otherwise. -->

| Command | Reply | Verified with |
|---|---|---|
| | | |
