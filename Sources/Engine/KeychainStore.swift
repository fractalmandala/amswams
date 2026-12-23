import Foundation
import Security

/// The storage behind `KeychainStore`. The system implementation talks to the macOS keychain; the
/// in-memory one exists for tests and for hosts that must not touch the user's login keychain.
public protocol KeychainBackend: AnyObject {
    func write(_ secret: String, service: String, account: String) throws
    func read(service: String, account: String) throws -> String?
    func remove(service: String, account: String) throws
}

/// Generic-password items in the user's keychain, one per account (a connection profile id).
public final class SystemKeychainBackend: KeychainBackend {
    public init() {}

    public func write(_ secret: String, service: String, account: String) throws {
        let data = Data(secret.utf8)
        let identity = Self.identity(service: service, account: account)

        let updateStatus = SecItemUpdate(
            identity as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw Self.error(updateStatus, "could not update") }

        var insert = identity
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(insert as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw Self.error(addStatus, "could not store") }
    }

    public func read(service: String, account: String) throws -> String? {
        var query = Self.identity(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Self.error(status, "could not read") }
        guard let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw BridgeError("The stored key for '\(account)' is not readable text")
        }
        return secret
    }

    public func remove(service: String, account: String) throws {
        let status = SecItemDelete(Self.identity(service: service, account: account) as CFDictionary)
        // Deleting something that was never there is not a failure.
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Self.error(status, "could not delete")
        }
    }

    private static func identity(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func error(_ status: OSStatus, _ what: String) -> BridgeError {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
        return BridgeError("Keychain \(what) the key: \(reason)")
    }
}

/// A process-local backend. Never used by the shipping app — it exists so tests can exercise the
/// keychain semantics without writing to (or prompting for) the user's real login keychain.
public final class InMemoryKeychainBackend: KeychainBackend {
    private let lock = NSLock()
    private var items: [String: String] = [:]

    public init() {}

    public func write(_ secret: String, service: String, account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        items[Self.key(service, account)] = secret
    }

    public func read(service: String, account: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return items[Self.key(service, account)]
    }

    public func remove(service: String, account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        items.removeValue(forKey: Self.key(service, account))
    }

    private static func key(_ service: String, _ account: String) -> String { "\(service)\u{0}\(account)" }
}

/// API keys for connection profiles. Secrets only ever leave through `apiKey(for:)` in native code:
/// nothing here formats a secret into a log line, an event payload or a bridge reply.
public final class KeychainStore {
    private let service: String
    private let backend: KeychainBackend

    public init(service: String) {
        self.service = service
        self.backend = SystemKeychainBackend()
    }

    /// Test/host seam: same semantics, different storage.
    public init(service: String, backend: KeychainBackend) {
        self.service = service
        self.backend = backend
    }

    /// Stores (or replaces) the secret for an account. An empty or whitespace-only secret clears
    /// the entry instead, so a blank field in the UI can never leave a bogus key behind.
    public func set(_ secret: String, for account: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try backend.remove(service: service, account: account)
            return
        }
        try backend.write(trimmed, service: service, account: account)
    }

    public func secret(for account: String) throws -> String? {
        try backend.read(service: service, account: account)
    }

    public func delete(account: String) throws {
        try backend.remove(service: service, account: account)
    }

    public func has(account: String) -> Bool {
        readQuietly(account) != nil
    }

    /// A masked tail such as `…7f3a` for display. Never the whole secret: anything four characters
    /// or shorter is masked completely.
    public func hint(for account: String) -> String? {
        guard let secret = readQuietly(account), !secret.isEmpty else { return nil }
        let characters = Array(secret)
        guard characters.count > 4 else { return "…" + String(repeating: "•", count: characters.count) }
        return "…" + String(characters.suffix(4))
    }

    /// `has` and `hint` are non-throwing, so an unreadable keychain simply reads as "no key".
    private func readQuietly(_ account: String) -> String? {
        do {
            return try backend.read(service: service, account: account)
        } catch {
            return nil
        }
    }
}
