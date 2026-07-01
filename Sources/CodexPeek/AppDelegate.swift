import AppKit
import CodexPeekCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let fallbackRefreshInterval: TimeInterval = 300
    private static let displayRefreshInterval: TimeInterval = 60
    private static let refreshDebounceInterval: TimeInterval = 10

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let fetcher: CodexUsageMonitoring
    private var fetchTimer: Timer?
    private var displayTimer: Timer?
    private var latestSnapshot: CodexUsageSnapshot?
    private var latestError: Error?
    private var isRefreshing = false
    private var lastRefreshStartedAt: Date?
    private var overviewPanel: NSPanel?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

    init(fetcher: CodexUsageMonitoring = CodexUsageMonitor()) {
        self.fetcher = fetcher
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        configureStatusButton()
        configureUsageCallbacks()
        updateStatusTitle()
        rebuildMenu()
        startMonitoring()

        fetchTimer = Timer.scheduledTimer(withTimeInterval: Self.fallbackRefreshInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        displayTimer = Timer.scheduledTimer(withTimeInterval: Self.displayRefreshInterval, repeats: true) { [weak self] _ in
            self?.updateStatusTitle()
            self?.rebuildMenu()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        fetchTimer?.invalidate()
        displayTimer?.invalidate()
        fetcher.shutdown()
        removeEventMonitors()
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else {
            return
        }

        if overviewPanel?.isVisible == true {
            closeOverviewPanel()
            return
        }

        refresh()
        showOverviewPanel(relativeTo: button)
    }

    private func refresh() {
        guard !isRefreshing else {
            return
        }

        let now = Date()
        if let lastRefreshStartedAt, now.timeIntervalSince(lastRefreshStartedAt) < Self.refreshDebounceInterval {
            return
        }
        lastRefreshStartedAt = now

        isRefreshing = true
        updateStatusTitle()
        rebuildMenu()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }

            do {
                let snapshot = try self.fetcher.fetch()
                DispatchQueue.main.async {
                    self.handleSnapshot(snapshot)
                }
            } catch {
                DispatchQueue.main.async {
                    self.handleError(error)
                }
            }
        }
    }

    private func configureUsageCallbacks() {
        fetcher.onSnapshot = { [weak self] snapshot in
            DispatchQueue.main.async {
                self?.handleSnapshot(snapshot)
            }
        }
        fetcher.onError = { [weak self] error in
            DispatchQueue.main.async {
                self?.handleError(error)
            }
        }
    }

    private func startMonitoring() {
        lastRefreshStartedAt = Date()
        isRefreshing = true
        updateStatusTitle()
        rebuildMenu()
        fetcher.start()
    }

    private func handleSnapshot(_ snapshot: CodexUsageSnapshot) {
        latestSnapshot = snapshot
        latestError = nil
        isRefreshing = false
        updateStatusTitle()
        rebuildMenu()
    }

    private func handleError(_ error: Error) {
        latestError = error
        isRefreshing = false
        updateStatusTitle()
        rebuildMenu()
    }

    private func updateStatusTitle() {
        guard let button = statusItem.button else {
            return
        }

        let model = statusBarModel()
        let image = StatusBarImageRenderer.render(model, appearance: button.effectiveAppearance)
        statusItem.length = image.size.width
        button.title = ""
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.image = image
        button.toolTip = statusTooltip()
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else {
            return
        }

        button.title = ""
        button.target = self
        button.action = #selector(togglePopover(_:))
    }

    private func rebuildMenu() {
        if overviewPanel?.isVisible == true {
            showOverviewPanel(relativeTo: statusItem.button)
        }
    }

    private func showOverviewPanel(relativeTo button: NSStatusBarButton?) {
        guard let button else {
            return
        }

        let contentView = UsageOverviewMenuView(
            model: menuOverviewModel(),
            onQuit: { [weak self] in
                self?.quitClicked()
            }
        )
        let panel = overviewPanel ?? makeOverviewPanel(size: contentView.frame.size)
        panel.contentView = contentView
        panel.setContentSize(contentView.frame.size)
        panel.orderFrontRegardless()
        panel.setFrame(panelFrame(for: button, panelSize: contentView.frame.size), display: true)
        overviewPanel = panel
        installEventMonitors()
    }

    private func makeOverviewPanel(size: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private func panelFrame(for button: NSStatusBarButton, panelSize: NSSize) -> NSRect {
        guard let window = button.window else {
            return NSRect(origin: .zero, size: panelSize)
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = window.convertToScreen(buttonRectInWindow)
        let x = round(buttonRectOnScreen.maxX - panelSize.width)
        let y = round(buttonRectOnScreen.minY - panelSize.height - 6)
        return NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height)
    }

    private func closeOverviewPanel() {
        overviewPanel?.orderOut(nil)
        removeEventMonitors()
    }

    private func installEventMonitors() {
        removeEventMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            self?.closeOverviewPanel()
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown, event.keyCode == 53 {
                self.closeOverviewPanel()
                return nil
            }

            guard let panel = self.overviewPanel, panel.isVisible else {
                return event
            }

            if let eventWindow = event.window, eventWindow === panel || eventWindow === self.statusItem.button?.window {
                return event
            }

            self.closeOverviewPanel()
            return event
        }
    }

    private func removeEventMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
    }

    private func statusBarModel() -> StatusBarModel {
        let window = latestSnapshot?.current
        let percent = window.map(remainingPercent)
        return StatusBarModel(
            percentText: percent.map { "\($0)%" } ?? "--%",
            percentValue: percent,
            resetText: currentResetTimeText(for: window),
            accentColor: accentColor(for: percent),
            isError: latestError != nil && latestSnapshot == nil
        )
    }

    private func menuOverviewModel() -> UsageOverviewModel {
        UsageOverviewModel(
            current: UsageCardModel(
                title: "5小时",
                percentText: percentText(for: latestSnapshot?.current),
                percentValue: latestSnapshot?.current.map(remainingPercent),
                footerText: currentCardFooterText(for: latestSnapshot?.current),
                accentColor: accentColor(for: latestSnapshot?.current.map(remainingPercent))
            ),
            weekly: UsageCardModel(
                title: "1周",
                percentText: percentText(for: latestSnapshot?.weekly),
                percentValue: latestSnapshot?.weekly.map(remainingPercent),
                footerText: weeklyCardFooterText(for: latestSnapshot?.weekly),
                accentColor: accentColor(for: latestSnapshot?.weekly.map(remainingPercent))
            ),
            captionText: captionText()
        )
    }

    private func statusTooltip() -> String {
        guard let snapshot = latestSnapshot else {
            if let latestError {
                return latestError.localizedDescription
            }
            return isRefreshing ? "Syncing Codex usage..." : "Codex usage not loaded"
        }

        let currentPercent = percentText(for: snapshot.current)
        let weeklyPercent = percentText(for: snapshot.weekly)
        return "5小时剩余 \(currentPercent)，重置 \(currentResetTimeText(for: snapshot.current))\n1周剩余 \(weeklyPercent)，\(weeklyCardFooterText(for: snapshot.weekly))"
    }

    private func captionText() -> String {
        if let latestError, latestSnapshot == nil {
            return latestError.localizedDescription
        }

        if isRefreshing && latestSnapshot == nil {
            return "同步中..."
        }

        if let updatedAt = latestSnapshot?.updatedAt {
            return "更新于 \(Self.captionTimeFormatter.string(from: updatedAt))"
        }

        return "等待 Codex 数据..."
    }

    private func percentText(for window: RateWindow?) -> String {
        window.map { "\(remainingPercent($0))%" } ?? "--%"
    }

    private func remainingPercent(_ window: RateWindow) -> Int {
        Int(window.remainingPercent.rounded())
    }

    private func accentColor(for percent: Int?) -> NSColor {
        guard let percent else {
            return NSColor.tertiaryLabelColor
        }

        return percent < 20 ? .systemRed : .systemGreen
    }

    private func currentResetTimeText(for window: RateWindow?) -> String {
        guard let resetsAt = window?.resetsAt else {
            return "--:--"
        }

        return Self.menuBarTimeFormatter.string(from: resetsAt)
    }

    private func currentCardFooterText(for window: RateWindow?) -> String {
        guard let resetsAt = window?.resetsAt else {
            return "--:-- 重置"
        }

        return "\(Self.menuBarTimeFormatter.string(from: resetsAt)) 重置"
    }

    private func weeklyCardFooterText(for window: RateWindow?) -> String {
        guard let resetsAt = window?.resetsAt else {
            return "-- 更新"
        }

        return "\(Self.weeklyDateFormatter.string(from: resetsAt)) 更新"
    }

    private static let menuBarTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let weeklyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日(EEE)"
        return formatter
    }()

    private static let captionTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeStyle = .short
        return formatter
    }()
}

