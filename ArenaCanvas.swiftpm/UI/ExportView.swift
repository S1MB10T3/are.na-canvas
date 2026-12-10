import SwiftUI

struct ExportView: View {
    let exported: ExportedImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(uiImage: exported.image)
                    .resizable()
                    .scaledToFit()
                    .background(Color(white: 0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(maxHeight: .infinity)
                ShareLink(item: exported.url, preview: SharePreview("Board", image: Image(uiImage: exported.image))) {
                    Label("Share or Save Image", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.black)
                Text("\(Int(exported.image.size.width * exported.image.scale)) × \(Int(exported.image.size.height * exported.image.scale)) px")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
