import AuraKit
import SwiftUI

/// A radar, satellite or surface map full screen: zoom it, and play how it has changed or is forecast to.
struct MapViewerView: View {
    @StateObject private var model: MapViewerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(kind: AuraMapKind, radar: WebRadar) {
        _model = StateObject(wrappedValue: MapViewerModel(kind: kind, radar: radar))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                map
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { status }
                controls
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 700)
            }
            .background(Color.black)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(auraString("common.close")) { dismiss() }
                }
                if model.kind == .radar {
                    ToolbarItem(placement: .primaryAction) { radarMenu }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { model.open() }
        .onDisappear { model.close() }
    }

    private var title: String {
        switch model.kind {
        case .radar: return "\(auraString("card.radar.title")) · \(model.radar.name)"
        case .satellite: return auraString("card.satellite.title")
        case .surface: return auraString("card.surface.title")
        }
    }

    @ViewBuilder
    private var map: some View {
        if model.kind == .radar {
            RadarMapView(radar: model.radar, bounds: model.bounds, image: model.frame?.image)
        } else {
            ZoomableImageView(image: model.frame?.image,
                              fade: reduceMotion ? 0 : (model.kind == .surface ? 0.5 : 0.15),
                              label: title)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.state {
        case .opening: ProgressView().controlSize(.large)
        case .failed:
            VStack(spacing: 10) {
                Text(auraString("viewer.failed")).multilineTextAlignment(.center)
                Button(auraString("common.retry")) { model.open() }
                    .buttonStyle(.bordered)
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(24)
        case .ready: EmptyView()
        }
    }

    private var radarMenu: some View {
        Menu {
            Picker(auraString("viewer.radar.picker"),
                   selection: Binding(get: { model.radar }, set: { model.select(radar: $0) })) {
                ForEach(WebRadar.all, id: \.self) { Text($0.name).tag($0) }
            }
        } label: {
            Label(auraString("viewer.radar.picker"), systemImage: "antenna.radiowaves.left.and.right")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.kind == .satellite {
                Picker(auraString("viewer.channel.picker"),
                       selection: Binding(get: { model.channel }, set: { model.select(channel: $0) })) {
                    ForEach(SatelliteChannel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(model.channel.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.kind == .radar {
                AuraRadarLegend(websiteScale: true, size: .phone)
            }
            HStack(spacing: 12) {
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.state != .ready || model.progress != nil)
                .accessibilityLabel(auraString(model.isPlaying ? "viewer.pause" : "viewer.play"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(frameLabel).font(.subheadline.monospacedDigit())
                    if let progress = model.progress {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        Text(auraString("viewer.progress", progress.done, progress.total))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else if model.frames.count > 1 {
                        FrameScrubber(times: model.frames.map(\.time), index: model.index, value: frameLabel) {
                            model.seek(to: $0)
                        }
                    } else if model.isTooShort {
                        Text(auraString("viewer.tooFew")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(credit).font(.caption2).foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
    }

    /// When the picture on screen is for. Observations and charts of the whole country use UTC, as their
    /// cards do; the radar uses the clock of the phone.
    private var frameLabel: String {
        guard let frame = model.frame else { return " " }
        switch model.kind {
        case .radar: return AuraTime.stamp(frame.time)
        case .satellite: return "\(Self.utc.string(from: frame.time)) UTC"
        case .surface:
            let kind = auraString(frame.isForecast ? "viewer.frame.forecast" : "viewer.frame.analysis")
            return "\(kind) · \(Self.utc.string(from: frame.time)) UTC"
        }
    }

    private static let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEE d, HH:mm"
        return f
    }()

    private var credit: String {
        switch model.kind {
        case .radar: return auraString("viewer.credit.radar")
        case .satellite: return "AEMET · EUMETSAT"
        case .surface: return "AEMET"
        }
    }
}

/// A timeline with a mark for each picture at its own time, so a missing one shows as a gap.
private struct FrameScrubber: View {
    let times: [Date]
    let index: Int
    /// What the current position reads as.
    let value: String
    let seek: (Int) -> Void

    private static let knob: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let positions = positions(width: geo.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2)).frame(height: 3)
                ForEach(positions.indices, id: \.self) { tick in
                    Capsule().fill(.white.opacity(0.45))
                        .frame(width: 2, height: 9)
                        .offset(x: positions[tick] - 1)
                }
                if positions.indices.contains(index) {
                    Circle().fill(.white)
                        .frame(width: Self.knob, height: Self.knob)
                        .offset(x: positions[index] - Self.knob / 2)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let nearest = positions.indices.min {
                    abs(positions[$0] - drag.location.x) < abs(positions[$1] - drag.location.x)
                }
                if let nearest { seek(nearest) }
            })
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel(auraString("viewer.time"))
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            seek(direction == .increment ? index + 1 : index - 1)
        }
    }

    private func positions(width: CGFloat) -> [CGFloat] {
        guard let first = times.first, let last = times.last, last > first else { return [] }
        let span = last.timeIntervalSince(first)
        return times.map { Self.knob / 2 + CGFloat($0.timeIntervalSince(first) / span) * (width - Self.knob) }
    }
}