private struct StatusBarModel {
    let percentText: String
    let percentValue: Int?
    let resetText: String
    let accentColor: NSColor
    let isError: Bool
}

private struct UsageCardModel {
    let title: String
    let percentText: String
    let percentValue: Int?
    let footerText: String
    let accentColor: NSColor
}

private struct UsageOverviewModel {
    let current: UsageCardModel
    let weekly: UsageCardModel
    let captionText: String
}

private enum MenuBarPalette {
    static let text = NSColor(calibratedWhite: 0.94, alpha: 1)
    static let secondaryText = NSColor(calibratedWhite: 0.84, alpha: 1)
    static let tertiaryText = NSColor(calibratedWhite: 0.72, alpha: 1)
    static let panelBackground = NSColor(calibratedWhite: 0.0, alpha: 0.85)
    static let divider = NSColor(calibratedWhite: 1, alpha: 0.10)
    static let gaugeTrack = NSColor(calibratedWhite: 1, alpha: 0.22)
}

private enum FontLibrary {
    static func regularFont(size: CGFloat, fallbackWeight: NSFont.Weight = .regular) -> NSFont {
        roundedSystemFont(size: size, weight: fallbackWeight)
    }

    static func semiboldFont(size: CGFloat, fallbackWeight: NSFont.Weight = .semibold) -> NSFont {
        roundedSystemFont(size: size, weight: fallbackWeight)
    }

