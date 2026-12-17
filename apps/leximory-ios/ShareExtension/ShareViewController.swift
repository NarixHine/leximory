import UIKit
import UniformTypeIdentifiers

/// Opens a shared web page in Leximory's browser. The extension shows no interface of its own
/// unless iOS declines to bring Leximory forward.
final class ShareViewController: UIViewController {
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task { await share() }
    }

    private func share() async {
        guard let page = await sharedPage(), let link = BrowserShareLink.url(opening: page) else { return finish() }
        if await open(link) { return finish() }
        BrowserShareInbox.store(page)
        let alert = UIAlertController(title: String(localized: "请打开 Leximory"), message: String(localized: "这个网页会在 Leximory 的浏览器中打开。"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "好"), style: .default) { [weak self] _ in self?.finish() })
        present(alert, animated: true)
    }

    private func sharedPage() async -> URL? {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let page: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            if let page, BrowserShareLink.isWeb(page) { return page }
        }
        return nil
    }

    /// Share extensions have no `openURL`; the host application in the responder chain does.
    private func open(_ url: URL) async -> Bool {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication { return await application.open(url) }
            responder = current.next
        }
        return false
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
