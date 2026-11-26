import Foundation

/// Static About content: license/source disclosures and credits. No engine import; the
/// AetherEngine version is pinned here and compared with the runtime value by the app.
public enum AboutCatalog {
    public static let aetherEngineVersion = "7.70.0"

    public static let sourceURL = URL(string: "https://github.com/EmeraldPi/spotter")!
    public static let privacyPolicyURL = URL(string: "https://github.com/EmeraldPi/spotter/blob/main/PRIVACY.md")!
    public static let spotterLicenseNotice = "GPL-3.0 (version 3 only) with an App Store / DRM exception."
    public static let espnNotice = "Schedule data from ESPN. Spotter is not affiliated with ESPN."
    public static let contentNotice = "Spotter provides no content; users supply their own IPTV service."

    public static let disclosures: [OpenSourceDisclosure] = [
        OpenSourceDisclosure(
            id: "aetherengine", title: "AetherEngine",
            license: "LGPL-3.0 with exception",
            version: aetherEngineVersion,
            sourceURL: URL(string: "https://github.com/superuser404notfound/AetherEngine/tree/7.70.0")!,
            notices: ["Playback engine, used unmodified."],
            licenses: [.aetherEngine, .gpl3]),
        OpenSourceDisclosure(
            id: "ffmpeg", title: "FFmpeg",
            license: "LGPL-2.1-or-later",
            version: "FFmpegBuild 3.15.0",
            sourceURL: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/3.15.0")!,
            additionalSourceURLs: [URL(string: "https://github.com/superuser404notfound/FFmpegBuild/releases/tag/3.15.0")!],
            notices: ["Dynamically linked FFmpeg libraries; exact-build source and patches are in the linked FFmpegBuild release."],
            licenses: [.lgpl21]),
        OpenSourceDisclosure(
            id: "dav1d", title: "dav1d",
            license: "BSD-2-Clause", version: nil,
            sourceURL: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/3.15.0")!,
            licenses: [.dav1d]),
        OpenSourceDisclosure(
            id: "zimg", title: "zimg",
            license: "WTFPL", version: nil,
            sourceURL: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/3.15.0")!,
            licenses: [.zimg]),
        OpenSourceDisclosure(
            id: "libzvbi", title: "libzvbi",
            license: "LGPL-2.0-or-later, conveyed under LGPL-2.1; ure.c/ure.h under MIT",
            version: nil,
            sourceURL: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/3.15.0")!,
            licenses: [.lgpl21, .libzvbiMIT]),
        OpenSourceDisclosure(
            id: "libdovi", title: "libdovi",
            license: "MIT",
            version: "LibDovi 2.2.0 (libdovi 3.4.0)",
            sourceURL: URL(string: "https://github.com/superuser404notfound/LibDovi/tree/2.2.0")!,
            additionalSourceURLs: [URL(string: "https://github.com/quietvoid/dovi_tool/tree/libdovi-3.4.0")!],
            notices: [
                "Copyright quietvoid and contributors. Available under the MIT license (MIT option).",
            ],
            licenses: [.libdovi]),
        OpenSourceDisclosure(
            id: "anime4k", title: "Anime4K",
            license: "MIT", version: nil,
            sourceURL: URL(string: "https://github.com/bloc97/Anime4K/tree/7684e9586f8dcc738af08a1cdceb024cc184f426")!,
            notices: ["Copyright (c) 2019-2021 bloc97. All rights reserved."],
            licenses: [.anime4k]),
    ]

    public static let skills: [SkillCredit] = [
        SkillCredit(id: "swift-ios-skills", title: "swift-ios-skills",
                    url: URL(string: "https://github.com/dpearson2699/swift-ios-skills")!),
        SkillCredit(id: "ios-simulator-skill", title: "ios-simulator-skill",
                    url: URL(string: "https://github.com/conorluddy/ios-simulator-skill")!),
        SkillCredit(id: "superpowers", title: "Superpowers",
                    url: URL(string: "https://github.com/obra/superpowers")!),
    ]
}
