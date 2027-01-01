import AuraKit
import MapKit
import SwiftUI

/// An Apple Maps view of the area around a radar with one radar picture laid over it. The picture is an
/// image view kept on its corners as the map moves, so changing frames is instant and never flickers.
struct RadarMapView: UIViewRepresentable {
    let radar: WebRadar
    let bounds: RadarBounds?
    let image: UIImage?

    func makeUIView(context: Context) -> RadarMapContainer { RadarMapContainer() }

    func updateUIView(_ view: RadarMapContainer, context: Context) {
        view.show(radar: radar, bounds: bounds, image: image)
    }
}

final class RadarMapContainer: UIView, MKMapViewDelegate {
    private let map = MKMapView()
    private let overlay = UIImageView()
    private var covered: RadarBounds?
    private var radar: WebRadar?
    /// The map has yet to be moved to the radar: it cannot be before it has a size.
    private var needsRegion = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.overrideUserInterfaceStyle = .dark
        // With no rotation or tilt the picture's two corners are enough to place it.
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 40_000,
                                                        maxCenterCoordinateDistance: 4_000_000)
        map.delegate = self
        overlay.alpha = 0.85
        overlay.isUserInteractionEnabled = false
        clipsToBounds = true
        addSubview(map)
        addSubview(overlay)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(radar newRadar: WebRadar, bounds newBounds: RadarBounds?, image: UIImage?) {
        if radar != newRadar {
            radar = newRadar
            needsRegion = true
            setNeedsLayout()
        }
        covered = newBounds
        overlay.image = image
        placeOverlay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        map.frame = bounds
        if needsRegion, let radar, bounds.width > 0, bounds.height > 0 {
            let span = 2 * (WebRadar.rangeKm + 10) * 1000
            map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: radar.latitude,
                                                                            longitude: radar.longitude),
                                             latitudinalMeters: span, longitudinalMeters: span), animated: false)
            needsRegion = false
        }
        placeOverlay()
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        placeOverlay()
    }

    private func placeOverlay() {
        guard let box = covered, bounds.width > 0 else { overlay.isHidden = true; return }
        let northWest = map.convert(CLLocationCoordinate2D(latitude: box.north, longitude: box.west),
                                    toPointTo: self)
        let southEast = map.convert(CLLocationCoordinate2D(latitude: box.south, longitude: box.east),
                                    toPointTo: self)
        overlay.frame = CGRect(x: northWest.x, y: northWest.y,
                               width: southEast.x - northWest.x, height: southEast.y - northWest.y)
        overlay.isHidden = false
    }
}
