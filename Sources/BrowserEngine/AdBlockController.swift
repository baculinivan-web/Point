import CryptoKit
import Foundation
import Observation
import WebKit

/// One compiled filter shared by regular, private, restored, and popup tabs.
@MainActor
@Observable
public final class AdBlockController {
    public static let shared = AdBlockController()
    public static let defaultsKey = "point.adBlock.enabled"

    public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.defaultsKey)
            let activeControllers = controllers.allObjects
            if isEnabled, ruleList == nil {
                for controller in activeControllers {
                    Task { [weak self, weak controller] in
                        guard let self, let controller else { return }
                        await prepare(controller)
                    }
                }
            } else {
                for controller in activeControllers { apply(to: controller) }
            }
        }
    }
    public private(set) var hasFailed = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let controllers = NSHashTable<WKUserContentController>.weakObjects()
    @ObservationIgnored private let protectedControllers = NSHashTable<WKUserContentController>.weakObjects()
    @ObservationIgnored private var ruleList: WKContentRuleList?
    @ObservationIgnored private var compilation: Task<WKContentRuleList, Error>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.defaultsKey) as? Bool ?? true
    }

    /// Fast synchronous check so already-protected navigations avoid spawning an async Task.
    func isReady(for controller: WKUserContentController) -> Bool {
        guard isEnabled else { return true }
        guard ruleList != nil else { return false }
        apply(to: controller)
        return true
    }

    func register(_ controller: WKUserContentController) {
        controllers.add(controller)
        apply(to: controller)
        guard isEnabled, ruleList == nil else { return }
        Task { [weak self, weak controller] in
            guard let self, let controller else { return }
            await prepare(controller)
        }
    }

    /// Navigation waits here so the very first page is protected too.
    func prepare(_ controller: WKUserContentController) async {
        guard isEnabled else { return }
        if ruleList != nil {
            apply(to: controller)
            return
        }
        if compilation == nil {
            let bundle = Self.resourceBundle()
            compilation = Task {
                let (identifier, rulesURL) = try await Task.detached(priority: .userInitiated) {
                    try Self.resolveRuleMetadata(in: bundle)
                }.value
                guard let store = WKContentRuleListStore.default() else {
                    throw CocoaError(.fileReadUnknown)
                }
                let cached: WKContentRuleList? = await withCheckedContinuation { continuation in
                    store.lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                        continuation.resume(returning: list)
                    }
                }
                if let cached {
                    Self.pruneStaleRuleLists(keeping: identifier, in: store)
                    return cached
                }
                let encodedRules = try await Task.detached(priority: .userInitiated) {
                    let data = try Data(contentsOf: rulesURL)
                    return String(decoding: data, as: UTF8.self)
                }.value
                let compiled: WKContentRuleList = try await withCheckedThrowingContinuation { continuation in
                    store.compileContentRuleList(
                        forIdentifier: identifier,
                        encodedContentRuleList: encodedRules
                    ) { list, error in
                        if let list { continuation.resume(returning: list) }
                        else { continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile)) }
                    }
                }
                Self.pruneStaleRuleLists(keeping: identifier, in: store)
                return compiled
            }
        }
        do {
            ruleList = try await compilation!.value
            hasFailed = false
            apply(to: controller)
        } catch {
            compilation = nil
            hasFailed = true
        }
    }

    private static func pruneStaleRuleLists(
        keeping currentIdentifier: String,
        in store: WKContentRuleListStore
    ) {
        store.getAvailableContentRuleListIdentifiers { identifiers in
            guard let identifiers else { return }
            for id in identifiers where id.hasPrefix("point.adblock.") && id != currentIdentifier {
                store.removeContentRuleList(forIdentifier: id) { _ in }
            }
        }
    }

    private static func resourceBundle() -> Bundle {
        if let url = Bundle.main.resourceURL?.appending(path: "Browser_BrowserEngine.bundle"),
           let packaged = Bundle(url: url) {
            return packaged
        }
        return .module
    }

    private nonisolated static func resolveRuleMetadata(in bundle: Bundle) throws -> (String, URL) {
        guard let rulesURL = bundle.url(forResource: "rules", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        if let digestURL = bundle.url(forResource: "rules", withExtension: "sha256"),
           let raw = try? String(contentsOf: digestURL, encoding: .utf8) {
            let digest = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if digest.count == 64 {
                return ("point.adblock.\(digest)", rulesURL)
            }
        }
        let data = try Data(contentsOf: rulesURL)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return ("point.adblock.\(digest)", rulesURL)
    }

    private func apply(to controller: WKUserContentController) {
        guard let ruleList else { return }
        // Leave other WebKit content rule lists intact.
        if isEnabled, !protectedControllers.contains(controller) {
            controller.add(ruleList)
            protectedControllers.add(controller)
        } else if !isEnabled, protectedControllers.contains(controller) {
            controller.remove(ruleList)
            protectedControllers.remove(controller)
        }
    }
}
