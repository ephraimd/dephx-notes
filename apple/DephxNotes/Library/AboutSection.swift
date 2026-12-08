import SwiftUI

/// Who makes the app and the terms it is shared under. The same words are in the README and
/// LICENSE at the top of the project; change them together.
enum AppInfo {
    static let maker = "Adedamola Daniel"
    static let company = "Yconsoft Technologies"
    static let copyright = "\u{00A9} 2026 Yconsoft Technologies. All rights reserved."
    static let terms = "Free to use. It may not be copied, resold or reproduced for commercial purposes."
    static let source = URL(string: "https://github.com/ephraimd/dephx-notes")!
    static let license = URL(string: "https://github.com/ephraimd/dephx-notes/blob/main/LICENSE")!

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// The About part of Settings: the app's name and version, who made it, and its terms.
struct AboutSection: View {
    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image("LogoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dephx Notes").font(.headline)
                    Text("Version \(AppInfo.version)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            LabeledContent("Made by", value: AppInfo.maker)
            LabeledContent("A product of", value: AppInfo.company)
            Link("Terms of Use", destination: AppInfo.license)
            Link("Source Code", destination: AppInfo.source)
        } header: {
            Text("About")
        } footer: {
            Text("\(AppInfo.copyright) \(AppInfo.terms)")
        }
    }
}
