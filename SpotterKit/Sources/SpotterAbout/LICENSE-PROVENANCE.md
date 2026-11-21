# License resource provenance

Texts are copied byte-for-byte from the locked SwiftPM checkouts (never fetched). SHA-256 values are pinned in `LicenseBundleTests`.

| Resource | Upstream path | Revision |
|---|---|---|
| Spotter-LICENSE.txt | Spotter root `LICENSE` | this repository |
| GPL-3.0.txt | Spotter root `LICENSE`, from line 46 (the "GNU GENERAL PUBLIC LICENSE" heading) onward | this repository; byte-preserved |
| AetherEngine-LICENSE.txt | `AetherEngine/LICENSE` | 7.70.0 / 3cfe848106482150209281c176ed72df5ac2674c |
| LGPL-2.1.txt, dav1d.BSD-2-Clause.txt, zimg.WTFPL.txt, libzvbi-ure.MIT.txt | `FFmpegBuild/LICENSES/<same name>` | 3.15.0 / d445e6daa180db73f12d47606a00c914f682e278 |
| LibDovi-LICENSE.txt | `LibDovi/LICENSE` | 2.2.0 / caff700968700467c089a3f38c8b4180620518b5 |
| Anime4K.MIT.txt | `AetherEngine/Sources/AetherEngine/Video/Metal/LineArtShaderSource.swift` lines 8-29 (notice only; no shader code) | 7.70.0 / 3cfe848106482150209281c176ed72df5ac2674c; Anime4K source 7684e9586f8dcc738af08a1cdceb024cc184f426 |

## Transformations

- GPL-3.0.txt: `tail -n +46 LICENSE`; no other change.
- Anime4K.MIT.txt: take lines 8-29, strip each leading `///` and one following space (blank `///` lines become empty lines); LF endings, final newline.
- All others: unmodified copies.

SMBClient and LibTrueHD are not linked into Spotter and are intentionally not disclosed.
