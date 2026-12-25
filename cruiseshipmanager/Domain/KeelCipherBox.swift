import CryptoKit
import Foundation

enum KeelCipherBox {
    static func keelOpenPlaintextStringFromBase64(_ combinedBase64: String, passphrase: String) throws -> String {
        guard let combined = Data(base64Encoded: combinedBase64) else {
            throw KeelCipherFault.invalidCiphertext
        }
        let key = KeelDerivedKeyRing.keelSymmetricKey(from: passphrase)
        let sealedBox = try AES.GCM.SealedBox(combined: combined)
        let plaintext = try AES.GCM.open(sealedBox, using: key)
        guard let string = String(data: plaintext, encoding: .utf8) else {
            throw KeelCipherFault.invalidPlaintext
        }
        return string
    }
}

enum KeelDerivedKeyRing {
    static func keelSymmetricKey(from passphrase: String) -> SymmetricKey {
        SymmetricKey(data: SHA256.hash(data: Data(passphrase.utf8)))
    }
}

private enum KeelCipherFault: Error {
    case invalidCiphertext
    case invalidPlaintext
}

struct KeelLaneDocument {
    let url: URL

    static func keelDecode(_ data: Data) throws -> KeelLaneDocument {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = object[KeelLexicon.jsonURL] as? String,
              let url = URL(string: raw) else {
            throw URLError(.cannotParseResponse)
        }
        return KeelLaneDocument(url: url)
    }
}

struct KeelRemotePins {
    let encryptedEndpoint: String
    let token: String
    let userTrust: String

    static func keelDecode(_ data: Data) throws -> KeelRemotePins {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let encryptedEndpoint = object[KeelLexicon.jsonEncrypted] as? String,
              let token = object[KeelLexicon.jsonToken] as? String,
              let userTrust = object[KeelLexicon.jsonTrust] as? String,
              !encryptedEndpoint.isEmpty, !token.isEmpty, !userTrust.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        return KeelRemotePins(encryptedEndpoint: encryptedEndpoint, token: token, userTrust: userTrust)
    }
}
