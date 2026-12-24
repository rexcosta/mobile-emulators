import Foundation

/// What the files of an AVD say about it: NAME.ini, which says where the AVD is, and the config.ini in there. nil for
/// what they don't say.
struct AVDInfo: Sendable, Equatable {
    var displayName: String?
    var apiLevel: Int?
    var hasGooglePlay: Bool?
}

extension AVDInfo {
    /// `read` gives the text of a file, or nil when there is none.
    init(name: String, environment: [String: String], home: String, read: (String) -> String?) {
        self.init()
        // Where the emulator looks for AVDs, in its order.
        var folders = [environment["ANDROID_AVD_HOME"]].compactMap(\.self)
        for root in [environment["ANDROID_PREFS_ROOT"], environment["ANDROID_SDK_HOME"]].compactMap(\.self) {
            folders += ["\(root)/avd", "\(root)/.android/avd"]
        }
        folders.append("\(home)/.android/avd")

        for folder in folders {
            guard let ini = read("\(folder)/\(name).ini") else { continue }
            // Next to its ini, or else at the path in there: an AVD from another Mac still has the path it had on that one.
            let path = Self.values(in: ini)["path"] ?? ""
            if let config = read("\(folder)/\(name).avd/config.ini") ?? read("\(path)/config.ini") {
                self.init(config: Self.values(in: config))
            }
            return
        }
    }

    private init(config: [String: String]) {
        displayName = config["avd.ini.displayname"]
        // Such as "system-images/android-36.1/google_apis_playstore/arm64-v8a/". A preview has a name for a level.
        for value in [config["image.sysdir.1"], config["target"]].compactMap(\.self) where apiLevel == nil {
            guard let start = value.range(of: "android-") else { continue }
            apiLevel = Int(value[start.upperBound...].prefix { $0.isASCII && $0.isNumber })
        }
        let tags = [config["tag.id"], config["tag.ids"]].compactMap(\.self).joined(separator: ",")
        if tags.contains("playstore") {
            hasGooglePlay = true
        } else if !tags.isEmpty, !tags.hasPrefix("android-wear") {  // An image for a watch can have it without saying so.
            hasGooglePlay = false
        }
    }

    /// The lines "key=value" of an ini file.
    private static func values(in text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { values[parts[0]] = parts[1] }
        }
        return values
    }
}
