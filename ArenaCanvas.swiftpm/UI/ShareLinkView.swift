import SwiftUI
import UIKit

struct SharedLink: Identifiable {
    let id = UUID()
    let url: URL
    let isPrivateChannel: Bool
}

/// Sheet for a read-only board link: share it, copy it, or preview it in the browser.
struct ShareLinkView: View {
    let link: SharedLink
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Label("Anyone with this link can view the board: your layout, notes and drawing. They can't change it.",
                      systemImage: "eye")
                    .font(.callout)
                if link.isPrivateChannel {
                    Label("This channel is private, so its blocks won't load for people without access. Notes and drawing still show.",
                          systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Text("The link is a snapshot. Share a new one after you change the board.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ShareLink(item: link.url) {
                    Label("Share Link", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.black)

                HStack {
                    Button {
                        UIPasteboard.general.url = link.url
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    Link(destination: link.url) {
                        Label("Preview", systemImage: "safari")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .buttonStyle(.bordered)

                Text("\(link.url.absoluteString.count.formatted()) characters · viewer: \(link.url.host ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(24)
            .navigationTitle("View-Only Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
