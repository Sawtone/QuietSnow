import Foundation

struct SemanticVersion: Comparable, Equatable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let stripped = (trimmed.hasPrefix("v") || trimmed.hasPrefix("V"))
            ? String(trimmed.dropFirst())
            : trimmed
        let core = stripped.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? stripped
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        self.major = numbers[0]
        self.minor = numbers[1]
        self.patch = numbers.count == 3 ? numbers[2] : 0
    }

    var displayString: String {
        "v\(major).\(minor).\(patch)"
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

struct UpdateRelease: Equatable, Sendable {
    let version: SemanticVersion
    let tagName: String
    let pageURL: URL

    private struct GitHubReleasePayload: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
    }

    /// Pure parser for GitHub `/releases/latest` JSON. Returns non-nil only when a stable
    /// release is strictly newer than `currentVersion` and points to an HTTPS page.
    static func parse(jsonData: Data, currentVersion: SemanticVersion) -> UpdateRelease? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: jsonData) else {
            return nil
        }
        if payload.draft == true || payload.prerelease == true {
            return nil
        }
        guard let latest = SemanticVersion(parsing: payload.tag_name),
              latest > currentVersion,
              let url = URL(string: payload.html_url),
              url.scheme?.lowercased() == "https" else {
            return nil
        }
        return UpdateRelease(version: latest, tagName: payload.tag_name, pageURL: url)
    }
}

enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case available(UpdateRelease)
}

@MainActor
final class UpdateChecker {
    nonisolated static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/Sawtone/QuietSnow/releases/latest")!
    nonisolated static let minimumAutoCheckInterval: TimeInterval = 24 * 60 * 60
    nonisolated static let startupDelay: TimeInterval = 10.0
    private static let lastCheckDefaultsKey = "lastUpdateCheckAt"

    let currentVersion: SemanticVersion
    private let defaults: UserDefaults
    private let onStateChange: (UpdateCheckState) -> Void
    private(set) var state: UpdateCheckState = .idle {
        didSet { onStateChange(state) }
    }

    private var scheduledTask: Task<Void, Never>?
    private var activeTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?

    init(
        currentVersion: SemanticVersion = UpdateChecker.currentAppVersion(),
        defaults: UserDefaults = .standard,
        onStateChange: @escaping (UpdateCheckState) -> Void
    ) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.onStateChange = onStateChange
    }

    deinit {
        scheduledTask?.cancel()
        activeTask?.cancel()
        resetTask?.cancel()
    }

    nonisolated static func currentAppVersion(bundle: Bundle = .main) -> SemanticVersion {
        if let raw = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
           let parsed = SemanticVersion(parsing: raw) {
            return parsed
        }
        return SemanticVersion(1, 0, 0)
    }

    nonisolated static func shouldAutoCheck(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= minimumAutoCheckInterval
    }

    func scheduleStartupCheckIfNeeded() {
        let last = defaults.object(forKey: Self.lastCheckDefaultsKey) as? Date
        guard Self.shouldAutoCheck(lastCheck: last) else { return }
        scheduledTask?.cancel()
        scheduledTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.startupDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.checkNow(manual: false)
        }
    }

    func checkNow(manual: Bool) {
        if case .checking = state { return }
        resetTask?.cancel()
        activeTask?.cancel()
        if manual {
            state = .checking
        }
        let version = currentVersion
        activeTask = Task { [weak self] in
            let release = await Self.fetchLatestRelease(currentVersion: version)
            guard !Task.isCancelled, let self else { return }
            self.defaults.set(Date(), forKey: Self.lastCheckDefaultsKey)
            if let release {
                self.state = .available(release)
            } else if manual {
                self.state = .upToDate
                self.resetTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    guard !Task.isCancelled, let self else { return }
                    if case .upToDate = self.state {
                        self.state = .idle
                    }
                }
            } else {
                self.state = .idle
            }
        }
    }

    private nonisolated static func fetchLatestRelease(currentVersion: SemanticVersion) async -> UpdateRelease? {
        var request = URLRequest(url: latestReleaseEndpoint)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("QuietSnow/\(currentVersion.displayString)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return UpdateRelease.parse(jsonData: data, currentVersion: currentVersion)
        } catch {
            return nil
        }
    }
}
