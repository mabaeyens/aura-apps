import AuraKit
import PDFKit
import SwiftUI

/// "Montaña": AEMET's mountain forecast by area, and the avalanche bulletins as published. Fetched only when
/// this screen is open.
struct MountainView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var areas: [MountainArea] {
        search.isEmpty ? MountainArea.all : MountainArea.all.filter { $0.matches(search) }
    }

    var body: some View {
        NavigationStack {
            List(areas) { area in
                NavigationLink(value: area) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(area.name)
                        if !area.resorts.isEmpty {
                            Text(area.resorts.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(auraString("mountain.title"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: auraString("mountain.search"))
            .navigationDestination(for: MountainArea.self) { MountainAreaView(area: $0) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(auraString("common.done")) { dismiss() }
                }
            }
        }
    }
}

private struct MountainAreaView: View {
    let area: MountainArea

    /// Days from today: AEMET keeps five.
    @State private var offset = 0
    @State private var forecast: MountainForecast?
    @State private var isLoading = false
    @State private var shownDocument: MountainArea.Document?

    var body: some View {
        List {
            if area.hasForecast { forecastSections }
            documentSections
            Section {
                Text(auraString("mountain.credit"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(area.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: offset) { await load() }
        .sheet(item: $shownDocument) { DocumentView(document: $0) }
    }

    @ViewBuilder
    private var forecastSections: some View {
        Section {
            Picker(auraString("mountain.day"), selection: $offset) {
                ForEach(0..<5, id: \.self) { Text(dayLabel($0)).tag($0) }
            }
            .pickerStyle(.segmented)
        } footer: {
            if let issued = forecast?.issued {
                Text(auraString("mountain.issued", AuraTime.stamp(issued)))
            }
        }

        if let forecast {
            Section { items(forecast.weather) }
            if !forecast.altitude.isEmpty {
                Section(auraString("mountain.aloft")) { items(forecast.altitude) }
            }
            if !forecast.places.isEmpty {
                Section(auraString("mountain.places")) {
                    ForEach(forecast.places) { place($0) }
                }
            }
        } else {
            Section {
                if isLoading {
                    HStack(spacing: 8) { ProgressView(); Text(auraString("common.loading")) }
                } else {
                    Text(auraString("mountain.unavailable"))
                }
            }
        }
    }

    private func items(_ items: [MountainForecast.Item]) -> some View {
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.footnote).foregroundStyle(.secondary)
                Text(item.text).textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func place(_ place: MountainForecast.Place) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(place.name) · \(place.altitude)")
            Text([temperature("mountain.minimum", place.minimum, feels: place.feelsMinimum),
                  temperature("mountain.maximum", place.maximum, feels: place.feelsMaximum)]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Mín. -13° (sensación -28°)".
    private func temperature(_ key: String, _ value: Int?, feels: Int?) -> String? {
        guard let value else { return nil }
        let text = auraString(key, value)
        guard let feels, feels != value else { return text }
        return "\(text) (\(auraString("mountain.feels", feels)))"
    }

    @ViewBuilder
    private var documentSections: some View {
        if let document = area.forecastDocument {
            Section {
                button(auraString("mountain.forecastPDF"), document)
            }
        }
        if !area.avalancheDocuments.isEmpty || area.avalanchePage != nil {
            Section {
                ForEach(area.avalancheDocuments, id: \.url) { document in
                    button(document.subject ?? area.name, document)
                }
                if let page = area.avalanchePage {
                    Link(destination: page) {
                        Label(auraString("mountain.avalanche.icgc"), systemImage: "arrow.up.right.square")
                    }
                }
            } header: {
                Text(auraString("mountain.avalanche"))
            } footer: {
                Text(auraString("mountain.avalanche.footer"))
            }
        }
    }

    private func button(_ title: String, _ document: MountainArea.Document) -> some View {
        Button { shownDocument = document } label: {
            Label(title, systemImage: "doc.richtext")
        }
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
    }

    private func dayLabel(_ offset: Int) -> String {
        offset == 0 ? auraString("national.range.today") : AuraTime.shortWeekday(day(offset))
    }

    private func load() async {
        guard area.hasForecast else { return }
        let date = day(offset)
        forecast = nil
        isLoading = true
        let loaded = await DiskCache.value(
            "mountain-\(area.id)-\(AEMETWebClient.mountainStamp(date)).json", ttl: 3 * 60 * 60
        ) {
            try await AEMETWebClient().mountainForecast(area, on: date)
        }
        // Another day was picked while this one was loading.
        guard !Task.isCancelled else { return }
        forecast = loaded
        isLoading = false
    }
}

extension MountainArea.Document: @retroactive Identifiable {
    public var id: URL { url }
}

/// A published PDF, shown as it is: its own first page carries its date.
private struct DocumentView: View {
    let document: MountainArea.Document
    @Environment(\.dismiss) private var dismiss
    @State private var pdf: PDFDocument?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let pdf {
                    PDFPages(document: pdf)
                } else if failed {
                    Text(auraString("viewer.failed")).padding()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(auraString("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: document.url)
                }
            }
        }
        .task { await load() }
    }

    /// The published file, or the last copy of it when there is no connection.
    private func load() async {
        let file = DiskCache.directory.appendingPathComponent("mountain-\(document.url.lastPathComponent)")
        if let data = try? await AEMETWebClient().document(document) {
            try? data.write(to: file, options: .atomic)
        }
        pdf = (try? Data(contentsOf: file)).flatMap { PDFDocument(data: $0) }
        failed = pdf == nil
    }
}

private struct PDFPages: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
    }
}
