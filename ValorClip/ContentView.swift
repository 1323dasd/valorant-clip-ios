import SwiftUI
import AVKit
import Photos
import UniformTypeIdentifiers

struct ContentView: View {
    // 导入
    @State private var showPicker = false
    @State private var isImporting = false
    @State private var player: AVPlayer?
    @State private var assetURL: URL?

    // 播放
    @State private var duration: Double = 0
    @State private var currentTime: Double = 0
    @State private var scrubTime: Double = 0
    @State private var isScrubbing = false
    @State private var isPlaying = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?

    // 打点
    @State private var inPoint: Double?
    @State private var outPoint: Double?

    // 导出
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var statusMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                // 视频画面
                if let player = player {
                    VideoPlayer(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .frame(height: 230)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "video.badge.plus")
                            .font(.system(size: 52))
                            .foregroundColor(.secondary)
                        Text("选择一段无畏契约录像")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 230)
                }

                // 时间显示
                HStack {
                    Text(formatTime(currentTime))
                        .foregroundColor(inPoint == nil ? .primary : .orange)
                    Spacer()
                    if let o = outPoint {
                        Text("出点 \(formatTime(o))").foregroundColor(.orange)
                    }
                    Spacer()
                    Text(formatTime(duration))
                }
                .font(.system(.footnote, design: .monospaced))
                .padding(.horizontal)

                // 进度滑块
                Slider(
                    value: $scrubTime,
                    in: 0...max(duration, 0.01),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if editing {
                            player?.pause()
                        } else {
                            player?.seek(
                                to: CMTime(seconds: scrubTime, preferredTimescale: 600),
                                toleranceBefore: .zero,
                                toleranceAfter: .zero
                            )
                            currentTime = scrubTime
                            if isPlaying { player?.play() }
                        }
                    }
                )
                .disabled(player == nil || duration <= 0)
                .padding(.horizontal)

                // 播放控制
                HStack(spacing: 28) {
                    Button { seek(by: -5) } label: {
                        Image(systemName: "gobackward.5").font(.system(size: 26))
                    }
                    Button { togglePlay() } label: {
                        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 48))
                    }
                    Button { seek(by: 5) } label: {
                        Image(systemName: "goforward.5").font(.system(size: 26))
                    }
                }

                // 打点
                HStack(spacing: 10) {
                    Button {
                        inPoint = currentTime
                        if let o = outPoint, o <= currentTime { outPoint = nil }
                    } label: {
                        Label("入点", systemImage: "flag.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .disabled(player == nil)

                    Button {
                        outPoint = currentTime
                    } label: {
                        Label("出点", systemImage: "flag.checkered")
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .disabled(player == nil || inPoint == nil)

                    Button {
                        inPoint = nil
                        outPoint = nil
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(inPoint == nil && outPoint == nil)
                }
                .disabled(isExporting)

                // 片段信息
                if let i = inPoint {
                    Text(segmentLabel(in: i, out: outPoint))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                // 导出进度
                if isExporting {
                    ProgressView(value: exportProgress)
                        .padding(.horizontal)
                    Text("导出中 \(Int(exportProgress * 100))%")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                // 导出按钮
                Button {
                    exportSegment()
                } label: {
                    Label("导出片段到相册", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(player == nil || inPoint == nil || outPoint == nil || isExporting)
                .padding(.horizontal)

                if let msg = statusMessage {
                    Text(msg)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                // 重新选片
                Button {
                    showPicker = true
                } label: {
                    Label("选择录像", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isImporting)
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.movie, .video],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                importVideo(from: url)
            }
        }
        .onDisappear {
            cleanupObservers()
        }
    }

    // MARK: - 导入

    private func importVideo(from url: URL) {
        isImporting = true
        let gotAccess = url.startAccessingSecurityScopedResource()
        defer {
            if gotAccess { url.stopAccessingSecurityScopedResource() }
            isImporting = false
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dest = docs.appendingPathComponent(url.lastPathComponent)

        let finalURL: URL
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            finalURL = dest
        } catch {
            finalURL = url
        }

        setupPlayer(with: finalURL)
    }

    private func setupPlayer(with url: URL) {
        cleanupObservers()

        let p = AVPlayer(url: url)
        player = p
        assetURL = url
        currentTime = 0
        scrubTime = 0
        duration = 0
        inPoint = nil
        outPoint = nil
        statusMessage = nil
        isPlaying = false

        // 读取时长（异步加载）
        let asset = AVURLAsset(url: url)
        Task {
            do {
                let d = try await asset.load(.duration)
                let sec = CMTimeGetSeconds(d)
                if sec.isFinite && sec > 0 {
                    duration = sec
                }
            } catch {
                duration = 0
            }
        }

        // 每 0.1 秒刷新当前时间
        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { t in
            let sec = CMTimeGetSeconds(t)
            if !isScrubbing {
                currentTime = sec
                scrubTime = sec
            }
        }

        // 播放结束通知
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: p.currentItem,
            queue: .main
        ) { _ in
            isPlaying = false
        }

        p.play()
        isPlaying = true
    }

    private func cleanupObservers() {
        if let t = timeObserver, let p = player {
            p.removeTimeObserver(t)
        }
        timeObserver = nil
        if let o = endObserver {
            NotificationCenter.default.removeObserver(o)
        }
        endObserver = nil
    }

    // MARK: - 播放控制

    private func togglePlay() {
        guard let p = player else { return }
        if isPlaying {
            p.pause()
            isPlaying = false
        } else {
            p.play()
            isPlaying = true
        }
    }

    private func seek(by delta: Double) {
        guard let p = player, duration > 0 else { return }
        let target = max(0, min(duration, currentTime + delta))
        p.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        currentTime = target
        scrubTime = target
    }

    // MARK: - 导出

    private func exportSegment() {
        guard let url = assetURL,
              let i = inPoint,
              let o = outPoint,
              o > i + 0.3
        else {
            statusMessage = "片段太短或打点无效（入点必须早于出点）"
            return
        }
        guard !isExporting else { return }

        isExporting = true
        exportProgress = 0
        statusMessage = nil

        let asset = AVURLAsset(url: url)
        let start = CMTime(seconds: i, preferredTimescale: 600)
        let range = CMTimeRange(
            start: start,
            duration: CMTime(seconds: o - i, preferredTimescale: 600)
        )

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("valorclip-\(UUID().uuidString).mp4")

        guard let session = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            isExporting = false
            statusMessage = "无法创建导出会话（编码不支持）"
            return
        }

        session.outputURL = outURL
        session.outputFileType = .mp4
        session.timeRange = range

        let timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { t in
            DispatchQueue.main.async {
                exportProgress = Double(session.progress)
            }
            if session.status != .exporting {
                t.invalidate()
            }
        }

        session.exportAsynchronously {
            timer.invalidate()
            DispatchQueue.main.async {
                isExporting = false
                if session.status == .completed {
                    saveToPhotos(outURL)
                } else {
                    statusMessage = "导出失败: \(session.error?.localizedDescription ?? "未知错误")"
                }
            }
        }
    }

    private func saveToPhotos(_ url: URL) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        } completionHandler: { success, error in
            DispatchQueue.main.async {
                statusMessage = success
                    ? "已保存到相册（保持源画质和帧率）"
                    : "保存到相册失败: \(error?.localizedDescription ?? "未知错误")"
            }
        }
    }

    // MARK: - 工具

    private func formatTime(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "00:00" }
        let s = Int(t)
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func segmentLabel(in i: Double, out o: Double?) -> String {
        if let o = o, o > i {
            return "已选片段: \(formatTime(i)) → \(formatTime(o))（\(formatTime(o - i))）"
        }
        return "入点: \(formatTime(i))，继续播放到高光结束处再按「出点」"
    }
}
