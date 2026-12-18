import SafariServices
import SwiftUI

/// Presents the official BibleGateway passage page cleanly inside Apple's in-app browser sheet,
/// with a single Done button back to the note and Preaching Assistant.
struct BibleGatewaySheet: UIViewControllerRepresentable {
    let url: URL
    let tintColor: UIColor

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true
        let controller = SFSafariViewController(url: url, configuration: config)
        controller.dismissButtonStyle = .done
        controller.preferredControlTintColor = tintColor
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {
        controller.preferredControlTintColor = tintColor
    }
}
