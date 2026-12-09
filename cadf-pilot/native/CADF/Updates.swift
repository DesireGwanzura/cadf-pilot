import SwiftUI
import AppKit
import CryptoKit

@MainActor final class AppUpdates: ObservableObject {
    @Published var status = ""
    @Published var ready: URL?
    @Published var checking = false
    private let repository = "https://api.github.com/repos/DesireGwanzura/cadf-pilot/releases/latest"

    func check() async {
        guard !checking, ready == nil else { return }
        checking = true; defer { checking = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: URL(string: repository)!)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = release["tag_name"] as? String,
                  let assets = release["assets"] as? [[String: Any]] else { status = "No published Mac update yet"; return }
            let commit = Bundle.main.object(forInfoDictionaryKey: "CADFCommit") as? String ?? ""
            guard tag != "mac-" + commit else { status = "Up to date"; return }
            func asset(_ name: String) -> URL? {
                guard let path = assets.first(where: { $0["name"] as? String == name })?["browser_download_url"] as? String,
                      path.hasPrefix("https://github.com/DesireGwanzura/cadf-pilot/releases/download/") else { return nil }
                return URL(string: path)
            }
            guard let archiveURL = asset("CADF-macOS-arm64.zip"), let signatureURL = asset("CADF-macOS-arm64.zip.sig"),
                  let encoded = Bundle.main.object(forInfoDictionaryKey: "CADFUpdatePublicKey") as? String,
                  let keyData = Data(base64Encoded: encoded) else { throw URLError(.cannotParseResponse) }
            status = "Downloading verified update…"
            let (archive, archiveResponse) = try await URLSession.shared.data(from: archiveURL)
            let (signature, signatureResponse) = try await URLSession.shared.data(from: signatureURL)
            guard (archiveResponse as? HTTPURLResponse)?.statusCode == 200,
                  (signatureResponse as? HTTPURLResponse)?.statusCode == 200,
                  archive.count < 50_000_000,
                  let text = String(data: signature, encoding: .utf8),
                  let signatureData = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                  try Curve25519.Signing.PublicKey(rawRepresentation: keyData).isValidSignature(signatureData, for: archive) else {
                throw NSError(domain: "CADF", code: 1, userInfo: [NSLocalizedDescriptionKey: "Update signature was not accepted."])
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cadf-update-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let zip = folder.appendingPathComponent("release.zip")
            try archive.write(to: zip)
            let unzip = Process(); unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, folder.path]; try unzip.run(); unzip.waitUntilExit()
            let app = folder.appendingPathComponent("CADF.app")
            guard unzip.terminationStatus == 0, Bundle(url: app)?.bundleIdentifier == "com.cadf.workspace" else { throw URLError(.cannotDecodeContentData) }
            let verify = Process(); verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            verify.arguments = ["--verify", "--deep", "--strict", app.path]; try verify.run(); verify.waitUntilExit()
            guard verify.terminationStatus == 0 else { throw URLError(.secureConnectionFailed) }
            ready = app; status = "Update ready — restart when convenient"
        } catch { status = "Update check: " + error.localizedDescription }
    }

    func install() {
        guard let source = ready else { return }
        let destination = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) else { status = "Move CADF into your user Applications folder to update."; return }
        do {
            let helper = Process(); helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", """
            sleep 2
            backup="$2.previous"
            /usr/bin/ditto "$2" "$backup" || exit 1
            if /usr/bin/ditto "$1" "$2"; then
                /usr/bin/open "$2"
            else
                /usr/bin/ditto "$backup" "$2"
                /usr/bin/open "$2"
            fi
            """, "cadf-verified-update", source.path, destination.path]
            try helper.run(); NSApplication.shared.terminate(nil)
        } catch { status = error.localizedDescription }
    }
}
