import CryptoKit
import Darwin
import Foundation

/// Who may enter the web page without typing the password again, and the passkeys a sign-in needs on top
/// of it. `web-auth.json` in the state dir (0600), written by `tly web` (sign-ins, new passkeys) and by the
/// app (revoking), always under a lock. Passkeys are required as soon as there is one.
public struct WebAuth: Codable, Equatable, Sendable {
    /// A browser that signed in. It keeps a key of its own instead of the password; here only its hash.
    public struct Device: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
        public var hash: String
        public var createdAt: Date
        public var lastSeen: Date
        public var expiresAt: Date
        /// The passkey it signed in with: removing that passkey signs it out.
        public var passkeyID: String?
    }

    public struct Passkey: Codable, Equatable, Identifiable, Sendable {
        /// Credential id, base64url.
        public var id: String
        public var name: String
        /// P-256 public key, x963.
        public var publicKey: Data
        public var signCount: UInt32
        /// The host of the page it was made on: browsers only offer it there.
        public var rpID: String
        public var createdAt: Date
        public var lastUsed: Date?
    }

    public var devices: [Device] = []
    public var passkeys: [Passkey] = []
    /// Until then one sign-in needs only the password (opened on the Mac, to let a new device in).
    public var openUntil: Date?
    /// The file is there but cannot be read: nobody gets in until it is reset on the Mac. Taking it for
    /// an empty one would silently turn the passkeys off.
    public var damaged = false

    private enum CodingKeys: String, CodingKey { case devices, passkeys, openUntil }

    public init() {}

    public static let lifetime: TimeInterval = 30 * 86400
    public static let openWindow: TimeInterval = 5 * 60

    public var requiresPasskey: Bool { damaged || !passkeys.isEmpty }

    // MARK: Devices

    /// Bound to the password: changing it makes every key useless.
    private static func hash(_ secret: String, password: String) -> String {
        SHA256.hash(data: Data("\(secret)|\(password)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// A name from the page, made safe to show.
    public static func cleanName(_ text: String?) -> String {
        let clean = String(String.UnicodeScalarView((text ?? "").unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        })).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "?" : String(clean.prefix(60))
    }

    /// Signs a browser in and returns the key it has to keep.
    public mutating func issue(name: String?, password: String, passkeyID: String? = nil, now: Date = Date()) -> String {
        devices.removeAll { $0.expiresAt <= now }
        let id = UUID(), secret = WebConfig.newToken()
        devices.append(Device(id: id, name: Self.cleanName(name), hash: Self.hash(secret, password: password), createdAt: now,
                              lastSeen: now, expiresAt: now + Self.lifetime, passkeyID: passkeyID))
        return "\(id.uuidString).\(secret)"
    }

    /// The device a key belongs to, if it still may enter.
    public func device(for key: String, password: String, now: Date = Date()) -> Device? {
        let parts = key.split(separator: ".", maxSplits: 1).map(String.init)
        guard !damaged, parts.count == 2, let id = UUID(uuidString: parts[0]),
              let device = devices.first(where: { $0.id == id }), device.expiresAt > now else { return nil }
        let a = Array(device.hash.utf8), b = Array(Self.hash(parts[1], password: password).utf8)
        guard a.count == b.count else { return nil }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 ? device : nil
    }

    /// Without passkeys a device in use stays in, as it always did; with them it signs in again every 30 days.
    public mutating func seen(_ id: UUID, now: Date = Date()) {
        guard let i = devices.firstIndex(where: { $0.id == id }), now.timeIntervalSince(devices[i].lastSeen) > 300 else { return }
        devices[i].lastSeen = now
        if passkeys.isEmpty { devices[i].expiresAt = now + Self.lifetime }
    }

    // MARK: Passkeys

    /// The first one signs out every other browser: they came in with the password alone.
    public mutating func add(_ passkey: Passkey, from device: UUID?, now: Date = Date()) {
        if passkeys.isEmpty { devices.removeAll { $0.id != device } }
        passkeys.append(passkey)
        if let i = devices.firstIndex(where: { $0.id == device }), devices[i].passkeyID == nil {
            devices[i].passkeyID = passkey.id
            devices[i].expiresAt = now + Self.lifetime
        }
    }

    public mutating func removePasskey(_ id: String) {
        passkeys.removeAll { $0.id == id }
        devices.removeAll { $0.passkeyID == id }
        if passkeys.isEmpty { openUntil = nil }
    }

    // MARK: File

    public static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("web-auth.json") }

    public static func load() -> WebAuth {
        var damaged = WebAuth()
        damaged.damaged = true
        do {
            return try JSONDecoder().decode(WebAuth.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return WebAuth()
        } catch {
            return damaged
        }
    }

    /// Reads, changes and writes the file under a lock. A damaged file is left alone (see `reset`), and
    /// false means that nothing was saved.
    @discardableResult
    public static func update(_ body: (inout WebAuth) -> Void) -> Bool {
        locked {
            var auth = load()
            guard !auth.damaged else { return false }
            let before = auth
            body(&auth)
            return auth == before || write(auth)
        }
    }

    /// Only from the Mac: no passkeys and every browser signed out.
    @discardableResult
    public static func reset() -> Bool { locked { write(WebAuth()) } }

    private static func write(_ auth: WebAuth) -> Bool {
        guard let data = try? JSONEncoder().encode(auth), (try? data.write(to: url, options: .atomic)) != nil else { return false }
        chmod(url.path, 0o600)
        return true
    }

    private static func locked(_ body: () -> Bool) -> Bool {
        let lock = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { return false }
        flock(lock, LOCK_EX)
        defer { flock(lock, LOCK_UN); close(lock) }
        return body()
    }
}

/// The server's side of WebAuthn, for the one algorithm every platform has (ES256). Attestation is not
/// asked for: what matters is that the same key signs later, not who made the authenticator.
public enum WebAuthn {
    public enum Failure: Error { case client, authenticator, key, signature, replayed }

    public static func newChallenge() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        arc4random_buf(&bytes, bytes.count)
        return encode(Data(bytes))
    }

    public static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ text: String?) -> Data? {
        guard let text else { return nil }
        let base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base + String(repeating: "=", count: (4 - base.count % 4) % 4))
    }

    /// A passkey belongs to the host of the page that made it.
    public static func rpID(origin: String) -> String? { URLComponents(string: origin)?.host?.lowercased() }

    private struct ClientData: Decodable {
        var type: String
        var challenge: String
        var origin: String
        var crossOrigin: Bool?
    }

    private static func checkClient(_ data: Data, type: String, challenge: String, origin: String) throws {
        guard let client = try? JSONDecoder().decode(ClientData.self, from: data), client.type == type,
              client.challenge == challenge, client.origin == origin, client.crossOrigin != true else { throw Failure.client }
    }

    /// Made for this host, with the person present (bit 0) and recognised by the device (bit 2).
    private static func checkAuthenticator(_ bytes: [UInt8], rpID: String) throws {
        guard bytes.count >= 37, Array(bytes[0..<32]) == Array(SHA256.hash(data: Data(rpID.utf8))),
              bytes[32] & 0x05 == 0x05 else { throw Failure.authenticator }
    }

    private static func count(_ bytes: [UInt8]) -> UInt32 { bytes[33..<37].reduce(0) { $0 << 8 | UInt32($1) } }

    /// The passkey a page just made.
    public static func register(clientData: Data, authData: Data, challenge: String, origin: String, name: String?,
                                now: Date = Date()) throws -> WebAuth.Passkey {
        guard let rpID = rpID(origin: origin) else { throw Failure.client }
        try checkClient(clientData, type: "webauthn.create", challenge: challenge, origin: origin)
        let bytes = [UInt8](authData)
        try checkAuthenticator(bytes, rpID: rpID)
        // After the counter: 16 bytes of model, the length of the id, the id and the key.
        guard bytes[32] & 0x40 != 0, bytes.count >= 55 else { throw Failure.authenticator }
        let length = Int(bytes[53]) * 256 + Int(bytes[54])
        guard (1...1023).contains(length), bytes.count >= 55 + length + 77 else { throw Failure.key }
        // An ES256 key in COSE has a single canonical form, so no CBOR reader is needed.
        let cose = Array(bytes[(55 + length)..<(55 + length + 77)])
        guard Array(cose[0..<10]) == [0xA5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 0x20],
              Array(cose[42..<45]) == [0x22, 0x58, 0x20] else { throw Failure.key }
        let publicKey = Data([4] + cose[10..<42] + cose[45..<77])
        guard (try? P256.Signing.PublicKey(x963Representation: publicKey)) != nil else { throw Failure.key }
        return WebAuth.Passkey(id: encode(Data(bytes[55..<(55 + length)])), name: WebAuth.cleanName(name), publicKey: publicKey,
                               signCount: count(bytes), rpID: rpID, createdAt: now)
    }

    /// Checks a sign-in and returns the passkey's new counter.
    public static func verify(_ passkey: WebAuth.Passkey, clientData: Data, authData: Data, signature: Data,
                              challenge: String, origin: String) throws -> UInt32 {
        try checkClient(clientData, type: "webauthn.get", challenge: challenge, origin: origin)
        guard rpID(origin: origin) == passkey.rpID else { throw Failure.client }
        let bytes = [UInt8](authData)
        try checkAuthenticator(bytes, rpID: passkey.rpID)
        guard let key = try? P256.Signing.PublicKey(x963Representation: passkey.publicKey),
              let ecdsa = try? P256.Signing.ECDSASignature(derRepresentation: signature),
              key.isValidSignature(ecdsa, for: authData + Data(SHA256.hash(data: clientData))) else { throw Failure.signature }
        // Synced passkeys always say 0. One that counts must go up, or there are two copies of it.
        let count = count(bytes)
        guard (count == 0 && passkey.signCount == 0) || count > passkey.signCount else { throw Failure.replayed }
        return count
    }
}
