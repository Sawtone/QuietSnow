import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// Universal animation slots open to every QuietSnow pet (built-in, DIY, or Codex Pets).
public enum PetAnimationKind: String, CaseIterable, Codable, Sendable {
    case idle
    case stretch
    case read
    case puff
    case rice
    case sleep
    case tea
    case hang
    case peek
    case clear
    case clearLeft
    case happy

    /// Cozy resting vignettes eligible for long random bottom/floating loops.
    public static let cozyVignettes: [PetAnimationKind] = [
        .read, .rice, .sleep, .tea, .puff, .stretch
    ]
}

public struct PetAnimationSpec: Equatable, Sendable {
    public let row: Int
    public let startCol: Int
    public let frames: Int
    public let fps: Double

    public init(row: Int, startCol: Int = 0, frames: Int, fps: Double) {
        self.row = max(0, row)
        self.startCol = max(0, startCol)
        self.frames = max(1, frames)
        self.fps = max(1, fps)
    }
}

public struct PetPackManifest: Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let author: String
    public let description: String
    public let spritesheetFile: String
    public let columns: Int
    public let rows: Int
    public let displaySize: CGSize
    public let pixelated: Bool
    public let facingLeftByDefault: Bool
    public let animations: [PetAnimationKind: PetAnimationSpec]
    public let sourceTag: String // "built-in" | "diy" | "codex"

    public var availableCozyVignettes: [PetAnimationKind] {
        PetAnimationKind.cozyVignettes.filter { animations[$0] != nil }
    }

    public func animation(for kind: PetAnimationKind) -> PetAnimationSpec {
        if let exact = animations[kind] { return exact }
        switch kind {
        case .clearLeft:
            return animations[.clear] ?? animations[.idle] ?? PetAnimationSpec(row: 0, frames: 1, fps: 4)
        case .hang:
            return animations[.stretch] ?? animations[.happy] ?? animations[.idle] ?? PetAnimationSpec(row: 0, frames: 1, fps: 4)
        case .peek:
            return animations[.puff] ?? animations[.idle] ?? PetAnimationSpec(row: 0, frames: 1, fps: 4)
        case .rice, .sleep, .tea, .stretch, .read, .puff, .happy, .clear:
            return animations[.idle] ?? PetAnimationSpec(row: 0, frames: 1, fps: 4)
        case .idle:
            return PetAnimationSpec(row: 0, frames: 1, fps: 4)
        }
    }
}

public final class LoadedPetPack: @unchecked Sendable {
    public let manifest: PetPackManifest
    public let cellWidth: Int
    public let cellHeight: Int
    /// Lightweight 64×64 thumbnail for menu/pill pickers so inactive packs never hold full sheets in RAM.
    public let avatar: CGImage?
    private let sheetURL: URL?
    private var cachedSheet: CGImage?
    private var frameCache: [String: CGImage] = [:]

    public var sheet: CGImage {
        if let existing = cachedSheet { return existing }
        if let url = sheetURL, let reloaded = PetPackLoader.loadCGImage(at: url) {
            cachedSheet = reloaded
            return reloaded
        }
        // Fallback only if constructed in-memory without a file URL
        return avatar!
    }

    public init?(manifest: PetPackManifest, sheet: CGImage, sheetURL: URL? = nil, retainSheet: Bool = true) {
        guard manifest.columns > 0, manifest.rows > 0,
              sheet.width >= manifest.columns, sheet.height >= manifest.rows else { return nil }
        self.manifest = manifest
        self.cellWidth = sheet.width / manifest.columns
        self.cellHeight = sheet.height / manifest.rows
        self.sheetURL = sheetURL
        let idleSpec = manifest.animation(for: .idle)
        let col = max(0, min(manifest.columns - 1, idleSpec.startCol))
        let row = max(0, min(manifest.rows - 1, idleSpec.row))
        let idleRect = CGRect(x: col * cellWidth, y: row * cellHeight, width: cellWidth, height: cellHeight)
        self.avatar = sheet.cropping(to: idleRect).flatMap { Self.makeThumbnail($0, maxSide: 64) }
        // Only retain the full decoded sheet immediately when requested or when no disk URL exists
        self.cachedSheet = (retainSheet || sheetURL == nil) ? sheet : nil
    }

    /// Releases the full uncompressed sprite sheet & cropped frame cache for inactive packs.
    public func releaseSheetCache() {
        guard sheetURL != nil else { return }
        cachedSheet = nil
        frameCache.removeAll(keepingCapacity: false)
    }