    private static func roundedSystemFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let baseFont = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = baseFont.fontDescriptor.withDesign(.rounded),
              let roundedFont = NSFont(descriptor: descriptor, size: size) else {
            return baseFont
        }
        return roundedFont
    }
}

private enum StatusBarImageRenderer {
    private struct Metrics {
        let imageSize = NSSize(width: 84, height: 18)
        let gaugeRect = NSRect(x: 2, y: 0, width: 38, height: 17)
        let dividerX: CGFloat = 43
        let timeRect = NSRect(x: 47, y: 0, width: 43, height: 18)
        let percentFont = FontLibrary.regularFont(size: 8.0)
        let timeFont = FontLibrary.regularFont(size: 12.0)
    }

    static func render(_ model: StatusBarModel, appearance: NSAppearance) -> NSImage {
        let metrics = Metrics()
        let image = NSImage(size: metrics.imageSize)

        image.lockFocus()
        defer { image.unlockFocus() }

        appearance.performAsCurrentDrawingAppearance {
            NSColor.clear.setFill()
            NSRect(origin: .zero, size: metrics.imageSize).fill()

            drawGauge(in: metrics.gaugeRect, percentText: model.percentText, percentValue: model.percentValue, accentColor: model.accentColor, isError: model.isError)
            drawDivider(atX: metrics.dividerX)
            drawTime(model.resetText, in: metrics.timeRect, isError: model.isError)
        }

        image.isTemplate = false
        return image
    }

