import SwiftUI

struct DetailView: View {
    let block: Block
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let url = block.image?.large {
                        AsyncImage(url: url) { img in
                            img.resizable().scaledToFit()
                        } placeholder: {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                        }
                        .frame(maxWidth: .infinity)
                        .background(Color(white: 0.95))
                    } else if let text = block.text {
                        Text(text)
                            .font(.title3)
                            .textSelection(.enabled)
                            .padding(24)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(block.type.rawValue.uppercased())
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if let title = block.title { Text(title).font(.title2.weight(.semibold)) }
                        if let user = block.user { Text("Added by \(user)").foregroundStyle(.secondary) }
                        if let d = block.description, !d.isEmpty {
                            Text(d).textSelection(.enabled).padding(.top, 6)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Link(destination: block.arenaURL) { Label("Open in Are.na", systemImage: "safari") }
                        if let src = block.sourceURL {
                            Link(destination: src) { Label(src.host ?? "Source", systemImage: "link") }
                        }
                        if let a = block.attachmentURL {
                            Link(destination: a) { Label(block.attachmentFilename ?? "Attachment", systemImage: "doc") }
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(24)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
