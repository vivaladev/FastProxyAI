import Foundation

enum AppResources {
    static func url(forResource name: String, withExtension ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext),
           FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        for bundle in resourceBundles() {
            if let url = bundle.url(forResource: name, withExtension: ext),
               FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    /// SwiftPM's `Bundle.module` traps when its generated accessor cannot see
    /// `CursorFastProxy_CursorFastProxy.bundle`. The accessor also bakes in the
    /// build directory (`/tmp/...` after `package-release.sh`), which disappears
    /// on reboot. Packaged apps keep files in `Contents/Resources`. `swift run`
    /// keeps them in the sibling bundle next to the executable.
    private static func resourceBundles() -> [Bundle] {
        let name = "CursorFastProxy_CursorFastProxy.bundle"
        var urls: [URL] = [
            Bundle.main.bundleURL.appendingPathComponent(name),
        ]
        if let executable = Bundle.main.executableURL {
            urls.append(executable.deletingLastPathComponent().appendingPathComponent(name))
        }
        var seen = Set<String>()
        var bundles: [Bundle] = []
        for url in urls where seen.insert(url.path).inserted {
            if let bundle = Bundle(url: url) {
                bundles.append(bundle)
            }
        }
        return bundles
    }
}
