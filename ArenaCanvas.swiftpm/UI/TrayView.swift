import SwiftUI

/// Blocks in the channel that aren't on the board. Tap to place, or drag onto the canvas.
@MainActor
struct TrayView: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        let blocks = model.offBoardBlocks
        NavigationStack {
            Group {
                if blocks.isEmpty {
                    ContentUnavailableView(
                        "Everything's on the board",
                        systemImage: "square.on.square.dashed",
                        description: Text("Blocks you remove from the board show up here.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                            ForEach(blocks) { b in
                                TrayThumb(block: b)
                                    .onTapGesture {
                                        if let c = model.canvas?.viewCenter() { model.place(blockId: b.id, at: c) }
                                    }
                                    .onDrag { NSItemProvider(object: TrayPayload.string(for: b.id) as NSString) }
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("Off the Board")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct TrayThumb: View {
    let block: Block

    var body: some View {
        Color.white
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url = block.image?.small {
                    AsyncImage(url: url) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        Color(white: 0.92)
                    }
                } else {
                    Text(block.text ?? block.displayTitle)
                        .font(.system(size: 10))
                        .foregroundStyle(block.type == .channel ? Color.green : Color.primary)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}
