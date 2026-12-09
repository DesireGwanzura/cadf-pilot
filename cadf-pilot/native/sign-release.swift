import Foundation
import CryptoKit
let args = CommandLine.arguments
if args.count == 4 && args[1] == "generate" {
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.base64EncodedString().write(toFile: args[2], atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: args[2])
    try key.publicKey.rawRepresentation.base64EncodedString().write(toFile: args[3], atomically: true, encoding: .utf8)
} else if args.count == 5 && args[1] == "sign" {
    let encoded = try String(contentsOfFile: args[2], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let raw = Data(base64Encoded: encoded) else { fatalError("Invalid signing key") }
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    let signature = try key.signature(for: Data(contentsOf: URL(fileURLWithPath: args[3])))
    try signature.base64EncodedString().write(toFile: args[4], atomically: true, encoding: .utf8)
} else {
    fatalError("Usage: generate PRIVATE PUBLIC | sign PRIVATE ARCHIVE SIGNATURE")
}
