import SwiftUI
import AVKit
import PhotosUI

public struct ContentView: View {
    @StateObject private var viewModel = ClipViewModel()
    @State private var showingVFXConfig = false
    @State private var valorantConfig = ValorantEffectConfig()
    @State private var isAdvancedRendering = false
    @State private var advancedRenderProgress: Float = 0
    
    private let advancedRenderer = ValorantAdvancedRenderer()
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 1. 顶部视频播放预览与 16:9 对齐
                ZStack {
                    Color.black
                    if let player = viewModel.player {
                        VideoPlayer(player: player)
                            .aspectRatio(16/9, contentMode: .fit)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "cross.circle.fill")
                                .font(.system(size: 48))
                                .foregroundColor(.red.opacity(0.8))
                            Text("导入《无畏契约》精彩视频")
                                .font(.headline)
                                .foregroundColor(.gray)
                        }
                    }
                }
                .frame(maxHeight: 220)
                .cornerRadius(12)
                .padding(.horizontal)
                .padding(.top, 8)
                
                // 2. 状态提示与进度
                VStack(spacing: 6) {
                    Text(viewModel.statusMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    if viewModel.isAnalyzing {
                        ProgressView("正在检测击杀爆发与高能音频...", value: viewModel.analysisProgress, total: 1.0)
                            .padding(.horizontal, 24)
                    }
                    
                    if isAdvancedRendering {
                        ProgressView("正在渲染震屏、白闪、慢动作与去黑边...", value: advancedRenderProgress, total: 1.0)
                            .padding(.horizontal, 24)
                    }
                }
                .padding(.vertical, 8)
                
                // 3. 核心功能按钮栏
                HStack(spacing: 12) {
                    Menu {
                        PhotosPicker(selection: $viewModel.selectedItem, matching: .videos) {
                            Label("从系统相册选取", systemImage: "photo.on.rectangle")
                        }
                        Button {
                            viewModel.showingFileImporter = true
                        } label: {
                            Label("从「文件」App 导入", systemImage: "folder")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("导入录屏")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    
                    Button(action: {
                        viewModel.runAIHighlightDetection()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                            Text("击杀高光")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(viewModel.currentAsset == nil || viewModel.isAnalyzing ? Color.gray.opacity(0.3) : Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    .disabled(viewModel.currentAsset == nil || viewModel.isAnalyzing)
                    
                    Button(action: {
                        showingVFXConfig = true
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "wand.and.stars")
                            Text("特效/黑边")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .background(Color.purple.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
                
                Divider()
                
                // 4. 击杀高光列表
                if viewModel.detectedSegments.isEmpty {
                    VStack(spacing: 14) {
                        Spacer()
                        Image(systemName: "scope")
                            .font(.system(size: 50))
                            .foregroundColor(Color.gray.opacity(0.4))
                        Text("点击「击杀高光」自动提取爆头/连杀\n支持自动震屏、白闪与手机录屏去黑边")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                } else {
                    List {
                        Section(header: Text("已识别的击杀高光时刻 (\(viewModel.detectedSegments.count))")) {
                            ForEach($viewModel.detectedSegments) { $segment in
                                HighlightRowView(segment: $segment)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
                
                // 5. 底部一键大片导出
                if !viewModel.detectedSegments.isEmpty {
                    Button(action: {
                        runVFXMontageExport()
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                            Text("一键导出击杀大片 (震屏+白闪+去黑边)")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                    .disabled(isAdvancedRendering)
                }
            }
            .navigationTitle("ValorClip 击杀大师")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingVFXConfig) {
                ValorantVFXConfigSheet(config: $valorantConfig)
            }
            .fileImporter(
                isPresented: $viewModel.showingFileImporter,
                allowedContentTypes: [.movie, .video, .quickTimeMovie, .mpeg4Movie],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    viewModel.loadVideoFromFile(url: first)
                }
            }
            .alert(isPresented: $viewModel.showAlert) {
                Alert(title: Text("提示"), message: Text(viewModel.alertMessage ?? ""), dismissButton: .default(Text("好的")))
            }
        }
    }
    
    private func runVFXMontageExport() {
        guard let asset = viewModel.currentAsset, !viewModel.detectedSegments.isEmpty else { return }
        isAdvancedRendering = true
        advancedRenderProgress = 0
        viewModel.statusMessage = "正在合成击杀震屏、白闪过渡、慢动作与画面 16:9 对齐..."
        
        // 将普通片段映射为 Valorant 专项片段
        let valorantSegments = viewModel.detectedSegments.map { seg in
            ValorantHighlightSegment(
                id: seg.id,
                timeRange: seg.timeRange,
                killTime: seg.peakTime,
                killType: .headshot,
                isSelected: seg.isSelected
            )
        }
        
        Task {
            do {
                let fileURL = try await advancedRenderer.exportValorantMontage(
                    sourceAsset: asset,
                    segments: valorantSegments,
                    config: valorantConfig
                ) { progress in
                    Task { @MainActor in
                        self.advancedRenderProgress = progress
                    }
                }
                
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
                }
                
                await MainActor.run {
                    self.isAdvancedRendering = false
                    self.viewModel.statusMessage = "🎉 导出成功！视频已无损保存至系统相册"
                    self.viewModel.alertMessage = "击杀大片已无损导出到您的相册！包含击杀震屏、白闪与 16:9 去黑边处理。"
                    self.viewModel.showAlert = true
                }
            } catch {
                await MainActor.run {
                    self.isAdvancedRendering = false
                    self.viewModel.alertMessage = "导出失败: \(error.localizedDescription)"
                    self.viewModel.showAlert = true
                }
            }
        }
    }
}

/// 特效与黑边设置面板
struct ValorantVFXConfigSheet: View {
    @Binding var config: ValorantEffectConfig
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("手机录屏去黑边与画幅")) {
                    Toggle("智能去黑边并对齐 16:9", isOn: $config.autoCropBlackBars)
                    Toggle("消除顶部灵动岛/刘海与录屏红点", isOn: $config.removeStatusBar)
                }
                
                Section(header: Text("击杀视觉冲击特效")) {
                    Toggle("击杀瞬间震屏 (Camera Shake)", isOn: $config.enableScreenShake)
                    if config.enableScreenShake {
                        HStack {
                            Text("震动强度")
                            Slider(value: $config.shakeIntensity, in: 0.03...0.15, step: 0.01)
                            Text(String(format: "%.2f", config.shakeIntensity))
                                .font(.caption).monospacedDigit()
                        }
                    }
                    
                    Toggle("击杀瞬间画面白闪 (Flashbang)", isOn: $config.enableWhiteFlash)
                    if config.enableWhiteFlash {
                        HStack {
                            Text("白闪持续")
                            Slider(value: $config.flashDuration, in: 0.05...0.30, step: 0.05)
                            Text(String(format: "%.2fs", config.flashDuration))
                                .font(.caption).monospacedDigit()
                        }
                    }
                }
                
                Section(header: Text("击杀慢动作 (Slow Motion)")) {
                    Toggle("击杀爆发点自动慢放", isOn: $config.slowMoOnKill)
                    if config.slowMoOnKill {
                        HStack {
                            Text("慢放倍率")
                            Slider(value: $config.slowMoScale, in: 0.15...0.6, step: 0.05)
                            Text(String(format: "%.2fx", config.slowMoScale))
                                .font(.caption).monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("特效与去黑边设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") { dismiss() }
                }
            }
        }
    }
}

/// 片段展示行组件
struct HighlightRowView: View {
    @Binding var segment: HighlightSegment
    
    var body: some View {
        HStack {
            Toggle("", isOn: $segment.isSelected)
                .labelsHidden()
            
            VStack(alignment: .leading, spacing: 4) {
                Text(segment.title)
                    .font(.system(size: 15, weight: .medium))
                
                let start = String(format: "%.1f", CMTimeGetSeconds(segment.timeRange.start))
                let duration = String(format: "%.1f", CMTimeGetSeconds(segment.timeRange.duration))
                let peak = String(format: "%.1f", CMTimeGetSeconds(segment.peakTime))
                
                Text("区间: \(start)s - \(duration)s | 击杀点: \(peak)s")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            HStack(spacing: 2) {
                Image(systemName: "flame.fill")
                    .font(.caption2)
                    .foregroundColor(.red)
                Text("击杀")
                    .font(.caption)
                    .bold()
                    .foregroundColor(.red)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.red.opacity(0.15))
            .cornerRadius(6)
        }
    }
}
