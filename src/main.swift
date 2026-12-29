import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let scriptPath: String = {
        if let bundled = Bundle.main.path(forResource: "hotspot-ttl", ofType: nil) {
            return bundled
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/hotspot-ttl").path
    }()

    private var statusItem: NSStatusItem!
    private var menu: NSMenu!

    private var headerItem: NSMenuItem!
    private var detailsItem: NSMenuItem!
    private var toggleItem: NSMenuItem!
    private var refreshTimer: Timer?
    private var isEnabled = false
    private var isBusy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        menu.delegate = self

        headerItem = NSMenuItem(title: "Status: Checking…", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        detailsItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        detailsItem.isEnabled = false
        menu.addItem(detailsItem)

        menu.addItem(.separator())

        toggleItem = NSMenuItem(title: "Enable Hotspot TTL (65)", action: #selector(handleToggle), keyEquivalent: "t")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let refreshItem = NSMenuItem(title: "Refresh Status", action: #selector(handleRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit HotspotTTL", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshStatus()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStatus()
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshStatus()
    }

    private func readStatusOutput() -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scriptPath)
        process.arguments = ["status"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return "Error reading status: \(error.localizedDescription)"
        }
    }

    private func refreshStatus() {
        let output = readStatusOutput()
        let lines = output
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.contains("run with sudo to inspect") }

        let ipv4Line = lines.first { $0.contains("net.inet.ip.ttl") } ?? ""
        isEnabled = ipv4Line.hasSuffix("= 65")

        updateButtonAppearance()

        if isBusy {
            headerItem.title = "Status: Updating…"
            toggleItem.isEnabled = false
        } else if isEnabled {
            headerItem.title = "Status: Active (TTL 65)"
            toggleItem.title = "Disable Hotspot TTL (64)"
            toggleItem.isEnabled = true
        } else {
            headerItem.title = "Status: Normal (TTL 64)"
            toggleItem.title = "Enable Hotspot TTL (65)"
            toggleItem.isEnabled = true
        }

        let summaryLines = lines.filter { !$0.contains("net.inet6.ip6.hlim") }
        let detailText = summaryLines.joined(separator: "\n")
        detailsItem.attributedTitle = NSAttributedString(
            string: detailText,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
    }

    private func updateButtonAppearance() {
        guard let button = statusItem.button else { return }
        if let image = NSImage(systemSymbolName: "personalhotspot", accessibilityDescription: "Hotspot TTL") {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: isEnabled ? .semibold : .regular)
            let configured = image.withSymbolConfiguration(config) ?? image
            configured.isTemplate = true
            button.image = configured
            button.imagePosition = .imageLeading
        }
        button.title = isEnabled ? " 65" : ""
        button.contentTintColor = nil
        button.toolTip = isEnabled ? "Hotspot TTL: Active (65)" : "Hotspot TTL: Normal (64)"
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @objc private func handleToggle() {
        guard !isBusy else { return }
        let action = isEnabled ? "off" : "on"
        isBusy = true
        refreshStatus()

        let quotedPath = shellQuote(scriptPath)
        let cmd = "\(quotedPath) \(action)"
        let escapedForAppleScript = cmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let appleScript = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"
            var errorDict: NSDictionary?
            NSAppleScript(source: appleScript)?.executeAndReturnError(&errorDict)

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isBusy = false
                self.refreshStatus()

                if let errorDict,
                   let errorNum = errorDict[NSAppleScript.errorNumber] as? Int,
                   errorNum != -128
                {
                    let msg = (errorDict[NSAppleScript.errorMessage] as? String) ?? "Unknown error"
                    let alert = NSAlert()
                    alert.messageText = "HotspotTTL Error"
                    alert.informativeText = msg
                    alert.alertStyle = .warning
                    alert.runModal()
                }
            }
        }
    }

    @objc private func handleRefresh() {
        refreshStatus()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
