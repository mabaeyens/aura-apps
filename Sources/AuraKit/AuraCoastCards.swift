#if os(iOS)
import SwiftUI

// The beach and coast cards, shown on Today for towns on the sea. iOS only.

/// The beaches of the town on screen and the forecast of the chosen one.
public struct AuraBeachInfo {
    public let beaches: [Beach]
    public let selected: Beach
    /// Nil when this beach's forecast could not be had; the card stays, so another can be chosen.
    public let forecast: BeachForecast?
    public let select: @MainActor (Beach) -> Void

    public init(beaches: [Beach], selected: Beach, forecast: BeachForecast?,
                select: @escaping @MainActor (Beach) -> Void) {
        self.beaches = beaches; self.selected = selected; self.forecast = forecast; self.select = select
    }
}

/// AEMET's words for a beach, in the reader's language. A word not listed is shown as AEMET wrote it.
enum BeachWords {
    private static let keys: [String: String] = [
        "despejado": "beach.sky.clear", "poco nuboso": "beach.sky.clear", "nuboso": "beach.sky.cloudy",
        "muy nuboso": "beach.sky.overcast", "chubascos": "beach.sky.showers", "lluvia": "beach.sky.rain",
        "muy nuboso con lluvia": "beach.sky.overcastRain", "nuboso con lluvia": "beach.sky.rain",
        "flojo": "beach.wind.light", "moderado": "beach.wind.moderate", "fuerte": "beach.wind.strong",
        "muy frío": "beach.feel.veryCold", "frío": "beach.feel.cold", "muy fresco": "beach.feel.veryCool",
        "fresco": "beach.feel.cool", "suave": "beach.feel.mild", "calor agradable": "beach.feel.pleasant",
        "calor moderado": "beach.feel.warm", "calor intenso": "beach.feel.hot",
    ]

    /// Wave words share "moderado" and "fuerte" with the wind, and carry AEMET's heights.
    private static let waveKeys: [String: String] = [
        "débil": "beach.waves.low", "moderado": "beach.waves.moderate", "fuerte": "beach.waves.high",
    ]

    static func text(_ word: String?) -> String { translate(word, keys) }

    static func waves(_ word: String?) -> String { translate(word, waveKeys) }

    private static func translate(_ word: String?, _ table: [String: String]) -> String {
        guard let word else { return "–" }
        if let key = table[word.lowercased()] { return auraString(key) }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    static func symbol(sky: String?) -> String {
        let word = sky?.lowercased() ?? ""
        if word.contains("chubascos") { return "cloud.sun.rain.fill" }
        if word.contains("lluvia") { return "cloud.rain.fill" }
        if word.contains("muy nuboso") { return "cloud.fill" }
        if word.contains("poco nuboso") || word.contains("despejado") { return "sun.max.fill" }
        return "cloud.sun.fill"
    }
}

/// Today at the beach, by morning and afternoon, with water temperature and waves, then the next two days.
public struct AuraBeachCard: View {
    let beach: AuraBeachInfo
    let size: AuraSize
    let now: Date

    public init(beach: AuraBeachInfo, size: AuraSize, now: Date = Date()) {
        self.beach = beach; self.size = size; self.now = now
    }

    private var days: [BeachForecast.Day] { beach.forecast?.upcoming(from: now) ?? [] }

