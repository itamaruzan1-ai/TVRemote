import Foundation
import Darwin

/// Finds the App Group this build was really signed with.
/// Re-signing tools (Flare) may rename the group, so we read it from our own entitlements
/// instead of trusting the hard-coded name.
enum SharedGroup {
    static let fallback = "group.com.gabriel.tvremote"

    static let groups: [String] = {
        let fromSig = entitlementGroups()
        if !fromSig.isEmpty { return fromSig }
        return provisionGroups()
    }()

    static let name: String = {
        let usable = groups.filter { !$0.contains("*") }
        return usable.first(where: { $0.lowercased().contains("tvremote") }) ?? usable.sorted().first ?? fallback
    }()

    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias CopyFn = @convention(c) (AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<AnyObject>?

    private static func entitlementGroups() -> [String] {
        guard let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
              let c = dlsym(h, "SecTaskCreateFromSelf"),
              let v = dlsym(h, "SecTaskCopyValueForEntitlement") else { return [] }
        let create = unsafeBitCast(c, to: CreateFn.self)
        let copy = unsafeBitCast(v, to: CopyFn.self)
        guard let task = create(nil)?.takeRetainedValue(),
              let val = copy(task, "com.apple.security.application-groups" as CFString, nil)?.takeRetainedValue()
        else { return [] }
        return (val as? [String]) ?? []
    }

    private static func provisionGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let a = text.range(of: "<?xml"),
              let b = text.range(of: "</plist>"),
              a.lowerBound < b.upperBound,
              let pdata = String(text[a.lowerBound..<b.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: pdata, options: [], format: nil) as? [String: Any],
              let ent = plist["Entitlements"] as? [String: Any],
              let g = ent["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return g
    }
}
