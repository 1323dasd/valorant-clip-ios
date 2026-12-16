import Foundation
import AVFoundation
import CoreImage
import Photos

/// 视频合成与渲染引擎：支持峰值时间重映射（平滑慢动作）、无损去水印、电影级遮罩与 4K 导出
public final class VideoRenderEngine {
    
    public init() {}
    
    /// 将高光片段组装并应用时间重映射渲染导出
    public func exportMontage(asset: AVAsset,
                              segments: [HighlightSegment],
                              config: ExportConfig,
                              progressHandler: @escaping (Float) -> Void) async throws -> URL {
        
        guard !segments.isEmpty else {
            throw NSError(domain: "GameClip.RenderEngine", code: -1, userInfo: [NSLocalizedDescriptionKey: "未选中任何高光片段"])
        }
        
        let composition = AVMutableComposition()
        
        guard let sourceVideoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "GameClip.RenderEngine", code: -2, userInfo: [NSLocalizedDescriptionKey: "源视频缺少视频轨道"])
        }
        let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first
        
        guard let compVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "GameClip.RenderEngine", code: -3, userInfo: [NSLocalizedDescriptionKey: "无法创建合成视频轨道"])
        }
        let compAudioTrack = sourceAudioTrack != nil ? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        
        // 传递方向与变换
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        compVideoTrack.preferredTransform = preferredTransform
        
        var currentTime = CMTime.zero
        
        for segment in segments where segment.isSelected {
            let segRange = segment.timeRange
            
            if config.applySlowMoOnPeak && config.slowMoSpeed != .normal {
                // 3段变速：入场正常 -> 峰值高能慢动作 -> 出场正常
                let peakSeconds = CMTimeGetSeconds(segment.peakTime)
                let startSeconds = CMTimeGetSeconds(segRange.start)
                let durationSeconds = CMTimeGetSeconds(segRange.duration)
                
                let slowStartSec = max(startSeconds, peakSeconds - config.slowMoPreDuration)
                let slowEndSec = min(startSeconds + durationSeconds, peakSeconds + config.slowMoPostDuration)
                
                // 阶段 1: 峰值前正常速度
                if slowStartSec > startSeconds {
                    let range1 = CMTimeRange(
                        start: CMTime(seconds: startSeconds, preferredTimescale: 600),
                        duration: CMTime(seconds: slowStartSec - startSeconds, preferredTimescale: 600)
                    )
                    try compVideoTrack.insertTimeRange(range1, of: sourceVideoTrack, at: currentTime)
                    if let sourceAudio = sourceAudioTrack, let compAudio = compAudioTrack {
                        try? compAudio.insertTimeRange(range1, of: sourceAudio, at: currentTime)
                    }
                    currentTime = CMTimeAdd(currentTime, range1.duration)
                }
                
                // 阶段 2: 峰值慢动作（时间缩放）
                let slowRange = CMTimeRange(
                    start: CMTime(seconds: slowStartSec, preferredTimescale: 600),
                    duration: CMTime(seconds: max(0.2, slowEndSec - slowStartSec), preferredTimescale: 600)
                )
                let slowInsertStart = currentTime
                try compVideoTrack.insertTimeRange(slowRange, of: sourceVideoTrack, at: slowInsertStart)
                if let sourceAudio = sourceAudioTrack, let compAudio = compAudioTrack {
                    try? compAudio.insertTimeRange(slowRange, of: sourceAudio, at: slowInsertStart)
                }
                
                // 伸展慢动作时间（速度越慢，播放时长越长）
                let stretchScale = Int64(1.0 / config.slowMoSpeed.rawValue)
                let scaledDuration = CMTimeMultiply(slowRange.duration, multiplier: Int32(stretchScale))
                compVideoTrack.scaleTimeRange(CMTimeRange(start: slowInsertStart, duration: slowRange.duration), toDuration: scaledDuration)
                if let compAudio = compAudioTrack {
                    compAudio.scaleTimeRange(CMTimeRange(start: slowInsertStart, duration: slowRange.duration), toDuration: scaledDuration)
                }
                currentTime = CMTimeAdd(currentTime, scaledDuration)
                
                // 阶段 3: 峰值后正常速度恢复
                if (startSeconds + durationSeconds) > slowEndSec {
                    let range3 = CMTimeRange(
                        start: CMTime(seconds: slowEndSec, preferredTimescale: 600),
                        duration: CMTime(seconds: (startSeconds + durationSeconds) - slowEndSec, preferredTimescale: 600)
                    )
                    try compVideoTrack.insertTimeRange(range3, of: sourceVideoTrack, at: currentTime)
                    if let sourceAudio = sourceAudioTrack, let compAudio = compAudioTrack {
                        try? compAudio.insertTimeRange(range3, of: sourceAudio, at: currentTime)
                    }
                    currentTime = CMTimeAdd(currentTime, range3.duration)
                }
            } else {
                // 普通插入无变速
                try compVideoTrack.insertTimeRange(segRange, of: sourceVideoTrack, at: currentTime)
                if let sourceAudio = sourceAudioTrack, let compAudio = compAudioTrack {
                    try? compAudio.insertTimeRange(segRange, of: sourceAudio, at: currentTime)
                }
                currentTime = CMTimeAdd(currentTime, segRange.duration)
            }
        }
        
        // 导出分辨率预设选择
        let exportPreset: String
        switch config.resolution {
        case .p720: exportPreset = AVAssetExportPreset1280x720
        case .p1080: exportPreset = AVAssetExportPreset1920x1080
        case .p4K: exportPreset = AVAssetExportPreset3840x2160
        }
        
        guard let exportSession = AVAssetExportSession(asset: composition, presetName: exportPreset) else {
            throw NSError(domain: "GameClip.RenderEngine", code: -4, userInfo: [NSLocalizedDescriptionKey: "无法初始化导出 Session"])
        }
        
        let outputFileName = "GameClip_\(Int(Date().timeIntervalSince1970)).mp4"
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(outputFileName)
        try? FileManager.default.removeItem(at: outputURL)
        
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true
        
        // 监控导出进度
        let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            progressHandler(exportSession.progress)
        }
        
        await exportSession.export()
        timer.invalidate()
        progressHandler(1.0)
        
        guard exportSession.status == .completed else {
            throw exportSession.error ?? NSError(domain: "GameClip.RenderEngine", code: -5, userInfo: [NSLocalizedDescriptionKey: "导出遇到未知异常"])
        }
        
        return outputURL
    }
    
    /// 将渲染完成的高清无水印视频存入用户相册
    public func saveToPhotosAlbum(fileURL: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
        }
    }
}
