// Spazio sul disco di avvio. Cambia piano: il campionatore lo chiede una volta al minuto.

import Foundation

final class DiskReader {
    func read() -> DiskSample? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity else { return nil }
        let free = values.volumeAvailableCapacityForImportantUsage ?? 0
        // Libero davvero, senza lo spazio che macOS può liberare: la differenza è quella "liberabile".
        let strict = values.volumeAvailableCapacity.map(Int64.init) ?? free
        return DiskSample(total: Int64(total), free: free, purgeable: max(0, free - strict))
    }
}
