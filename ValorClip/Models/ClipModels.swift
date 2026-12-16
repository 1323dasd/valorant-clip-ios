import Foundation
import CoreMedia

/// 表示一个检测到的精彩高光片段
public struct HighlightSegment: Identifiable, Equatable {
    public let id: UUID
    public var timeRange: CMTimeRange
    public var peakTime: CMTime
    public var energyScore: Float
    public var title: String
    public var isSelected: Bool
    
    public init(id: UUID = UUID(), timeRange: CMTimeRange, peakTime: CMTime, energyScore: Float, title: String = "高光片段", isSelected: Bool = true) {
        self.id = id
        self.timeRange = timeRange
        self.peakTime = peakTime
        self.energyScore = energyScore
        self.title = title
        self.isSelected = isSelected
    }
}

/// 导出配置与模板选项
public struct ExportConfig {
    public enum Resolution: String, CaseIterable, Identifiable {
        case p720 = "720P HD"
        case p1080 = "1080P FHD"
        case p4K = "4K Ultra HD"
        
        public var id: String { rawValue }
        
        public var dimensions: (width: Int, height: Int) {
            switch self {
            case .p720: return (1280, 720)
            case .p1080: return (1920, 1080)
            case .p4K: return (3840, 2160)
            }
        }
    }
    
    public enum SlowMoSpeed: Float, CaseIterable, Identifiable {
        case normal = 1.0
        case half = 0.5
        case quarter = 0.25
        case eighth = 0.125
        
        public var id: Float { rawValue }
        public var title: String {
            switch self {
            case .normal: return "正常速度 (1.0x)"
            case .half: return "平滑 2x 慢动作 (0.5x)"
            case .quarter: return "超慢 4x 慢动作 (0.25x)"
            case .eighth: return "极致 8x 慢动作 (0.125x)"
            }
        }
    }
    
    public var resolution: Resolution = .p1080
    public var slowMoSpeed: SlowMoSpeed = .half
    public var applySlowMoOnPeak: Bool = true
    public var slowMoPreDuration: Double = 1.0 // 峰值前慢速时长（秒）
    public var slowMoPostDuration: Double = 1.5 // 峰值后慢速时长（秒）
    public var removeWatermark: Bool = true
    public var addCinematicBars: Bool = false
    public var customTitle: String = ""
    
    public init() {}
}
