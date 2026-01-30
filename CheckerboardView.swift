import UIKit

/// Simple fine checkerboard view for luminance calibration.
final class CheckerboardView: UIView {
    
    /// Number of rows and columns in the checkerboard.
    /// Higher = smaller checks = easier fusion.
    var rows: Int = 24 { didSet { setNeedsDisplay() } }
    var columns: Int = 24 { didSet { setNeedsDisplay() } }
    
    var darkColor: UIColor = .black { didSet { setNeedsDisplay() } }
    var lightColor: UIColor = .white { didSet { setNeedsDisplay() } }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }
    
    private func commonInit() {
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = true
    }
    
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        
        // Fill with light color first
        ctx.setFillColor(lightColor.cgColor)
        ctx.fill(rect)
        
        let cellWidth  = rect.width  / CGFloat(columns)
        let cellHeight = rect.height / CGFloat(rows)
        
        ctx.setFillColor(darkColor.cgColor)
        
        // Draw dark squares in a checkerboard
        for row in 0..<rows {
            for col in 0..<columns {
                if (row + col).isMultiple(of: 2) {
                    let x = CGFloat(col) * cellWidth
                    let y = CGFloat(row) * cellHeight
                    let cellRect = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)
                    ctx.fill(cellRect)
                }
            }
        }
    }
}
