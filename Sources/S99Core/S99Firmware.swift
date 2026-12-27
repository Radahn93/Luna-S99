import Foundation

/// A keyboard firmware version such as 1.14.
public struct S99FirmwareVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    /// Accepts "V1.14" from the web site and "v1.14" from the keyboard.
    public init?(_ text: String) {
        let digits = text.trimmingCharacters(in: .whitespaces).drop { $0 == "v" || $0 == "V" }
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let major = Int(parts[0]), let minor = Int(parts[1]), major >= 0, minor >= 0 else { return nil }
        self.init(major: major, minor: minor)
    }

    public var description: String { "\(major)." + String(format: "%02d", minor) }

    public static func < (a: Self, b: Self) -> Bool { (a.major, a.minor) < (b.major, b.minor) }
}

public struct S99FirmwareRelease: Equatable, Sendable {
    public let version: S99FirmwareVersion
    /// Taken from the installer's file name; older installers may lack one.
    public let date: Date?

    public init(version: S99FirmwareVersion, date: Date?) {
        self.version = version
        self.date = date
    }

    public func isNewer(than installed: S99FirmwareVersion) -> Bool { version > installed }
}

public enum S99FirmwareError: LocalizedError, Equatable {
    case unreadable
    case notListed
    case server(Int)

    public var errorDescription: String? {
        switch self {
        case .unreadable: return "官网返回的内容无法识别"
        case .notListed: return "官网的清单里没有找到 S99 的固件"
        case .server(let code): return "官网暂时无法访问（\(code)）"
        }
    }
}

/// Looks up the newest S99 firmware in the list behind VGN's own download page.
///
/// The web driver asks a different service (`/api/vhub/path`), which has no entry for the S99 and
/// would always look like "no update".
public enum S99FirmwareService {
    public static let listURL = URL(string: "https://www.vgnlab.com.cn/api/drive/list")!
    public static let downloadPage = URL(string: "https://download.vgnlab.com.cn/firmware")!

    /// Sends nothing about the keyboard or the user.
    public static func latestRelease() async throws -> S99FirmwareRelease {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpShouldSetCookies = false
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh)"]
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: listURL)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw S99FirmwareError.server(code) }
        return try latestRelease(in: data)
    }

    static func latestRelease(in data: Data) throws -> S99FirmwareRelease {
        // Read loosely: an oddly shaped entry for another product must not hide the S99.
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let categories = root["data"] as? [[String: Any]] else { throw S99FirmwareError.unreadable }

        let groups = categories
            .flatMap { $0["product_list"] as? [[String: Any]] ?? [] }
            .filter { isS99($0["product_name"] as? String ?? "") }
            .flatMap { $0["download_links"] as? [[String: Any]] ?? [] }
            // The receiver has its own firmware with unrelated version numbers.
            .filter { ($0["link_name"] as? String ?? "").contains("键盘固件") }

        let releases = groups
            .flatMap { $0["links"] as? [[String: Any]] ?? [] }
            .compactMap { link -> S99FirmwareRelease? in
                guard let version = S99FirmwareVersion(link["type"] as? String ?? "") else { return nil }
                return S99FirmwareRelease(version: version, date: releaseDate(in: link["url"] as? String ?? ""))
            }
        guard let newest = releases.max(by: { $0.version < $1.version }) else { throw S99FirmwareError.notListed }
        return newest
    }

    /// "VGN S99/PRO" is ours; a future "S99V2" would not be.
    private static func isS99(_ product: String) -> Bool {
        product.uppercased().split { !$0.isLetter && !$0.isNumber }.contains("S99")
    }

    /// Installers are named like `VGN-S99-CSC298-V0114-20231020.exe`.
    private static func releaseDate(in url: String) -> Date? {
        guard let match = url.range(of: #"-20\d{6}\.exe$"#, options: .regularExpression) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter.date(from: String(url[match].dropFirst().prefix(8)))
    }
}
