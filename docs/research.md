# Research notes (2026-12-09)

## What code may enter this GPL-3.0 project

Credits for everything taken live in `NOTICE`. Code or rules taken from another project keep their notice there, and a "Ported from" line in the file.

| License of the source | May its code come in |
|---|---|
| MIT, BSD-2-Clause, BSD-3-Clause, Apache-2.0 | Yes, with the notice |
| MPL-2.0 | Yes, file by file |
| GPL-2.0-or-later, GPL-3.0 | Yes, with the notice |
| GPL-2.0-only, AGPL, FSL, Commons Clause, custom or no-compete licenses | No. Ideas only, never the code |
| No license file, or not verified | No |

The projects never to copy from are named in `AGENTS.md`.

## Benchmark (Apple Silicon, macOS 27.2, warm cache, `~/Library`)

Rust getattrlistbulk 4.66 s, gdu 5.19 s, dua 5.53 s, Swift getattrlistbulk 5.67 s, Swift FileManager 29.05 s.
Whole home: Rust 21.4 s, Swift 23.7 s. Per-file clone check: 2.4x slower. Decision: Swift.

No malware module (owner decision).
