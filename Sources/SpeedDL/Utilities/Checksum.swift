import Foundation
import CryptoKit

enum ChecksumType: String, CaseIterable {
    case md5 = "MD5"
    case sha256 = "SHA-256"
}

enum ChecksumVerifier {
    static func verify(filePath: String, expected: String, type: ChecksumType) throws -> Bool {
        let computed = try compute(filePath: filePath, type: type)
        return computed.lowercased() == expected.lowercased()
    }

    static func compute(filePath: String, type: ChecksumType) throws -> String {
        let fileURL = URL(fileURLWithPath: filePath)
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)

        switch type {
        case .md5:
            let digest = Insecure.MD5.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        case .sha256:
            let digest = SHA256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        }
    }
}
