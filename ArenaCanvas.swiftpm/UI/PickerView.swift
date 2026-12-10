import SwiftUI

@MainActor
struct PickerView: View {
    @ObservedObject var model: BoardModel
    @State private var input = ""
    @State private var recents: [RecentBoard] = BoardStorage.recents()
    @State private var token = UserDefaults.standard.string(forKey: "arenaToken") ?? ""
    @State private var showToken = false
    @State private var viewerURL = BoardLink.viewerURL
    @State private var error: String?
    @FocusState private var focused: Bool

    private let examples = ["arena-influences"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                (Text("Are.na ").bold() + Text("Canvas").foregroundStyle(.secondary))
                    .font(.system(size: 48))
                    .padding(.bottom, 8)
                Text("Lay out any Are.na channel on an infinite board. Draw on it with Apple Pencil, arrange it with your fingers.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 28)

                HStack(spacing: 10) {
                    TextField("are.na/someone/channel-slug", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit(openInput)
                        .padding(.horizontal, 16)
                        .frame(height: 52)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.1)))
                    Button("Open", action: openInput)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(.black)
                }
                if let error {
                    Text(error).foregroundStyle(.red).font(.callout).padding(.top, 8)
                }
                HStack(spacing: 4) {
                    Text("Try:").foregroundStyle(.secondary)
                    ForEach(examples, id: \.self) { s in
                        Button(s) { model.open(s) }
                    }
                }
                .font(.callout)
                .padding(.top, 12)

                if !recents.isEmpty {
                    Text("YOUR BOARDS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                        .padding(.bottom, 8)
                    VStack(spacing: 0) {
                        ForEach(recents) { r in
                            HStack {
                                Button {
                                    model.open(r.slug)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.title).font(.headline).foregroundStyle(.primary)
                                        Text([r.owner, "\(r.count) blocks"].compactMap { $0 }.joined(separator: " · "))
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Menu {
                                    Button("Forget Layout & Drawing", role: .destructive) {
                                        BoardStorage.delete(r.slug)
                                        recents = BoardStorage.recents()
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                }
                            }
                            .padding(.horizontal, 16)
                            if r.id != recents.last?.id { Divider().padding(.leading, 16) }
                        }
                    }
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                }

                DisclosureGroup(isExpanded: $showToken) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SecureField("Personal access token", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                            Button("Save") {
                                model.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
                                showToken = false
                            }
                            .buttonStyle(.bordered)
                        }
                        Text("Create one at are.na/developers. It's stored on this iPad and only sent to api.are.na.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text("View-only links open in")
                            .font(.footnote.weight(.semibold)).padding(.top, 12)
                        TextField(BoardLink.defaultViewerURL, text: $viewerURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .onSubmit { BoardLink.viewerURL = viewerURL }
                            .onChange(of: viewerURL) { _, v in BoardLink.viewerURL = v }
                        Text("Where the web viewer (the web/ folder) is hosted.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(token.isEmpty ? "Settings: access token, share links" : "Settings (access token saved)")
                        .font(.callout)
                }
                .padding(.top, 36)
            }
            .frame(maxWidth: 580)
            .padding(.horizontal, 24)
            .padding(.vertical, 60)
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.957, green: 0.957, blue: 0.949).ignoresSafeArea())
        .onAppear { recents = BoardStorage.recents() }
    }

    private func openInput() {
        guard let slug = ArenaAPI.parseChannelInput(input) else {
            error = ArenaError.badChannelInput.errorDescription
            return
        }
        error = nil
        model.open(slug)
    }
}
