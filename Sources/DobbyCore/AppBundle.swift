public enum AppBundle {
    /// "/Applications/X.app/Contents/Frameworks/Y.app/Contents/MacOS/Y" -> "/Applications/X.app"
    public static func outermostAppPath(in path: String) -> String? {
        var searchStart = path.startIndex
        while let range = path.range(of: ".app", range: searchStart..<path.endIndex) {
            if range.upperBound == path.endIndex || path[range.upperBound] == "/" {
                return String(path[..<range.upperBound])
            }
            searchStart = range.upperBound
        }
        return nil
    }

    public static func displayName(ofAppPath appPath: String) -> String {
        let trimmed = appPath.hasSuffix("/") ? appPath.dropLast() : Substring(appPath)
        let last: Substring
        if let slash = trimmed.lastIndex(of: "/") {
            last = trimmed[trimmed.index(after: slash)...]
        } else {
            last = trimmed
        }
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : String(last)
    }

    /// Name of the app an executable helps, or nil when it is the app's main executable or not part of an app.
    public static func owningAppName(ofExecutable path: String) -> String? {
        guard let appPath = outermostAppPath(in: path) else { return nil }
        let mainExecutableDir = appPath + "/Contents/MacOS/"
        if path.hasPrefix(mainExecutableDir), !path.dropFirst(mainExecutableDir.count).contains("/") {
            return nil
        }
        return displayName(ofAppPath: appPath)
    }
}