    public func frame(for kind: PetAnimationKind, index: Int) -> CGImage? {
        let spec = manifest.animation(for: kind)
        let col = max(0, min(manifest.columns - 1, spec.startCol + (index % max(1, spec.frames))))
        let row = max(0, min(manifest.rows - 1, spec.row))
        let key = "\(row)_\(col)"
        if let cached = frameCache[key] { return cached }
        let backing = self.sheet
        let rect = CGRect(x: col * cellWidth, y: row * cellHeight, width: cellWidth, height: cellHeight)
        guard let cropped = backing.cropping(to: rect) else { return nil }
        frameCache[key] = cropped
        return cropped
    }

    private static func makeThumbnail(_ source: CGImage, maxSide: Int) -> CGImage? {
        let w = min(maxSide, max(1, source.width))
        let h = min(maxSide, max(1, source.height))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return source }
        ctx.interpolationQuality = .none
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? source
    }
}

public enum PetPackError: LocalizedError {
    case missingManifest
    case invalidManifest(String)
    case unsafePath(String)
    case invalidImage(String)
    case archiveExtractionFailed

    public var errorDescription: String? {
        switch self {
        case .missingManifest: return "未在宠物包中找到 pet.json 配置文件。"
        case .invalidManifest(let msg): return "pet.json 格式无效：\(msg)"
        case .unsafePath(let path): return "检测到不安全的路径引用：\(path)"
        case .invalidImage(let name): return "无法读取精灵图文件：\(name)"
        case .archiveExtractionFailed: return "解压宠物压缩包失败。"
        }
    }
}

private struct RawAnimationEntry: Decodable {
    let row: Int?
    let startCol: Int?
    let frames: Int?
    let fps: Double?
}

private struct RawPetJSON: Decodable {
    let schemaVersion: StringOrInt?
    let id: String?
    let slug: String?
    let name: String?
    let displayName: String?
    let author: String?
    let description: String?
    let spritesheet: String?
    let spritesheetPath: String?
    let columns: Int?
    let rows: Int?
    let spriteVersionNumber: Int?
    let displaySize: [Double]?
    let pixelated: Bool?
    let facing: String?
    let animations: [String: RawAnimationEntry]?
}

private enum StringOrInt: Decodable {
    case string(String)
    case int(Int)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let i = try? container.decode(Int.self) { self = .int(i); return }
        if let s = try? container.decode(String.self) { self = .string(s); return }
        throw DecodingError.typeMismatch(StringOrInt.self, .init(codingPath: decoder.codingPath, debugDescription: "Expected string or int"))
    }
}

