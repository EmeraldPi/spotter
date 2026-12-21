# License resource provenance

Texts are copied byte-for-byte from the locked SwiftPM checkouts (never fetched). SHA-256 values are pinned in `LicenseBundleTests`.

| Resource | Upstream path | Revision |
|---|---|---|
| Spotter-LICENSE.txt | Spotter root `LICENSE` | this repository |
| GPL-3.0.txt | Spotter root `LICENSE`, from line 46 (the "GNU GENERAL PUBLIC LICENSE" heading) onward | this repository; byte-preserved |
| AetherEngine-LICENSE.txt | `AetherEngine/LICENSE` | 7.83.1 / 83ca75107dd41c6925bcefb479accccac3ded7d7 |
| LGPL-2.1.txt, dav1d.BSD-2-Clause.txt, zimg.WTFPL.txt, libzvbi-ure.MIT.txt | `FFmpegBuild/LICENSES/<same name>` | 4.1.4 / 1a76a7b839aaf3c1ae226e081c789767b8008084 |
| LibDovi-LICENSE.txt | `LibDovi/LICENSE` | 2.2.0 / caff700968700467c089a3f38c8b4180620518b5 |
| Anime4K.MIT.txt | Generated Anime4K Swift files under `AetherEngine/Sources/AetherEngine` (notice only; no shader code) | 7.83.1 / 83ca75107dd41c6925bcefb479accccac3ded7d7; Anime4K source 7684e9586f8dcc738af08a1cdceb024cc184f426 |

## Transformations

- GPL-3.0.txt: `tail -n +46 LICENSE`; no other change.
- Anime4K.MIT.txt: take the MIT License block in each generated shader, strip each leading `///` and one following space (blank `///` lines become empty lines); LF endings, final newline. Verify with `python3 -I scripts/check-anime4k.py SpotterKit/.build/checkouts/AetherEngine/Sources/AetherEngine`.
- All others: unmodified copies.

SMBClient and LibTrueHD are not linked into Spotter and are intentionally not disclosed.
