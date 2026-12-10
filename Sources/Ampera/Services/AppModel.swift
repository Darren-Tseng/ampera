import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: BatterySnapshot?
    @Published private(set) var history: [HistoryPoint] = []
    @Published private(set) var lastUpdated: Date?

    private let store = HistoryStore()
    private var timer: Timer?
    private var tickCount = 0

    init() {
        history = store.samples(since: Date().addingTimeInterval(-3600))
        refresh()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        tickCount += 1
        refresh()
        if tickCount % 10 == 0 {
            if let snapshot { store.insert(snapshot) }
            history = store.samples(since: Date().addingTimeInterval(-3600))
        }
    }

    private func refresh() {
        snapshot = BatteryReader.read()
        lastUpdated = Date()
    }
}
