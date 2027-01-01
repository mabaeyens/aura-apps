import AuraKit
import MapKit
import SwiftUI

/// "Fenómenos singulares": the last year's reports in AEMET's Sinobas, on a map and in a list. Fetched only
/// when this screen is open.
struct SinobasView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reports: [SingularReport]?
    @State private var isLoading = true
    /// Nil shows every phenomenon.
    @State private var kind: Int?
    @State private var selected: Int?
    @State private var shown: SingularReport?

    /// The peninsula and the Balearics; the Canaries are a pan away.
    private static let spain = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.8, longitude: -3.2),
        span: MKCoordinateSpan(latitudeDelta: 10.5, longitudeDelta: 13))

    private var filtered: [SingularReport] {
        (reports ?? []).filter { kind == nil || $0.kind == kind }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(auraString("sinobas.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { filter }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(auraString("common.done")) { dismiss() }
                    }
                }
        }
        .task { await load() }
        .sheet(item: $shown, onDismiss: { selected = nil }) { ReportView(report: $0) }
        .onChange(of: selected) {
            if let selected { shown = reports?.first { $0.id == selected } }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let reports, !reports.isEmpty {
            VStack(spacing: 0) {
                map.frame(maxHeight: 320)
                List {
                    Section {
                        ForEach(filtered) { report in
                            Button { shown = report } label: { row(report) }
                                .foregroundStyle(.primary)
                        }
                    } header: {
                        Text(auraString("sinobas.count", filtered.count))
                    }
                    credit
                }
            }
        } else {
            List {
                Section {
                    if isLoading {
                        HStack(spacing: 8) { ProgressView(); Text(auraString("common.loading")) }
                    } else if reports == nil {
                        Text(auraString("sinobas.unavailable"))
                        Button(auraString("today.retry")) { Task { await load() } }
                        Link(auraString("sinobas.website"), destination: URL(string: SinobasClient.host)!)
                    } else {
                        Text(auraString("sinobas.empty"))
                    }
                }
                credit
            }
        }
    }

    private var map: some View {
        Map(initialPosition: .region(Self.spain), selection: $selected) {
            ForEach(filtered) { report in
                if let latitude = report.latitude, let longitude = report.longitude {
                    Marker(report.title, systemImage: report.symbol,
                           coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
                        .tag(report.id)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }

    @ViewBuilder
    private var filter: some View {
        let kinds = Set((reports ?? []).map(\.kind)).sorted()
        if kinds.count > 1 {
            Menu {
                Picker(auraString("sinobas.filter"), selection: $kind) {
                    Text(auraString("sinobas.filter.all")).tag(Int?.none)
                    ForEach(kinds, id: \.self) { Text(SingularReport.title(ofKind: $0)).tag(Int?.some($0)) }
                }
            } label: {
                Image(systemName: kind == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
            }
            .accessibilityLabel(auraString("sinobas.filter"))
        }
    }

    private func row(_ report: SingularReport) -> some View {
        HStack(spacing: 12) {
            Image(systemName: report.symbol)
                .frame(width: 28)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(report.title)
                Text([report.place, report.dateText].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var credit: some View {
        Section {
            Text(auraString("sinobas.credit"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func load() async {
        isLoading = true
        // A saved year goes on screen at once; AEMET's Sinobas server can take long to answer, or not at all.
        if reports == nil { reports = DiskCache.stored("sinobas-year.json") }
        reports = await DiskCache.value("sinobas-year.json", ttl: 6 * 60 * 60) {
            try await SinobasClient().reports()
        }
        isLoading = false
    }
}

/// One report, as sent.
private struct ReportView: View {
    let report: SingularReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !report.place.isEmpty {
                        LabeledContent(auraString("sinobas.place"), value: report.place)
                    }
                    LabeledContent(auraString("sinobas.date"), value: report.dateText)
                    if !report.time.isEmpty {
                        LabeledContent(auraString("sinobas.time"), value: report.time)
                    }
                    if !report.reliability.isEmpty {
                        LabeledContent(auraString("sinobas.reliability"), value: report.reliabilityText)
                    }
                }
                if !report.text.isEmpty {
                    Section(auraString("sinobas.account")) {
                        Text(report.text).textSelection(.enabled)
                    }
                }
                Section {
                    Link(destination: report.page) {
                        Label(auraString("sinobas.open"), systemImage: "arrow.up.right.square")
                    }
                } footer: {
                    Text(auraString("sinobas.credit"))
                }
            }
            .navigationTitle(report.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(auraString("common.close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private extension SingularReport {
    static func title(ofKind kind: Int) -> String {
        Phenomenon(rawValue: kind) == nil ? auraString("sinobas.kind.other") : auraString("sinobas.kind.\(kind)")
    }

    var title: String { Self.title(ofKind: kind) }

    var symbol: String { phenomenon?.symbol ?? "exclamationmark.triangle.fill" }

    /// "Cerler (Huesca)".
    var place: String {
        if town.isEmpty { return province }
        return province.isEmpty || province == town ? town : "\(town) (\(province))"
    }

    var dateText: String { day.formatted(date: .abbreviated, time: .omitted) }

    /// A grade this app does not know is shown as AEMET wrote it.
    var reliabilityText: String {
        let keys = ["alta": "sinobas.reliability.high", "media": "sinobas.reliability.medium",
                    "baja": "sinobas.reliability.low", "no validado": "sinobas.reliability.unvalidated",
                    "imposible de validar": "sinobas.reliability.unverifiable"]
        return keys[reliability.lowercased()].map { auraString($0) } ?? reliability
    }
}
