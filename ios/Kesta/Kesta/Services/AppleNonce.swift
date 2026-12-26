import CryptoKit
import Foundation
import Security

/// A one-time value for one Sign in with Apple request. Apple gets its hash and signs it into the
/// token it returns; Firebase gets the original and checks the two match, so a token taken from
/// another sign-in can't be used again.
struct AppleNonce {
    let raw: String

    init() {
        var bytes = [UInt8](repeating: 0, count: 32)
        // The system's own generator stands in if this one ever fails; it's cryptographically
        // secure on Apple platforms too.
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            for index in bytes.indices { bytes[index] = generator.next() }
        }
        raw = Self.hex(bytes)
    }

    /// What goes in the request to Apple.
    var hashed: String { Self.hex(SHA256.hash(data: Data(raw.utf8))) }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { byte in
            let digits = String(byte, radix: 16)
            return byte < 16 ? "0" + digits : digits
        }.joined()
    }
}

/// What Apple returned from one sign-in.
struct AppleAuthorization {
    /// Proves who signed in, for Firebase.
    let idToken: String
    let rawNonce: String
    /// Lets Firebase remove Kesta from the Apple Account when the athlete deletes their data. Good
    /// for a few minutes.
    let authorizationCode: String?
}
