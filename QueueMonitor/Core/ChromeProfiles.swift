import Foundation

/// One Chrome profile, as Chrome itself records it.
struct ChromeProfile: Identifiable, Hashable, Sendable {
    /// The folder name Chrome uses on disk and on the command line —
    /// "Default", "Profile 3", … This is what `--profile-directory` wants.
    let directory: String
    /// The name shown in Chrome's own profile menu.
    let name: String

    var id: String { directory }
    var display: String { name.isEmpty ? directory : "\(name)  (\(directory))" }
}

/// Reads Chrome's `Local State` file to find out which profiles exist.
///
/// `~/Library/Application Support/Google/Chrome` is NOT TCC-protected, so no
/// permission is involved here. But the **App Sandbox must stay off**: with it
/// on, `applicationSupportDirectory` silently redirects into a per-app
/// container and the app reports "Chrome has never been run" instead of a
/// permission error. That exact trap cost a day on Chrome Profile Maker.
///
/// This reader never writes. Creating and renaming profiles is Profile Maker's
/// job, and mixing the two is how a 200-profile `Local State` gets corrupted.
enum ChromeProfileReader {

    static func defaultLocalStateURL() -> URL {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        return home.appendingPathComponent("Library/Application Support/Google/Chrome/Local State")
    }

    /// Parse the JSON. Pure, so the tests can feed it fixtures.
    static func parse(_ data: Data) -> [ChromeProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any]
        else { return [] }

        let profiles: [ChromeProfile] = cache.compactMap { key, value in
            let name = (value as? [String: Any])?["name"] as? String ?? ""
            return ChromeProfile(directory: key, name: name)
        }
        return profiles.sorted { naturalLess($0.directory, $1.directory) }
    }

    static func load(from url: URL? = nil) -> [ChromeProfile] {
        let target = url ?? defaultLocalStateURL()
        guard let data = try? Data(contentsOf: target) else { return [] }
        return parse(data)
    }

    /// "Profile 2" must sort before "Profile 10". Plain string comparison puts
    /// 10 first, which makes a 60-profile list impossible to read.
    static func naturalLess(_ a: String, _ b: String) -> Bool {
        // "Default" always leads — it is the profile Chrome opens by itself.
        if a == "Default" && b != "Default" { return true }
        if b == "Default" && a != "Default" { return false }

        let (aPrefix, aNumber) = splitTrailingNumber(a)
        let (bPrefix, bNumber) = splitTrailingNumber(b)
        if aPrefix == bPrefix, let x = aNumber, let y = bNumber { return x < y }
        return a.localizedStandardCompare(b) == .orderedAscending
    }

    static func splitTrailingNumber(_ s: String) -> (String, Int?) {
        let digits = s.reversed().prefix { $0.isNumber }
        guard !digits.isEmpty else { return (s, nil) }
        let numberText = String(digits.reversed())
        let prefix = String(s.dropLast(numberText.count))
        return (prefix, Int(numberText))
    }
}