    private static func drawGauge(
        in rect: NSRect,
        percentText: String,
        percentValue: Int?,
        accentColor: NSColor,
        isError: Bool
    ) {
        let geometry = gaugeMetrics(for: rect)
        let startAngle: CGFloat = 180
        let endAngle: CGFloat = 0
        let lineWidth: CGFloat = 3.1
        let fraction = min(1, max(0, CGFloat(percentValue ?? 0) / 100))

        let track = NSBezierPath()
        track.lineCapStyle = .round
        track.lineWidth = lineWidth
        track.appendArc(withCenter: geometry.center, radius: geometry.radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
        MenuBarPalette.gaugeTrack.setStroke()
        track.stroke()

        if let percentValue, percentValue > 0 {
            let fill = NSBezierPath()
            fill.lineCapStyle = .round
            fill.lineWidth = lineWidth
            fill.appendArc(withCenter: geometry.center, radius: geometry.radius, startAngle: startAngle, endAngle: startAngle - 180 * fraction, clockwise: true)
            (isError ? NSColor.systemRed : accentColor).setStroke()
            fill.stroke()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: Metrics().percentFont,
            .foregroundColor: isError ? NSColor.systemRed : MenuBarPalette.text
        ]
        drawCenteredTextBottomAligned(
            percentText,
            in: NSRect(x: rect.minX, y: geometry.arcBottom, width: rect.width, height: 14),
            attributes: attributes
        )
    }

    private static func drawDivider(atX x: CGFloat) {
        let path = NSBezierPath()
        path.lineWidth = 1.2
        path.move(to: NSPoint(x: x, y: 2))
        path.line(to: NSPoint(x: x, y: 16))
        MenuBarPalette.secondaryText.withAlphaComponent(0.45).setStroke()
        path.stroke()
    }

    private static func drawTime(_ text: String, in rect: NSRect, isError: Bool) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Metrics().timeFont,
            .foregroundColor: isError ? NSColor.systemRed : MenuBarPalette.text
        ]
        drawLeftTextTopAligned(
            text,
            in: NSRect(x: rect.minX, y: rect.minY + 2, width: rect.width, height: rect.height - 4),
            attributes: attributes
        )
    }

    private static func gaugeMetrics(for rect: NSRect) -> GaugeGeometry {
        let center = NSPoint(x: rect.midX, y: rect.minY + rect.height * 0.10)
        let radius = rect.width * 0.35
        let lineWidth: CGFloat = 3.1
        return GaugeGeometry(
            center: center,
            radius: radius,
            arcTop: center.y + radius + lineWidth / 2,
            arcBottom: center.y - lineWidth / 2
        )
    }

    private static func drawCenteredTextBottomAligned(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.midX - size.width / 2), y: floor(rect.minY))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private static func drawLeftTextTopAligned(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.minX), y: floor(rect.maxY - size.height))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }
}

private final class UsageOverviewMenuView: NSView {
    private enum Layout {
        static let titleGap: CGFloat = 8
        static let footerGap: CGFloat = 24
        static let gaugeWidthInset: CGFloat = 22
        static let gaugeHeight: CGFloat = 56
        static let gaugeBottomOffset: CGFloat = 0
        static let titleHeight: CGFloat = 18
        static let footerHeight: CGFloat = 18
        static let bottomRowHeight: CGFloat = 22
        static let bottomInsetX: CGFloat = 18
        static let bottomInsetY: CGFloat = 12
    }

    private let model: UsageOverviewModel
    private let onQuit: () -> Void
    private var quitRect: NSRect = .zero

    init(model: UsageOverviewModel, onQuit: @escaping () -> Void) {
        self.model = model
        self.onQuit = onQuit
        super.init(frame: NSRect(x: 0, y: 0, width: 344, height: 204))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let background = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        MenuBarPalette.panelBackground.setFill()
        background.fill()

        let cardWidth = (bounds.width - 36) / 2
        let cardHeight: CGFloat = 150
        let cardBottom: CGFloat = 38
        let leftCard = NSRect(x: 12, y: cardBottom, width: cardWidth, height: cardHeight)
        let rightCard = NSRect(x: 20 + cardWidth, y: cardBottom, width: cardWidth, height: cardHeight)
        let dividerX = leftCard.maxX + 4

        let divider = NSBezierPath()
        divider.lineWidth = 1
        divider.move(to: NSPoint(x: dividerX, y: cardBottom + 12))
        divider.line(to: NSPoint(x: dividerX, y: cardBottom + cardHeight - 12))
        MenuBarPalette.divider.setStroke()
        divider.stroke()

        drawCard(model.current, in: leftCard)
        drawCard(model.weekly, in: rightCard)
        drawBottomRow(
            updatedText: model.captionText,
            in: NSRect(
                x: Layout.bottomInsetX,
                y: Layout.bottomInsetY,
                width: bounds.width - Layout.bottomInsetX * 2,
                height: Layout.bottomRowHeight
            )
        )
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if quitRect.contains(point) {
            onQuit()
            return
        }
        super.mouseDown(with: event)
    }

    private func drawCard(_ card: UsageCardModel, in rect: NSRect) {
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: FontLibrary.regularFont(size: 13),
            .foregroundColor: MenuBarPalette.secondaryText
        ]
        let gaugeRect = NSRect(
            x: rect.minX + Layout.gaugeWidthInset,
            y: rect.minY + Layout.gaugeBottomOffset,
            width: rect.width - Layout.gaugeWidthInset * 2,
            height: Layout.gaugeHeight
        )
        let gaugeGeometry = gaugeMetrics(for: gaugeRect)

        drawCenteredTextBottomAligned(
            card.title,
            in: NSRect(
                x: rect.minX + 12,
                y: gaugeGeometry.arcTop + Layout.titleGap,
                width: rect.width - 24,
                height: Layout.titleHeight
            ),
            attributes: titleAttributes
        )