public enum PetPackLoader {
    public static func load(from directory: URL, sourceTag: String = "diy") throws -> LoadedPetPack {
        let manifestURL = directory.appendingPathComponent("pet.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw PetPackError.missingManifest
        }
        let data = try Data(contentsOf: manifestURL)
        let raw: RawPetJSON
        do {
            raw = try JSONDecoder().decode(RawPetJSON.self, from: data)
        } catch {
            throw PetPackError.invalidManifest(error.localizedDescription)
        }

        let slug = (raw.id ?? raw.slug ?? directory.lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty, !slug.contains("/"), !slug.contains("..") else {
            throw PetPackError.unsafePath(slug)
        }

        let fm = FileManager.default
        let candidateSheets = [
            raw.spritesheetPath, raw.spritesheet,
            "spritesheet.webp", "spritesheet.png", "sprite.webp", "sprite.png"
        ].compactMap { $0 }
        guard let sheetName = candidateSheets.first(where: { name in
            !name.isEmpty && !name.contains("..") && !name.hasPrefix("/") &&
            fm.fileExists(atPath: directory.appendingPathComponent(name).path)
        }) else {
            let requested = raw.spritesheetPath ?? raw.spritesheet ?? "spritesheet.webp"
            if requested.contains("..") || requested.hasPrefix("/") {
                throw PetPackError.unsafePath(requested)
            }
            throw PetPackError.invalidImage(requested)
        }
        let sheetURL = directory.appendingPathComponent(sheetName)
        guard let image = loadCGImage(at: sheetURL) else {
            throw PetPackError.invalidImage(sheetName)
        }

        let rawAnims = raw.animations ?? [:]
        let isCodexGrid = (image.width == 1536 && (image.height == 1872 || image.height == 2288))
        let isCodexPack = raw.spriteVersionNumber != nil || raw.spritesheetPath != nil
            || rawAnims["running-right"] != nil || isCodexGrid
        var mapped: [PetAnimationKind: PetAnimationSpec] = [:]

        func pick(_ keys: [String], defaultRow: Int, defaultFrames: Int, defaultFPS: Double) -> PetAnimationSpec? {
            for key in keys {
                if let entry = rawAnims[key] {
                    return PetAnimationSpec(
                        row: entry.row ?? defaultRow,
                        startCol: entry.startCol ?? 0,
                        frames: entry.frames ?? defaultFrames,
                        fps: entry.fps ?? defaultFPS
                    )
                }
            }
            return nil
        }

        if isCodexPack && rawAnims.isEmpty {
            // Official Codex Pets / Petdex implicit row layout (rows 0..8)
            mapped[.idle]      = PetAnimationSpec(row: 0, frames: 6, fps: 7)
            mapped[.clear]     = PetAnimationSpec(row: 1, frames: 8, fps: 12)
            mapped[.clearLeft] = PetAnimationSpec(row: 2, frames: 8, fps: 12)
            mapped[.puff]      = PetAnimationSpec(row: 3, frames: 4, fps: 6)
            mapped[.happy]     = PetAnimationSpec(row: 4, frames: 5, fps: 8)
            mapped[.stretch]   = PetAnimationSpec(row: 6, frames: 6, fps: 6)
            mapped[.read]      = PetAnimationSpec(row: 8, frames: 6, fps: 6)
            mapped[.hang]      = PetAnimationSpec(row: 4, frames: 5, fps: 6)
            mapped[.peek]      = PetAnimationSpec(row: 3, frames: 4, fps: 5)
        } else {
            if let s = pick(["idle"], defaultRow: 0, defaultFrames: 4, defaultFPS: 4) { mapped[.idle] = s }
            if let s = pick(["stretch", "waiting"], defaultRow: 1, defaultFrames: 4, defaultFPS: 4) { mapped[.stretch] = s }
            if let s = pick(["read", "review", "thinking"], defaultRow: 2, defaultFrames: 4, defaultFPS: 4) { mapped[.read] = s }
            if let s = pick(["puff", "waving"], defaultRow: 3, defaultFrames: 4, defaultFPS: 4) { mapped[.puff] = s }
            if let s = pick(["rice", "eat"], defaultRow: 6, defaultFrames: 4, defaultFPS: 4) { mapped[.rice] = s }
            if let s = pick(["sleep", "nap"], defaultRow: 7, defaultFrames: 4, defaultFPS: 3) { mapped[.sleep] = s }
            if let s = pick(["tea", "coffee", "drink"], defaultRow: 8, defaultFrames: 4, defaultFPS: 4) { mapped[.tea] = s }
            if let s = pick(["hang", "bar"], defaultRow: 9, defaultFrames: 4, defaultFPS: 5) { mapped[.hang] = s }
            if let s = pick(["peek", "ledge", "side"], defaultRow: 10, defaultFrames: 4, defaultFPS: 4) { mapped[.peek] = s }
            if let s = pick(["clear", "running-right", "running"], defaultRow: isCodexPack ? 1 : 4, defaultFrames: isCodexPack ? 8 : 4, defaultFPS: isCodexPack ? 11 : 9) {
                mapped[.clear] = s
            }
            if let s = pick(["clear-left", "running-left"], defaultRow: 2, defaultFrames: isCodexPack ? 8 : 4, defaultFPS: isCodexPack ? 11 : 9) {
                mapped[.clearLeft] = s
            }
            if let s = pick(["happy", "jumping", "pat"], defaultRow: isCodexPack ? 4 : 5, defaultFrames: 4, defaultFPS: 7) {
                mapped[.happy] = s
            }
        }

        if mapped[.idle] == nil {
            mapped[.idle] = PetAnimationSpec(row: 0, frames: raw.columns ?? 4, fps: 4)
        }

        let maxCols = mapped.values.map { $0.startCol + $0.frames }.max() ?? 4
        let maxRow = (mapped.values.map(\.row).max() ?? 0) + 1
        let columns: Int
        let rows: Int
        if let c = raw.columns, let r = raw.rows, c > 0, r > 0 {
            columns = c
            rows = r
        } else if isCodexPack {
            columns = 8
            rows = (raw.spriteVersionNumber == 2 || image.height == 2288) ? 11 : max(9, maxRow)
        } else {
            columns = max(1, maxCols)
            rows = max(1, maxRow)
        }

        let size: CGSize
        if let ds = raw.displaySize, ds.count == 2, ds[0] >= 24, ds[1] >= 24, ds[0] <= 128, ds[1] <= 128 {
            size = CGSize(width: ds[0], height: ds[1])
        } else if isCodexPack {
            size = CGSize(width: 56, height: 60)
        } else {
            size = CGSize(width: 60, height: 60)
        }

        let manifest = PetPackManifest(
            id: slug,
            displayName: raw.displayName ?? raw.name ?? slug,
            author: raw.author ?? "Community",
            description: raw.description ?? "",
            spritesheetFile: sheetName,
            columns: columns,
            rows: rows,
            displaySize: size,
            pixelated: raw.pixelated ?? true,
            facingLeftByDefault: raw.facing?.lowercased() == "left",
            animations: mapped,
            sourceTag: isCodexPack && sourceTag == "diy" ? "codex" : sourceTag
        )
        guard let loaded = LoadedPetPack(manifest: manifest, sheet: image, sheetURL: sheetURL, retainSheet: false) else {
            throw PetPackError.invalidImage(sheetName)
        }
        return loaded
    }

    fileprivate static func loadCGImage(at url: URL) -> CGImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return cg
        }
        guard let nsImage = NSImage(contentsOf: url) else { return nil }
        return nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

public final class PetPackStore {
    public static let userPetsDirectory: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("QuietSnow/Pets", isDirectory: true)
    }()

