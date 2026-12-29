import AppKit
import DynoCore
import SwiftUI

enum LegalDocument: String, Identifiable, CaseIterable {
    case terms = "Terms of Use & EULA", privacy = "Privacy Notice", notices = "Third-Party Notices"
    var id: String { rawValue }
    var shortTitle: String { self == .terms ? "Terms" : self == .privacy ? "Privacy" : "Notices" }
    var filename: String {
        switch self {
        case .terms: return "TERMS"
        case .privacy: return "PRIVACY"
        case .notices: return "THIRD_PARTY_NOTICES"
        }
    }
}

enum LegalDocuments {
    static let configuration: ReleaseMetadata = {
        guard let resource = Bundle.main.resourceURL?.appendingPathComponent("Legal/release.json"), let data = try? Data(contentsOf: resource), let metadata = try? JSONDecoder().decode(ReleaseMetadata.self, from: data) else { return ReleaseMetadata() }
        return metadata
    }()

    static var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "local"
        return "\(version) (\(build))"
    }

    static func text(for document: LegalDocument) -> String {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Legal/\(document.filename).md"), let value = try? String(contentsOf: url, encoding: .utf8) else {
            return "Document unavailable. Launch the packaged Dyno.app to read the bundled legal documents. Contact support@saryam.com if this continues."
        }
        return value
    }
}

struct LegalDocumentView: View {
    @Environment(\.dismiss) private var dismiss
    let document: LegalDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(document.rawValue).font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(DynoButtonStyle()).keyboardShortcut(.cancelAction)
            }
            if !LegalDocuments.configuration.legalReviewApproved {
                Text("Release-review draft — publisher approval is still required.")
                    .font(.callout).foregroundStyle(DynoPalette.secondary)
            }
            Rectangle().fill(DynoPalette.hairline).frame(height: 1)
            LegalText(document: document)
        }
        .padding(24).frame(width: 620, height: 640)
        .background(DynoPalette.canvas).focusEffectDisabled()
    }
}

/// The text of one document. It starts at the top again for another one.
struct LegalText: View {
    let document: LegalDocument
    var size: CGFloat = 14

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: size) {
                ForEach(Array(LegalDocuments.text(for: document).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    if paragraph.hasPrefix("# ") {
                        Text(paragraph.dropFirst(2)).font(.system(size: size + 5, weight: .semibold))
                    } else if paragraph.hasPrefix("## ") {
                        Text(paragraph.dropFirst(3)).font(.system(size: size + 1, weight: .semibold)).padding(.top, 6)
                    } else if paragraph.hasPrefix("### ") {
                        Text(paragraph.dropFirst(4)).font(.system(size: size, weight: .semibold)).padding(.top, 2)
                    } else {
                        Text(paragraph).font(.system(size: size)).lineSpacing(size * 0.28)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(.trailing, 10)
        }.id(document)
    }
}
