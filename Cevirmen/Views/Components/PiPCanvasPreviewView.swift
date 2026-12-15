import AVFoundation
import SwiftUI
import UIKit

/// Hosts `PiPSubtitleController.displayLayer` in the active UIWindow hierarchy so iOS allows
/// Picture-in-Picture activation while also serving as a crisp live preview of the floating subtitle bar.
struct PiPCanvasPreviewView: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> PiPHostUIView {
        let view = PiPHostUIView()
        view.attach(displayLayer: displayLayer)
        return view
    }

    func updateUIView(_ uiView: PiPHostUIView, context: Context) {
        uiView.attach(displayLayer: displayLayer)
    }
}

final class PiPHostUIView: UIView {
    private weak var hostedLayer: AVSampleBufferDisplayLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(displayLayer: AVSampleBufferDisplayLayer) {
        if hostedLayer !== displayLayer {
            hostedLayer?.removeFromSuperlayer()
            displayLayer.removeFromSuperlayer()
            layer.addSublayer(displayLayer)
            hostedLayer = displayLayer
        }
        displayLayer.frame = bounds
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostedLayer?.frame = bounds
        CATransaction.commit()
    }
}
