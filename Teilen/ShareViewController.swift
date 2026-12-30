import UIKit
import UniformTypeIdentifiers

/// Nimmt Fotos und PDFs aus dem Teilen-Menü an und legt sie für die App bereit.
final class ShareViewController: UIViewController {
    private let spinner = UIActivityIndicatorView(style: .large)
    private var hasStarted = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        spinner.startAnimating()
        center(spinner)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        Task { await receive() }
    }

    private func receive() async {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        do {
            let batch = try Inbox.begin()
            do {
                var count = 0
                for provider in providers where try await Self.copy(provider, number: count + 1, to: batch) { count += 1 }
                guard count > 0 else { throw CocoaError(.fileReadUnsupportedScheme) }
                try Inbox.finish(batch)
            } catch {
                try? FileManager.default.removeItem(at: batch)
                throw error
            }
            await showSuccess()
            extensionContext?.completeRequest(returningItems: nil)
        } catch {
            let alert = UIAlertController(title: String(localized: "Das hat nicht geklappt"), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in self?.extensionContext?.cancelRequest(withError: error) })
            present(alert, animated: true)
        }
    }

    /// Kopiert einen Anhang als Datei, ohne ihn ganz in den Speicher zu laden. Falsch, wenn es weder Bild noch PDF ist.
    private static func copy(_ provider: NSItemProvider, number: Int, to batch: URL) async throws -> Bool {
        let isPDF = provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
        guard isPDF || provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else { return false }
        let type = isPDF ? UTType.pdf : .image, name = provider.suggestedName.map { ($0 as NSString).deletingPathExtension }
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                    // Die Datei gibt es nur bis zum Ende dieses Aufrufs.
                    continuation.resume(with: Result {
                        guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                        let target = Inbox.file(number, name: name ?? url.deletingPathExtension().lastPathComponent, extension: isPDF ? "pdf" : url.pathExtension.isEmpty ? "jpg" : url.pathExtension, in: batch)
                        try FileManager.default.copyItem(at: url, to: target)
                    })
                }
            }
        } catch {
            // Manche Apps, etwa die Bildschirmfoto-Bearbeitung, geben nur ein Bild ohne Datei weiter.
            guard !isPDF, provider.canLoadObject(ofClass: UIImage.self) else { throw error }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                _ = provider.loadObject(ofClass: UIImage.self) { image, failure in
                    continuation.resume(with: Result {
                        guard let data = (image as? UIImage)?.jpegData(compressionQuality: 0.92) else { throw failure ?? error }
                        try data.write(to: Inbox.file(number, name: name ?? String(localized: "Bild"), extension: "jpg", in: batch), options: .atomic)
                    })
                }
            }
        }
        return true
    }

    private func showSuccess() async {
        spinner.removeFromSuperview()
        let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(textStyle: .largeTitle, scale: .large)))
        check.tintColor = .systemGreen
        center(check)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Fertig"))
        try? await Task.sleep(for: .milliseconds(700))
    }

    private func center(_ subview: UIView) {
        subview.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subview)
        NSLayoutConstraint.activate([subview.centerXAnchor.constraint(equalTo: view.centerXAnchor), subview.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
    }
}
