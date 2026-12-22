import Foundation

/// Semantic mouse cursor actions covering standard movement, link hover, drag-and-drop,
/// text editing, window resizing, precision tools, and animated loading indicators.
public enum CursorRole: String, CaseIterable, Codable, Sendable {
    case arrow
    case pointingHand
    case openHand
    case closedHand
    case iBeam
    case wait
    case busy
    case notAllowed
    case dragCopy
    case dragAlias
    case move
    case contextualMenu
    case help
    case crosshair
    case cell
    case zoomIn
    case zoomOut
    case poof
    case resizeHorizontal
    case resizeLeft
    case resizeRight
    case resizeVertical
    case resizeUp
    case resizeDown
    case resizeNWSE
    case resizeNESW

    public var displayName: String {
        switch self {
        case .arrow: return "默认箭头 (Arrow)"
        case .pointingHand: return "链接悬停 (Hover Hand)"
        case .openHand: return "可拖拽抓手 (Open Hand)"
        case .closedHand: return "按住拖动 (Closed Hand)"
        case .iBeam: return "文本输入 (I-Beam)"
        case .wait: return "等待加载 (Wait Spinner)"
        case .busy: return "后台忙碌 (Busy)"
        case .notAllowed: return "禁止操作 (Forbidden)"
        case .dragCopy: return "拖拽复制 (Copy)"
        case .dragAlias: return "创建替身 (Alias)"
        case .move: return "四向移动 (Move)"
        case .contextualMenu: return "右键菜单 (Context)"
        case .help: return "帮助提示 (Help)"
        case .crosshair: return "十字准星 (Crosshair)"
        case .cell: return "表格选区 (Cell)"
        case .zoomIn: return "放大 (Zoom In)"
        case .zoomOut: return "缩小 (Zoom Out)"
        case .poof: return "移除消散 (Poof)"
        case .resizeHorizontal: return "左右缩放 (Resize E-W)"
        case .resizeLeft: return "左边缘缩放 (Resize W)"
        case .resizeRight: return "右边缘缩放 (Resize E)"
        case .resizeVertical: return "上下缩放 (Resize N-S)"
        case .resizeUp: return "上边缘缩放 (Resize N)"
        case .resizeDown: return "下边缘缩放 (Resize S)"
        case .resizeNWSE: return "主对角缩放 (Resize NW-SE)"
        case .resizeNESW: return "副对角缩放 (Resize NE-SW)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .arrow: return "默认"
        case .pointingHand: return "悬停 Hover"
        case .openHand: return "抓取准备"
        case .closedHand: return "拖动中"
        case .iBeam: return "文本"
        case .wait: return "加载动画"
        case .busy: return "后台加载"
        case .notAllowed: return "禁止"
        case .dragCopy: return "复制"
        case .dragAlias: return "替身"
        case .move: return "移动"
        case .contextualMenu: return "菜单"
        case .help: return "帮助"
        case .crosshair: return "十字"
        case .cell: return "单元格"
        case .zoomIn: return "放大"
        case .zoomOut: return "缩小"
        case .poof: return "移除"
        case .resizeHorizontal: return "左右拉伸"
        case .resizeLeft: return "左拉伸"
        case .resizeRight: return "右拉伸"
        case .resizeVertical: return "上下拉伸"
        case .resizeUp: return "上拉伸"
        case .resizeDown: return "下拉伸"
        case .resizeNWSE: return "斜向 ↘"
        case .resizeNESW: return "斜向 ↙"
        }
    }

    /// Key roles surfaced in theme gallery preview cards.
    public static let previewRoles: [CursorRole] = [
        .arrow,
        .pointingHand,
        .openHand,
        .closedHand,
        .iBeam,
        .wait,
        .resizeHorizontal,
        .notAllowed
    ]

    /// System-wide SkyLight (`com.apple.coregraphics.*`) and HIServices (`com.apple.cursor.*`) identifiers.
    public var macOSIdentifiers: [String] {
        switch self {
        case .arrow:
            return [
                "com.apple.coregraphics.Arrow",
                "com.apple.coregraphics.ArrowS",
                "com.apple.cursor.0"
            ]
        case .pointingHand:
            return ["com.apple.cursor.13"]
        case .openHand:
            return ["com.apple.cursor.12"]
        case .closedHand:
            return ["com.apple.cursor.11"]
        case .iBeam:
            return [
                "com.apple.coregraphics.IBeam",
                "com.apple.coregraphics.IBeamS",
                "com.apple.coregraphics.IBeamXOR",
                "com.apple.cursor.26",
                "com.apple.cursor.1"
            ]
        case .wait:
            return [
                "com.apple.coregraphics.Wait",
                "com.apple.cursor.14",
                "com.apple.cursor.15",
                "com.apple.cursor.16"
            ]
        case .busy:
            return ["com.apple.cursor.4"]
        case .notAllowed:
            return ["com.apple.cursor.3"]
        case .dragCopy:
            return ["com.apple.coregraphics.Copy", "com.apple.cursor.5"]
        case .dragAlias:
            return ["com.apple.coregraphics.Alias", "com.apple.cursor.2"]
        case .move:
            return ["com.apple.coregraphics.Move", "com.apple.cursor.39"]
        case .contextualMenu:
            return ["com.apple.coregraphics.ArrowCtx", "com.apple.cursor.24"]
        case .help:
            return ["com.apple.cursor.40"]
        case .crosshair:
            return [
                "com.apple.cursor.7",
                "com.apple.cursor.8",
                "com.apple.cursor.9",
                "com.apple.cursor.10"
            ]
        case .cell:
            return ["com.apple.cursor.41", "com.apple.cursor.20"]
        case .zoomIn:
            return ["com.apple.cursor.42"]
        case .zoomOut:
            return ["com.apple.cursor.43"]
        case .poof:
            return ["com.apple.cursor.25"]
        case .resizeHorizontal:
            return ["com.apple.cursor.19", "com.apple.cursor.28"]
        case .resizeLeft:
            return ["com.apple.cursor.17", "com.apple.cursor.38"]
        case .resizeRight:
            return ["com.apple.cursor.18", "com.apple.cursor.27"]
        case .resizeVertical:
            return ["com.apple.cursor.23", "com.apple.cursor.32"]
        case .resizeUp:
            return ["com.apple.cursor.21", "com.apple.cursor.31"]
        case .resizeDown:
            return ["com.apple.cursor.22", "com.apple.cursor.36"]
        case .resizeNWSE:
            return ["com.apple.cursor.34", "com.apple.cursor.33", "com.apple.cursor.35"]
        case .resizeNESW:
            return ["com.apple.cursor.30", "com.apple.cursor.29", "com.apple.cursor.37"]
        }
    }