    public var body: some View {
        AuraCard(size: size) {
            VStack(alignment: .leading, spacing: 10) {
                name
                if let today = days.first {
                    if days.count > 1 || BeachForecast.calendar.isDate(today.date, inSameDayAs: now) {
                        Text(label(today.date)).auraFont(size.smallSize, relativeTo: .callout, weight: .semibold)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    figures(today)
                    halves(today)
                    ForEach(days.dropFirst()) { day in
                        Divider().overlay(.white.opacity(0.15))
                        row(day)
                    }
                } else {
                    Text(auraString("viewer.failed"))
                        .auraFont(size.smallSize, relativeTo: .callout)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .foregroundStyle(.white)
        }
        .auraSectionTitle(auraString("card.beach.title").uppercased(), size)
    }

    /// The beach's name; a menu when the town has more than one.
    @ViewBuilder
    private var name: some View {
        let title = Text(beach.selected.name).auraFont(size.bodySize - 1, relativeTo: .headline, weight: .semibold)
        if beach.beaches.count > 1 {
            Menu {
                Picker(auraString("card.beach.title"),
                       selection: Binding(get: { beach.selected }, set: { beach.select($0) })) {
                    ForEach(beach.beaches) { Text($0.name).tag($0) }
                }
            } label: {
                HStack(spacing: 5) {
                    title.multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                }
                .foregroundStyle(.white)
            }
        } else {
            title
        }
    }

    private func figures(_ day: BeachForecast.Day) -> some View {
        HStack(alignment: .top, spacing: 8) {
            figure(auraString("beach.water"), day.waterTemp.map { "\($0)°" })
            figure(auraString("beach.air"), day.maxTemp.map { "\($0)°" })
            figure(auraString("beach.uv"), day.uvMax.map(String.init))
            figure(auraString("beach.feel"), day.sensation.map { BeachWords.text($0) })
        }
    }

    @ViewBuilder
    private func figure(_ title: String, _ value: String?) -> some View {
        if let value {
            VStack(spacing: 2) {
                Text(value).auraFont(size.bodySize + 2, relativeTo: .title3, weight: .semibold)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(title).auraFont(size.smallSize - 2, relativeTo: .caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    private func halves(_ day: BeachForecast.Day) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                // An empty Text, not Color.clear: a flexible filler here starves the two columns of width.
                Text("")
                Text(auraString("beach.morning"))
                Text(auraString("beach.afternoon"))
            }
            .foregroundStyle(.white.opacity(0.6))
            GridRow {
                heading(auraString("beach.sky"))
                sky(day.morning.sky)
                sky(day.afternoon.sky)
            }
            GridRow {
                heading(auraString("beach.wind"))
                Text(BeachWords.text(day.morning.wind))
                Text(BeachWords.text(day.afternoon.wind))
            }
            GridRow {
                heading(auraString("beach.waves"))
                Text(BeachWords.waves(day.morning.waves))
                Text(BeachWords.waves(day.afternoon.waves))
            }
        }
        .auraFont(size.smallSize, relativeTo: .callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View {
        Text(text).foregroundStyle(.white.opacity(0.6))
    }

    private func sky(_ word: String?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: BeachWords.symbol(sky: word)).symbolRenderingMode(.multicolor)
                .accessibilityHidden(true)
            Text(BeachWords.text(word))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One of the following days, on a line or two.
    private func row(_ day: BeachForecast.Day) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(label(day.date)).fontWeight(.semibold)
                Image(systemName: BeachWords.symbol(sky: day.morning.sky)).symbolRenderingMode(.multicolor)
                Image(systemName: BeachWords.symbol(sky: day.afternoon.sky)).symbolRenderingMode(.multicolor)
                Spacer(minLength: 4)
                if let water = day.waterTemp { Text(auraString("beach.row.water", water)) }
                if let air = day.maxTemp { Text(auraString("beach.row.air", air)) }
            }
            Text("\(auraString("beach.waves")): \(BeachWords.waves(day.afternoon.waves)) · "
                 + "\(auraString("beach.wind")): \(BeachWords.text(day.afternoon.wind))")
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .auraFont(size.smallSize, relativeTo: .callout)
        .accessibilityElement(children: .combine)
    }

    private func label(_ date: Date) -> String {
        let calendar = BeachForecast.calendar
        if calendar.isDate(date, inSameDayAs: now) { return auraString("national.range.today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return auraString("national.range.tomorrow")
        }
        return AuraTime.shortWeekday(date)
    }
}

/// The marine bulletin of the town's coast: the warning and general situation, with every sea zone a tap away.
public struct AuraCoastCard: View {
    let coast: Coast
    let bulletin: CoastalBulletin
    let size: AuraSize
    @State private var showsSheet = false

    public init(coast: Coast, bulletin: CoastalBulletin, size: AuraSize) {
        self.coast = coast; self.bulletin = bulletin; self.size = size
    }

    fileprivate static let amber = Color(red: 1.0, green: 0.72, blue: 0.30)

    public var body: some View {
        AuraCard(size: size) {
            VStack(alignment: .leading, spacing: 10) {
                if let warning = bulletin.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .auraFont(size.bodySize - 3, relativeTo: .subheadline, weight: .medium)
                        .foregroundStyle(Self.amber)
                        .lineLimit(5)
                }
                if let situation = bulletin.situation {
                    Text(situation)
                        .auraFont(size.bodySize - 3, relativeTo: .body)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(4)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(coast.name)
                        .auraFont(size.smallSize, relativeTo: .callout)
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Text(auraString("card.coast.zones"))
                        Image(systemName: "chevron.right")
                    }
                    .auraFont(size.smallSize - 2, relativeTo: .callout, weight: .semibold)
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .auraSectionTitle(auraString("card.coast.title").uppercased(), size)
        .contentShape(Rectangle())
        .onTapGesture { showsSheet = true }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showsSheet = true }
        .sheet(isPresented: $showsSheet) {
            AuraCoastSheet(coast: coast, bulletin: bulletin)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

/// The whole bulletin, as AEMET writes it.
public struct AuraCoastSheet: View {
    let coast: Coast
    let bulletin: CoastalBulletin
    @Environment(\.dismiss) private var dismiss

    public init(coast: Coast, bulletin: CoastalBulletin) {
        self.coast = coast; self.bulletin = bulletin
    }

    public var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.12, blue: 0.19),
                                    Color(red: 0.03, green: 0.04, blue: 0.08)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(coast.name).font(.title2.weight(.semibold))
                        Spacer()
                        Button(auraString("common.done")) { dismiss() }
                    }
                    if let warning = bulletin.warning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(AuraCoastCard.amber)
                    }
                    if let situation = bulletin.situation {
                        section(auraString("coast.situation"), situation)
                    }
                    ForEach(bulletin.zones) { section($0.name, $0.text) }
                    if let trend = bulletin.trend {
                        section(auraString("coast.trend"), trend)
                    }
                    Text(auraString("coast.credit"))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .foregroundStyle(.white)
                .textSelection(.enabled)
                .padding(20)
            }
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Coast {
    var name: String { auraString("coast.name.\(rawValue)") }
}
#endif
