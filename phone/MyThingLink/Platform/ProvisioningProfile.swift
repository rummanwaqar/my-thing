import Foundation

/// The signing profile Xcode embedded in this build. With a free (Personal Team) account
/// it expires 7 days after install, after which iOS won't launch the app at all.
enum ProvisioningProfile {
    /// nil in the simulator or if the profile can't be read.
    static let expiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              // The file is CMS-signed; the plist inside is plain XML.
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil),
              let dict = plist as? [String: Any]
        else { return nil }
        return dict["ExpirationDate"] as? Date
    }()
}
