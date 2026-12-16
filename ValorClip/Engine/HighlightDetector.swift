import Foundation
import AVFoundation
import Accelerate

/// 高光精彩片段识别引擎：结合音频 RMS / 能量峰值突变与音量包络检测
public final class HighlightDetector {
    
    public init() {}
    
    /// 从视频资产中分析音频能量峰值，自动识别高能片段（如击杀声、枪击、欢呼等突发大音量段落）
    public func detectHighlights(from asset: AVAsset, 
                                 windowDuration: Double = 6.0, 
                                 prePeakRatio: Double = 0.6,
                                 progressHandler: @escaping (Float) -> Void) async throws -> [HighlightSegment] {
        
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            // 如果无音频轨道，默认生成均分片段
            return try await fallbackTimeSlicing(asset: asset, windowDuration: windowDuration)
        }
        
        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds > 2.0 else { return [] }
        
        // 1. 读取音频 PCM 数据
        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 22050.0
        ]
        
        let trackOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false
        reader.add(trackOutput)
        
        guard reader.startReading() else {
            throw reader.error ?? NSError(domain: "GameClip.Detector", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法启动音频读取"])
        }
        
        var energySamples: [(time: Double, energy: Float)] = []
        let sampleRate: Double = 22050.0
        let frameSize = 2205 // 100ms 窗口采样
        var currentFrameSamples: [Float] = []
        var processedSampleCount: Int64 = 0
        
        while reader.status == .reading {
            if let sampleBuffer = trackOutput.copyNextSampleBuffer(),
               let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
                
                var length: Int = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
                
                if let dataPointer = dataPointer {
                    let floatCount = length / MemoryLayout<Float>.size
                    let floats = UnsafeBufferPointer(start: dataPointer.withMemoryRebound(to: Float.self, capacity: floatCount) { $0 }, count: floatCount)
                    
                    for sample in floats {
                        currentFrameSamples.append(abs(sample))
                        processedSampleCount += 1
                        
                        if currentFrameSamples.count >= frameSize {
                            // 计算当前 100ms 均方根 RMS
                            var rms: Float = 0
                            vDSP_rmsqv(currentFrameSamples, 1, &rms, vDSP_Length(currentFrameSamples.count))
                            let timestamp = Double(processedSampleCount) / sampleRate
                            energySamples.append((time: timestamp, energy: rms))
                            currentFrameSamples.removeAll(keepingCapacity: true)
                        }
                    }
                }
                
                let currentProgress = min(Float(Double(processedSampleCount) / (totalSeconds * sampleRate)), 0.9)
                progressHandler(currentProgress)
            } else {
                break
            }
        }
        
        progressHandler(0.95)
        
        // 2. 峰值检索与聚类算法
        let highlights = extractPeaks(energySamples: energySamples,
                                      totalDuration: totalSeconds,
                                      windowDuration: windowDuration,
                                      prePeakRatio: prePeakRatio)
        progressHandler(1.0)
        return highlights
    }
    
    /// 无声/提取失败时的降级切片方案
    private func fallbackTimeSlicing(asset: AVAsset, windowDuration: Double) async throws -> [HighlightSegment] {
        let duration = try await asset.load(.duration)
        let total = CMTimeGetSeconds(duration)
        var segments: [HighlightSegment] = []
        var start: Double = 0
        var index = 1
        
        while start < total {
            let slice = min(windowDuration, total - start)
            if slice < 1.0 { break }
            let startTime = CMTime(seconds: start, preferredTimescale: 600)
            let segDuration = CMTime(seconds: slice, preferredTimescale: 600)
            let peakTime = CMTime(seconds: start + slice * 0.5, preferredTimescale: 600)
            
            segments.append(HighlightSegment(
                timeRange: CMTimeRange(start: startTime, duration: segDuration),
                peakTime: peakTime,
                energyScore: 0.5,
                title: "片段 #\(index)"
            ))
            start += windowDuration
            index += 1
        }
        return segments
    }
    
    /// 根据时序能量包络筛选峰值段落并合并重叠
    private func extractPeaks(energySamples: [(time: Double, energy: Float)],
                              totalDuration: Double,
                              windowDuration: Double,
                              prePeakRatio: Double) -> [HighlightSegment] {
        guard !energySamples.isEmpty else { return [] }
        
        // 计算动态均值与标准差阈值
        let energies = energySamples.map { $0.energy }
        let avgEnergy = energies.reduce(0, +) / Float(energies.count)
        let threshold = max(avgEnergy * 1.6, 0.08)
        
        var rawPeaks: [(time: Double, score: Float)] = []
        for (time, energy) in energySamples {
            if energy >= threshold {
                rawPeaks.append((time, energy))
            }
        }
        
        // 邻域非极大值抑制 (NMS)，保留每个高能区间最高峰
        var filteredPeaks: [(time: Double, score: Float)] = []
        var i = 0
        while i < rawPeaks.count {
            let current = rawPeaks[i]
            var maxInWindow = current
            var j = i + 1
            while j < rawPeaks.count && (rawPeaks[j].time - current.time) < windowDuration {
                if rawPeaks[j].score > maxInWindow.score {
                    maxInWindow = rawPeaks[j].score > maxInWindow.score ? rawPeaks[j] : maxInWindow
                }
                j += 1
            }
            filteredPeaks.append(maxInWindow)
            i = j
        }
        
        // 构造高光段
        var segments: [HighlightSegment] = []
        let preOffset = windowDuration * prePeakRatio
        let postOffset = windowDuration * (1.0 - prePeakRatio)
        
        for (index, peak) in filteredPeaks.enumerated() {
            let segStart = max(0, peak.time - preOffset)
            let segEnd = min(totalDuration, peak.time + postOffset)
            let segDuration = max(1.0, segEnd - segStart)
            
            let segment = HighlightSegment(
                timeRange: CMTimeRange(
                    start: CMTime(seconds: segStart, preferredTimescale: 600),
                    duration: CMTime(seconds: segDuration, preferredTimescale: 600)
                ),
                peakTime: CMTime(seconds: peak.time, preferredTimescale: 600),
                energyScore: peak.score,
                title: "高光时刻 #\(index + 1)"
            )
            segments.append(segment)
        }
        
        // 如果没有提取到任何高潮，保留全局最强的前 2 个片段
        if segments.isEmpty {
            if let globalMax = energySamples.max(by: { $0.energy < $1.energy }) {
                let segStart = max(0, globalMax.time - preOffset)
                let segEnd = min(totalDuration, globalMax.time + postOffset)
                segments.append(HighlightSegment(
                    timeRange: CMTimeRange(start: CMTime(seconds: segStart, preferredTimescale: 600),
                                          duration: CMTime(seconds: segEnd - segStart, preferredTimescale: 600)),
                    peakTime: CMTime(seconds: globalMax.time, preferredTimescale: 600),
                    energyScore: globalMax.energy,
                    title: "精彩时刻"
                ))
            }
        }
        
        return segments
    }
}
