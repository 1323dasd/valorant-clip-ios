import SwiftUI
import PhotosUI
import AVKit

@MainActor
public final class ClipViewModel: ObservableObject {
    @Published public var selectedItem: PhotosPickerItem? = nil {
        didSet { Task { await loadSelectedVideo() } }
    }
    
    @Published public var showingFileImporter: Bool = false
    
    @Published public var currentAsset: AVAsset? = nil
    @Published public var player: AVPlayer? = nil
    @Published public var isAnalyzing: Bool = false
    @Published public var analysisProgress: Float = 0
    @Published public var detectedSegments: [HighlightSegment] = []
    
    @Published public var isExporting: Bool = false
    @Published public var exportProgress: Float = 0
    @Published public var exportConfig = ExportConfig()
    
    @Published public var statusMessage: String = "请选择一个游戏或生活录像开始剪辑"
    @Published public var alertMessage: String? = nil
    @Published public var showAlert: Bool = false
    
    private let detector = HighlightDetector()
    private let renderEngine = VideoRenderEngine()
    
    public init() {}
    
    public func loadSelectedVideo() async {
        guard let item = selectedItem else { return }
        statusMessage = "正在读取视频..."
        do {
            guard let movie = try await item.loadTransferable(type: MovieTransferable.self) else {
                throw NSError(domain: "GameClip", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法解析该视频文件"])
            }
            let asset = AVURLAsset(url: movie.url)
            self.currentAsset = asset
            self.player = AVPlayer(url: movie.url)
            self.statusMessage = "视频已加载，点击「AI 高光」提取精彩镜头"
            self.detectedSegments = []
        } catch {
            showError("视频载入失败: \(error.localizedDescription)")
        }
    }
    
    public func loadVideoFromFile(url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            showError("无法获得文件读取权限")
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        
        do {
            let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: tempCopy)
            try FileManager.default.copyItem(at: url, to: tempCopy)
            
            let asset = AVURLAsset(url: tempCopy)
            self.currentAsset = asset
            self.player = AVPlayer(url: tempCopy)
            self.statusMessage = "文件已载入，点击「AI 高光」提取精彩镜头"
            self.detectedSegments = []
        } catch {
            showError("载入文件失败: \(error.localizedDescription)")
        }
    }
    
    public func runAIHighlightDetection() {
        guard let asset = currentAsset else { return }
        isAnalyzing = true
        analysisProgress = 0
        statusMessage = "正在分析音频能量峰值与动作关键帧..."
        
        Task {
            do {
                let segments = try await detector.detectHighlights(from: asset, windowDuration: 6.0) { progress in
                    Task { @MainActor in
                        self.analysisProgress = progress
                    }
                }
                self.detectedSegments = segments
                self.isAnalyzing = false
                self.statusMessage = "分析完成！识别到 \(segments.count) 处精彩高光"
            } catch {
                self.isAnalyzing = false
                self.showError("分析失败: \(error.localizedDescription)")
            }
        }
    }
    
    public func exportAndSaveMontage() {
        guard let asset = currentAsset, !detectedSegments.isEmpty else { return }
        isExporting = true
        exportProgress = 0
        statusMessage = "正在应用慢动作重映射并导出无水印高光集锦..."
        
        Task {
            do {
                let fileURL = try await renderEngine.exportMontage(
                    asset: asset,
                    segments: detectedSegments,
                    config: exportConfig
                ) { progress in
                    Task { @MainActor in
                        self.exportProgress = progress
                    }
                }
                
                try await renderEngine.saveToPhotosAlbum(fileURL: fileURL)
                self.isExporting = false
                self.statusMessage = "🎉 导出成功！视频已无损保存至系统相册"
                self.showError("恭喜！高光无水印视频已保存到您的相册。")
            } catch {
                self.isExporting = false
                self.showError("导出失败: \(error.localizedDescription)")
            }
        }
    }
    
    private func showError(_ message: String) {
        self.alertMessage = message
        self.showAlert = true
    }
}

/// 支持从相册高效读取视频的 Transferable 模型
struct MovieTransferable: Transferable {
    let url: URL
    
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(received.file.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return MovieTransferable(url: copy)
        }
    }
}
