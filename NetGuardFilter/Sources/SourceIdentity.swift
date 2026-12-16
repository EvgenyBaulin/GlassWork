import Foundation
import NetGuardCore
import NetworkExtension
import os
import Security

// @unchecked: the requirements are immutable CF objects (safe to share); the cache is lock-protected.
/// Verified signing identity of a flow's source process. Checked with the code-signing requirement of this
/// app (team + identifier) or of the system resolver (Apple-signed `com.apple.mDNSResponder`), never by a
/// name string. Cached per audit token: a token names one execution of one process, so the answer for it
/// cannot change.
final class SourceIdentity: @unchecked Sendable {
    static let cacheLimit = 4096
    static let resolverRequirement = #"identifier "com.apple.mDNSResponder" and anchor apple"#

    private let thisApp: SecRequirement?
    private let resolver: SecRequirement?
    private let cache = OSAllocatedUnfairLock<[Data: FlowSource]>(initialState: [:])

    init(appRequirement: String) {
        thisApp = Self.requirement(appRequirement)
        resolver = Self.requirement(Self.resolverRequirement)
    }

    /// The process that opened the flow; for a flow a system service opened on an app's behalf, that
    /// service (a resolver query made by mDNSResponder counts as the resolver).
    static func token(of flow: NEFilterFlow) -> Data? {
        flow.sourceProcessAuditToken ?? flow.sourceAppAuditToken
    }

    func source(token: Data?) -> FlowSource {
        guard let token else { return .other }
        if let cached = cache.withLock({ $0[token] }) {
            return cached
        }
        let verified = verify(token)
        cache.withLock { cache in
            if cache.count >= Self.cacheLimit {
                cache.removeAll(keepingCapacity: true)
            }
            cache[token] = verified
        }
        return verified
    }

    private func verify(_ token: Data) -> FlowSource {
        var code: SecCode?
        let attributes = [kSecGuestAttributeAudit as String: token] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else {
            return .other
        }
        if let thisApp, SecCodeCheckValidity(code, [], thisApp) == errSecSuccess {
            return .thisApp
        }
        if let resolver, SecCodeCheckValidity(code, [], resolver) == errSecSuccess {
            return .systemResolver
        }
        return .other
    }

    private static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }
}
