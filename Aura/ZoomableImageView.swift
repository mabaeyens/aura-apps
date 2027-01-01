import SwiftUI
import UIKit

/// A picture that can be pinched, panned and double-tapped. Replacing the picture with another of the same
/// size keeps the zoom and position, so an animation can be watched up close.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage?
    /// Seconds of cross-fade between one picture and the next.
    var fade: TimeInterval = 0
    let label: String

    func makeUIView(context: Context) -> ZoomingScrollView { ZoomingScrollView() }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.show(image, fade: fade, label: label)
    }
}

final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    private let picture = UIImageView()
    /// The size the picture was last fitted into.
    private var fittedInto = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = .image
        addSubview(picture)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ image: UIImage?, fade: TimeInterval, label: String) {
        picture.accessibilityLabel = label
        guard image !== picture.image else { return }
        let sameSize = image?.size == picture.image?.size
        if fade > 0, sameSize, picture.image != nil {
            UIView.transition(with: picture, duration: fade, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.picture.image = image
            }
        } else {
            picture.image = image
        }
        if !sameSize {
            fittedInto = .zero
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fittedInto, let size = picture.image?.size, size.width > 0, bounds.width > 0 {
            fittedInto = bounds.size
            zoomScale = 1
            let scale = min(bounds.width / size.width, bounds.height / size.height)
            picture.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
            contentSize = picture.frame.size
        }
        centre()
    }

    /// Keeps a picture smaller than the view in its middle.
    private func centre() {
        let x = max(0, (bounds.width - contentSize.width) / 2)
        let y = max(0, (bounds.height - contentSize.height) / 2)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centre() }

    @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            let point = tap.location(in: picture)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                            width: size.width, height: size.height), animated: true)
        }
    }
}