    /// Ordered Freedesktop / X11 Xcursor filenames from highest to lowest specificity.
    public var xcursorAliases: [String] {
        switch self {
        case .arrow:
            return ["left_ptr", "default", "arrow", "top_left_arrow"]
        case .pointingHand:
            return [
                "hand2",
                "pointer",
                "pointing_hand",
                "e29285e634086352946a0e7090d73106",
                "9d800788f1b08800ae810202380a0822"
            ]
        case .openHand:
            return ["openhand", "grab", "hand1"]
        case .closedHand:
            return ["closedhand", "grabbing", "dnd-move", "fcf21c00b30f7e3f83fe0dfd12e71cff"]
        case .iBeam:
            return ["xterm", "text", "ibeam"]
        case .wait:
            return ["wait", "watch"]
        case .busy:
            return [
                "left_ptr_watch",
                "progress",
                "half-busy",
                "08e8e1c95fe2fc01f976f1e063a24ccd",
                "3ecb610c1bf2410f44200f48c40d3599"
            ]
        case .notAllowed:
            return [
                "not-allowed",
                "no-drop",
                "dnd-no-drop",
                "crossed_circle",
                "circle",
                "forbidden",
                "03b6e0fcb3499374a867c041f52298f0"
            ]
        case .dragCopy:
            return [
                "copy",
                "dnd-copy",
                "1081e37283d90000800003c07f3ef6bf",
                "6407b0e94181790501fd1e167b474872"
            ]
        case .dragAlias:
            return [
                "alias",
                "link",
                "dnd-link",
                "3085a0e285430894940527032f8b26df",
                "640fb0e74195791501fd1ed57b41487f"
            ]
        case .move:
            return ["fleur", "all-scroll", "size_all", "move"]
        case .contextualMenu:
            return ["context-menu", "right_ptr"]
        case .help:
            return [
                "question_arrow",
                "help",
                "whats_this",
                "5c6cd98b3f3ebcb1f9c7f1c204630408",
                "d9ce0ab605698f320427677b458ad60b"
            ]
        case .crosshair:
            return ["crosshair", "cross", "tcross"]
        case .cell:
            return ["cell", "plus"]
        case .zoomIn:
            return ["zoom-in", "zoom_in"]
        case .zoomOut:
            return ["zoom-out", "zoom_out"]
        case .poof:
            return ["pirate", "x-cursor", "wayland-cursor"]
        case .resizeHorizontal:
            return ["ew-resize", "sb_h_double_arrow", "size_hor", "h_double_arrow", "col-resize", "split_h"]
        case .resizeLeft:
            return ["left_side", "w-resize"]
        case .resizeRight:
            return ["right_side", "e-resize"]
        case .resizeVertical:
            return ["ns-resize", "sb_v_double_arrow", "size_ver", "v_double_arrow", "row-resize", "split_v"]
        case .resizeUp:
            return ["top_side", "n-resize"]
        case .resizeDown:
            return ["bottom_side", "s-resize"]
        case .resizeNWSE:
            return ["nwse-resize", "size_fdiag", "bd_double_arrow", "nw-resize", "se-resize", "top_left_corner", "bottom_right_corner"]
        case .resizeNESW:
            return ["nesw-resize", "size_bdiag", "fd_double_arrow", "ne-resize", "sw-resize", "top_right_corner", "bottom_left_corner"]
        }
    }

    /// Fallback role when an optional cursor asset (e.g. `left_side`) is absent from an Xcursor pack.
    public var fallbackRole: CursorRole? {
        switch self {
        case .resizeLeft, .resizeRight:
            return .resizeHorizontal
        case .resizeUp, .resizeDown:
            return .resizeVertical
        case .busy:
            return .wait
        case .contextualMenu, .help:
            return .arrow
        case .closedHand:
            return .openHand
        case .openHand:
            return .pointingHand
        default:
            return nil
        }
    }

    private static let aliasLookup: [String: CursorRole] = {
        var map: [String: CursorRole] = [:]
        for role in CursorRole.allCases {
            for alias in role.xcursorAliases where map[alias] == nil {
                map[alias] = role
            }
        }
        return map
    }()

    public static func role(forXcursorFilename filename: String) -> CursorRole? {
        aliasLookup[filename.lowercased()]
    }
}
