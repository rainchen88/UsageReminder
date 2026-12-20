import Sparkle

final class Updates {
    private var controller: SPUStandardUpdaterController?

    func configure(_ automatic: Bool) {
        if automatic { start() }
        controller?.updater.automaticallyChecksForUpdates = automatic
    }

    private func start() {
        guard controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func check() {
        start()
        controller?.checkForUpdates(nil)
    }
}
