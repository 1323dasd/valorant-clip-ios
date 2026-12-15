import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var showPicker = false
    @State private var player: AVPlayer?
    @State private var isImporting = false

    var body: some View {
        VStack(spacing: 16) {
            if let player = player {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "video.badge.plus")
                        .font(.system(size: 52))
                        .foregroundColor(.secondary)
                    Text("选择一段无畏契约录像")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Button {
                showPicker = true
            } label: {
                Label("选择录像", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isImporting)
            .padding(.horizontal)
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.movie, .video],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importVideo(from: url)
                }
            case .failure:
                break
            }
        }
    }

    private func importVideo(from url: URL) {
        isImporting = true
        let gotAccess = url.startAccessingSecurityScopedResource()
        defer {
            if gotAccess {
                url.stopAccessingSecurityScopedResource()
            }
            isImporting = false
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dest = docs.appendingPathComponent(url.lastPathComponent)

        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            player = AVPlayer(url: dest)
        } catch {
            player = AVPlayer(url: url)
        }
    }
}