        drawGauge(
            in: gaugeRect,
            geometry: gaugeGeometry,
            percentText: card.percentText,
            percentValue: card.percentValue,
            accentColor: card.accentColor
        )

        let footerAttributes: [NSAttributedString.Key: Any] = [
            .font: FontLibrary.regularFont(size: 12),
            .foregroundColor: MenuBarPalette.text
        ]
        drawCenteredTextTopAligned(
            card.footerText,
            in: NSRect(
                x: rect.minX + 10,
                y: gaugeGeometry.arcBottom - Layout.footerGap - Layout.footerHeight,
                width: rect.width - 20,
                height: Layout.footerHeight
            ),
            attributes: footerAttributes
        )
    }

    private func drawGauge(
        in rect: NSRect,
        geometry: GaugeGeometry,
        percentText: String,
        percentValue: Int?,
        accentColor: NSColor
    ) {
        let lineWidth: CGFloat = 10
        let fraction = min(1, max(0, CGFloat(percentValue ?? 0) / 100))

        let track = NSBezierPath()
        track.lineCapStyle = .round
        track.lineWidth = lineWidth
        track.appendArc(withCenter: geometry.center, radius: geometry.radius, startAngle: 180, endAngle: 0, clockwise: true)
        MenuBarPalette.gaugeTrack.setStroke()
        track.stroke()

        if let percentValue, percentValue > 0 {
            let fill = NSBezierPath()
            fill.lineCapStyle = .round
            fill.lineWidth = lineWidth
            fill.appendArc(withCenter: geometry.center, radius: geometry.radius, startAngle: 180, endAngle: 180 - 180 * fraction, clockwise: true)
            accentColor.setStroke()
            fill.stroke()
        }

        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: FontLibrary.semiboldFont(size: 24),
            .foregroundColor: MenuBarPalette.text
        ]
        drawCenteredTextBottomAligned(
            percentText,
            in: NSRect(x: rect.minX, y: geometry.arcBottom, width: rect.width, height: 28),
            attributes: textAttributes
        )
    }

    private func gaugeMetrics(for rect: NSRect) -> GaugeGeometry {
        let center = NSPoint(x: rect.midX, y: rect.maxY - 4)
        let radius = rect.width * 0.38
        let lineWidth: CGFloat = 10
        return GaugeGeometry(
            center: center,
            radius: radius,
            arcTop: center.y + radius + lineWidth / 2,
            arcBottom: center.y - lineWidth / 2
        )
    }

    private func drawBottomRow(updatedText text: String, in rect: NSRect) {
        let updatedAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: MenuBarPalette.tertiaryText
        ]
        let quitAttributes = updatedAttributes

        drawLeftTextCentered(text, in: rect, attributes: updatedAttributes)
        let quitLabel = "退出"
        let quitSize = (quitLabel as NSString).size(withAttributes: quitAttributes)
        quitRect = NSRect(
            x: rect.maxX - quitSize.width,
            y: rect.midY - quitSize.height / 2,
            width: quitSize.width,
            height: quitSize.height
        ).insetBy(dx: -6, dy: -4)
        drawRightTextCentered(quitLabel, in: rect, attributes: quitAttributes)
    }

    private func drawCaption(_ text: String, in rect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: MenuBarPalette.tertiaryText
        ]
        drawCenteredText(text, in: rect, attributes: attributes)
    }

    private func drawCenteredText(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.midX - size.width / 2), y: floor(rect.midY - size.height / 2))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private func drawCenteredTextBottomAligned(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.midX - size.width / 2), y: floor(rect.minY))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private func drawCenteredTextTopAligned(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.midX - size.width / 2), y: floor(rect.maxY - size.height))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private func drawLeftTextCentered(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.minX), y: floor(rect.midY - size.height / 2))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private func drawRightTextCentered(
        _ text: String,
        in rect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let size = (text as NSString).size(withAttributes: attributes)
        let point = NSPoint(x: floor(rect.maxX - size.width), y: floor(rect.midY - size.height / 2))
        (text as NSString).draw(at: point, withAttributes: attributes)
    }
}

private struct GaugeGeometry {
    let center: NSPoint
    let radius: CGFloat
    let arcTop: CGFloat
    let arcBottom: CGFloat
}