    public static func ensureUserPetsDirectory() -> URL {
        try? FileManager.default.createDirectory(at: userPetsDirectory, withIntermediateDirectories: true)
        return userPetsDirectory
    }

    /// Preferred built-in ordering: flagship DeepSeek Whale-chan first!
    private static let builtInOrder = ["whale-chan", "oneko", "ferris", "capybara"]

    public static func discoverAll(bundleResourcesURL: URL? = Bundle.main.resourceURL) -> [LoadedPetPack] {
        var packs: [LoadedPetPack] = []
        var seen = Set<String>()

        func appendPack(_ pack: LoadedPetPack) {
            guard seen.insert(pack.manifest.id).inserted else { return }
            packs.append(pack)
        }

        // 1. Bundled flagship built-in packs
        if let bundledPets = bundleResourcesURL?.appendingPathComponent("Pets", isDirectory: true) {
            let loaded = loadDirectoryChildren(bundledPets, sourceTag: "built-in")
            let sorted = loaded.sorted { a, b in
                let ia = builtInOrder.firstIndex(of: a.manifest.id) ?? 999
                let ib = builtInOrder.firstIndex(of: b.manifest.id) ?? 999
                return ia != ib ? ia < ib : a.manifest.id < b.manifest.id
            }
            for pack in sorted { appendPack(pack) }
        }

        // 2. Fallback only if no bundled packs exist (e.g. headless test runner)
        if packs.isEmpty {
            for pack in BuiltInSprites.makeFallbackPacks() { appendPack(pack) }
        }

        // 3. User-imported DIY packs
        for pack in loadDirectoryChildren(userPetsDirectory, sourceTag: "diy") {
            appendPack(pack)
        }

        // 4. Community Codex Pets / Petdex packs if installed locally
        let home = FileManager.default.homeDirectoryForCurrentUser
        for communityDir in [
            home.appendingPathComponent(".codex/pets", isDirectory: true),
            home.appendingPathComponent(".petdex/pets", isDirectory: true)
        ] {
            for pack in loadDirectoryChildren(communityDir, sourceTag: "codex") {
                appendPack(pack)
            }
        }

        return packs
    }

    private static func loadDirectoryChildren(_ root: URL, sourceTag: String) -> [LoadedPetPack] {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        return children.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { return nil }
            return try? PetPackLoader.load(from: url, sourceTag: sourceTag)
        }
    }

    /// Safely validates and installs a folder or .zip/.snowpet DIY pet pack.
    public static func importPack(from url: URL) throws -> LoadedPetPack {
        let fm = FileManager.default
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let stagingDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("QuietSnowImport-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let sourceDir: URL
        if isDir {
            sourceDir = url
        } else {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-xk", url.path, stagingDir.path]
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                throw PetPackError.archiveExtractionFailed
            }
            if fm.fileExists(atPath: stagingDir.appendingPathComponent("pet.json").path) {
                sourceDir = stagingDir
            } else if let nested = (try? fm.contentsOfDirectory(
                at: stagingDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            ))?.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("pet.json").path) }) {
                sourceDir = nested
            } else {
                throw PetPackError.missingManifest
            }
        }

        let validated = try PetPackLoader.load(from: sourceDir, sourceTag: "diy")
        let destRoot = ensureUserPetsDirectory()
        let destDir = destRoot.appendingPathComponent(validated.manifest.id, isDirectory: true)
        if fm.fileExists(atPath: destDir.path) {
            try fm.removeItem(at: destDir)
        }
        try fm.copyItem(at: sourceDir, to: destDir)
        return try PetPackLoader.load(from: destDir, sourceTag: "diy")
    }
}
