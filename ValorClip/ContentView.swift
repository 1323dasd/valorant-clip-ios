import SwiftUI
import AVKit
import PhotosUI

public struct ContentView: View {
    @StateObject private var viewModel = ClipViewModel()
    @State private var showingConfigSheet = false
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 1. 顶部视频预览窗口
                ZStack {
                    Color.black
                    if let player = viewModel.player {
                        VideoPlayer(player: player)
                            .aspectRatio(16/9, contentMode: .fit)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "video.badge.plus")
                                .font(.system(size: 48))
                                .foregroundColor(.gray)
                            Text("未选择视频")
                                .font(.headline)
                                .foregroundColor(.gray)
                        }
                    }
                }
                .frame(maxHeight: 240)
                .cornerRadius(12)
                .padding(.horizontal)
                .padding(.top, 8)
                
                // 2. 状态提示与操作栏
                VStack(spacing: 8) {
                    Text(viewModel.statusMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    if viewModel.isAnalyzing {
                        ProgressView("AI 高光计算中...", value: viewModel.analysisProgress, total: 1.0)
                            .progressViewStyle(.linear)
                            .padding(.horizontal, 24)
                    }
                    
                    if viewModel.isExporting {
                        ProgressView("正在无水印高光渲染...", value: viewModel.exportProgress, total: 1.0)
                            .progressViewStyle(.linear)
                            .padding(.horizontal, 24)
                    }
                }
                .padding(.vertical, 8)
                
                // 3. 核心功能按钮区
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
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("导入视频")
                            Image(systemName: "chevron.down")
                                .font(.caption)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    
                    Button(action: {
                        viewModel.runAIHighlightDetection()
                    }) {
                        Label("AI 高光", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(viewModel.currentAsset == nil || viewModel.isAnalyzing ? Color.gray.opacity(0.3) : Color.purple)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                    .disabled(viewModel.currentAsset == nil || viewModel.isAnalyzing)
                    
                    Button(action: {
                        showingConfigSheet = true
                    }) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .bold))
                            .padding(10)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(10)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
                
                Divider()
                
                // 4. 高光段落列表与手动勾选
                if viewModel.detectedSegments.isEmpty {
                    VStack(spacing: 16) {
                        Spacer()
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 54))
                            .foregroundColor(Color.gray.opacity(0.5))
                        Text("点击上方「AI 高光」\n自动提取击杀与高能镜头")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                } else {
                    List {
                        Section(header: Text("检测到的精彩片段 (\(viewModel.detectedSegments.count))")) {
                            ForEach($viewModel.detectedSegments) { $segment in
                                HighlightRowView(segment: $segment)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
                
                // 5. 底部一键无水印导出
                if !viewModel.detectedSegments.isEmpty {
                    Button(action: {
                        viewModel.exportAndSaveMontage()
                    }) {
                        HStack {
                            Image(systemName: "square.and.arrow.up.fill")
                            Text("导出无水印集锦到相册")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                    .disabled(viewModel.isExporting)
                }
            }
            .navigationTitle("GameClip iOS")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingConfigSheet) {
                ConfigView(config: $viewModel.exportConfig)
            }
            .fileImporter(
                isPresented: $viewModel.showingFileImporter,
                allowedContentTypes: [.movie, .video, .quickTimeMovie, .mpeg4Movie],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let firstUrl = urls.first {
                        viewModel.loadVideoFromFile(url: firstUrl)
                    }
                case .failure(let error):
                    viewModel.statusMessage = "文件导入失败: \(error.localizedDescription)"
                }
            }
            .alert(isPresented: $viewModel.showAlert) {
                Alert(title: Text("提示"), message: Text(viewModel.alertMessage ?? ""), dismissButton: .default(Text("好的")))
            }
        }
    }
}

/// 片段展示行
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
                
                Text("区间: \(start)s - \(duration)s | 峰值: \(peak)s")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // 能量指示条
            HStack(spacing: 2) {
                Image(systemName: "flame.fill")
                    .font(.caption2)
                    .foregroundColor(.orange)
                Text(String(format: "%.1f", segment.energyScore * 10))
                    .font(.caption)
                    .bold()
                    .foregroundColor(.orange)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.15))
            .cornerRadius(6)
        }
    }
}

/// 导出设置界面
struct ConfigView: View {
    @Binding var config: ExportConfig
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("慢动作与补帧参数")) {
                    Toggle("峰值击杀自动慢动作", isOn: $config.applySlowMoOnPeak)
                    if config.applySlowMoOnPeak {
                        Picker("慢放倍率", selection: $config.slowMoSpeed) {
                            ForEach(ExportConfig.SlowMoSpeed.allCases) { speed in
                                Text(speed.title).tag(speed)
                            }
                        }
                    }
                }
                
                Section(header: Text("画质与无水印导出")) {
                    Picker("输出分辨率", selection: $config.resolution) {
                        ForEach(ExportConfig.Resolution.allCases) { res in
                            Text(res.rawValue).tag(res)
                        }
                    }
                    Toggle("强制完全无水印 (VIP/永久)", isOn: $config.removeWatermark)
                        .disabled(true) // 默认开启且不可取消
                    Toggle("电影级上下黑边宽荧幕", isOn: $config.addCinematicBars)
                }
            }
            .navigationTitle("导出与渲染设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
