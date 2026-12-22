// The look of what the system draws on iOS and the stand-ins draw here: sizes and colours as iOS
// has them in its light appearance (measured from the system's own apps and its published
// guidelines), not read from any Apple code.
import OpenCoreGraphicsShims
import OpenSwiftUI

enum Chrome {
    /// A navigation bar's height, and a tab bar's above the home indicator's room.
    static let barHeight: CGFloat = 44
    /// A navigation bar's height at the top of a sheet.
    static let sheetBarHeight: CGFloat = 56
    static let tabBarHeight: CGFloat = 49
    /// A row's least height in a form.
    static let rowHeight: CGFloat = 44
    /// What a sheet, a page and a form's rows are drawn on.
    static let background = Color.white
    /// A form's own background, behind its rows.
    static let grouped = Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
    /// Text that matters less, and less still.
    static let secondary = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.6)
    static let faint = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.3)
    /// The line between rows.
    static let separator = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.29)
    /// A control's own fill: a segmented picker's, a grey button's.
    static let fill = Color(red: 118 / 255, green: 118 / 255, blue: 128 / 255, opacity: 0.12)
    /// A bar's see-through white.
    static let bar = Color(red: 249 / 255, green: 249 / 255, blue: 249 / 255, opacity: 0.94)
    /// What's behind a sheet, dimmed.
    static let dim = Color.black.opacity(0.2)
}
