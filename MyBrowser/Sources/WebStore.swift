import AppKit
import WebKit

/// Adding extensions straight from the Chrome Web Store: on an extension's page there, an
/// "Add to beababrowser" button downloads it from Google and installs it (no folders needed).
@MainActor
enum WebStore {
    static let storeHome = URL(string: "https://chromewebstore.google.com/category/extensions")!
    private static let handlerName = "beababrowserWebStore"

    /// The extension's ID if `url` is an extension's page in the Chrome Web Store.
    static func extensionID(in url: URL?) -> String? {
        guard let url, let host = url.host?.lowercased(),
              host == "chromewebstore.google.com" || (host == "chrome.google.com" && url.path.hasPrefix("/webstore")) else { return nil }
        return url.pathComponents.reversed().first { id in
            id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
        }
    }

    static func install(in controller: WKUserContentController) {
        let source = """
        (() => {
          if (location.hostname !== 'chromewebstore.google.com') return;
          let button;
          const update = () => {
            const m = location.pathname.match(/\\/detail\\/(?:[^/]+\\/)?([a-p]{32})/);
            if (!m) { if (button) button.style.display = 'none'; return; }
            if (!button) {
              button = document.createElement('button');
              button.textContent = 'Add to beababrowser';
              button.style.cssText = 'position:fixed;right:24px;bottom:24px;z-index:2147483647;padding:12px 22px;border:0;'
                + 'border-radius:22px;background:#1a73e8;color:#fff;font:600 15px -apple-system,sans-serif;cursor:pointer;'
                + 'box-shadow:0 4px 14px rgba(0,0,0,.3)';
              button.onclick = () => {
                const id = location.pathname.match(/([a-p]{32})/);
                if (id) window.webkit.messageHandlers.beababrowserWebStore.postMessage(id[1]);
                button.textContent = 'Adding…';
                setTimeout(() => { button.textContent = 'Add to beababrowser'; }, 4000);
              };
              document.documentElement.appendChild(button);
            }
            button.style.display = '';
          };
          setInterval(update, 1000);
          update();
        })();
        """
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true, in: .defaultClient))
        controller.add(Handler.shared, contentWorld: .defaultClient, name: handlerName)
    }

    final class Handler: NSObject, WKScriptMessageHandler {
        static let shared = Handler()
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            MainActor.assumeIsolated {
                guard message.frameInfo.isMainFrame, let id = message.body as? String,
                      WebStore.extensionID(in: message.webView?.url) == id else { return }
                WebStore.add(id: id, window: message.webView?.window)
            }
        }
    }

    /// Downloads an extension from the Chrome Web Store and installs it.
    static func add(id: String, window: NSWindow?) {
        guard #available(macOS 15.4, *) else { tell("This Mac needs macOS 15.4 or newer for extensions.", window); return }
        Task { @MainActor in
            do {
                let folder = try await download(id: id)
                ExtensionInstaller.install([ExtensionManager.ChromeExtension(name: id, version: "", profile: "", folder: folder)], window: window)
            } catch {
                tell("Couldn't add this extension: \(error.localizedDescription)", window)
            }
        }
    }

    /// Used by the automatic test: downloads and unpacks an extension without installing it.
    static func testDownload(id: String) {
        Task { @MainActor in
            do {
                let folder = try await download(id: id)
                let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                NSLog("MyBrowser webstore test: ok, %d files, manifest found", files.count)
            } catch {
                NSLog("MyBrowser webstore test: failed: %@", error.localizedDescription)
            }
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Fetches the extension's package from Google and unpacks it into a temporary folder.
    private static func download(id: String) async throws -> URL {
        var parts = URLComponents(string: "https://clients2.google.com/service/update2/crx")!
        parts.queryItems = [
            URLQueryItem(name: "response", value: "redirect"),
            URLQueryItem(name: "prodversion", value: "131.0.0.0"),
            URLQueryItem(name: "acceptformat", value: "crx2,crx3"),
            URLQueryItem(name: "x", value: "id=\(id)&uc"),
        ]
        let (data, response) = try await URLSession.shared.data(from: parts.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count > 16 else {
            throw Failure(errorDescription: "Google didn't send the extension (it may not be available).")
        }
        let zip = try zipPart(of: data)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("webstore-\(UUID().uuidString)", isDirectory: true)
        let folder = temp.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let zipFile = temp.appendingPathComponent("extension.zip")
        try zip.write(to: zipFile)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipFile.path, folder.path]
        try unzip.run()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { unzip.waitUntilExit(); done.resume() }
        }
        guard unzip.terminationStatus == 0,
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) else {
            throw Failure(errorDescription: "The download couldn't be unpacked.")
        }
        return folder
    }

    /// A Chrome extension package (.crx) is a small signed header followed by an ordinary zip.
    private static func zipPart(of data: Data) throws -> Data {
        let bytes = [UInt8](data)
        func le32(_ at: Int) -> Int {
            Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
        }
        if bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return data }   // already a zip
        guard bytes.starts(with: Array("Cr24".utf8)) else {
            throw Failure(errorDescription: "Google sent something that isn't an extension.")
        }
        let start: Int
        switch le32(4) {
        case 3: start = 12 + le32(8)
        case 2 where bytes.count > 16: start = 16 + le32(8) + le32(12)
        default: throw Failure(errorDescription: "This extension uses a package format that isn't supported.")
        }
        guard start < bytes.count else { throw Failure(errorDescription: "The download was incomplete.") }
        return Data(bytes[start...])
    }

    private static func tell(_ text: String, _ window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = "Extensions"
        alert.informativeText = text
        if let window { alert.beginSheetModal(for: window, completionHandler: nil) } else { alert.runModal() }
    }
}
