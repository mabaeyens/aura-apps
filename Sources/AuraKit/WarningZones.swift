import Foundation

/// The AEMET warning zones that apply to each municipality: its land zone, plus a coastal zone when it is by the
/// sea. Generated from AEMET's zone delimitation by `scripts/build_warning_zones.py`.
public enum WarningZones {
    /// Empty for a municipality the table does not know; the caller then falls back to the province.
    public static func zones(forINE ine: String) -> [String] { table[ine] ?? [] }

    private static let table: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "zonas_aviso", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: [String]].self, from: data)
        else { return [:] }
        return table
    }()
}
