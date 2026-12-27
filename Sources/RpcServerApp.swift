import AVFoundation
import SwiftUI
import UIKit
import os

@main
struct RpcServerApp: App {
    init() {
        // Register MetalFX spatial upscaler (1.5x) before starting the Vulkan receiver.
        FXUpscaler.register()

        // Serve receiver logs over Ethernet on TCP 50059.
        let logThread = Thread { rpc_bridge_serve_log(50059) }
        logThread.start()

        // Serve raw TCP bandwidth probe over Ethernet on TCP 50058.
        let bwThread = Thread { _ = vkr_bw_serve("0.0.0.0", 50058) }
        bwThread.start()
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

// Briefly extends background execution so the receiver can notify the PC cleanly
// if the user switches away while a game/app is connected.
final class GPUBackgroundGrace {
    static let shared = GPUBackgroundGrace()
    private var task: UIBackgroundTaskIdentifier = .invalid
    private var timer: Timer?

    func enteredBackground() {
        guard task == .invalid, vkr_clients() != 0 else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "PocketGPU Ethernet stop") { [weak self] in
            self?.finish()
        }
        guard task != .invalid else { return }
        vkr_note("Entered background: notifying connected PC")
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            if vkr_clients() == 0 { self?.finish() }
        }
    }

    func finish() {
        timer?.invalidate()
        timer = nil
        if task != .invalid {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
    }
}

// Silent audio loop to prevent iPadOS from suspending the app when keepAlive is enabled.
final class Keeper {
    static let shared = Keeper()
    private var player: AVAudioPlayer?
    private var watching = false

    func start() {
        if player?.isPlaying == true { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
        if player == nil {
            player = try? AVAudioPlayer(data: Keeper.silentWav())
            player?.numberOfLoops = -1
            player?.volume = 0
        }
        player?.play()
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue {
                try? AVAudioSession.sharedInstance().setActive(true)
                self?.player?.play()
            }
        }
    }

    func stop() {
        player?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private static func silentWav() -> Data {
        let rate: UInt32 = 8000, samples = rate
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + samples * 2)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(samples * 2)
        d.append(Data(count: Int(samples * 2)))
        return d
    }
}

struct NetInterface: Hashable {
    let name: String
    let ip: String

    // On iPadOS, wired USB-C Ethernet adapters appear as en1/en2/en3... (en0 is Wi-Fi).
    var isEthernet: Bool {
        name.hasPrefix("en") && name != "en0"
    }

    var isLinkLocal: Bool {
        ip.hasPrefix("169.254.")
    }

    var kindLabel: String {
        if isEthernet {
            return isLinkLocal ? "Ethernet (Direct Link-Local)" : "Ethernet"
        }
        if name == "en0" { return "Wi-Fi" }
        if name.hasPrefix("bridge") { return "Bridge" }
        return name
    }

    var sortRank: Int {
        if isEthernet && !isLinkLocal { return 0 }
        if isEthernet { return 1 }
        if name == "en0" { return 2 }
        return 3
    }
}

func listEthernetAndLANAddresses() -> [NetInterface] {
    var out: [NetInterface] = []
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return out }
    defer { freeifaddrs(head) }

    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = p {
        let ifa = cur.pointee
        if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let name = String(cString: ifa.ifa_name)
                let ip = String(cString: host)
                // Ignore loopback, cellular (pdp_ip*), AWDL/LLW peer-to-peer, and VPN tunnels (utun*).
                let ignored = name == "lo0" || name.hasPrefix("pdp_ip") || name.hasPrefix("awdl") || name.hasPrefix("llw") || name.hasPrefix("utun")
                if !ignored && !ip.isEmpty {
                    out.append(NetInterface(name: name, ip: ip))
                }
            }
        }
        p = ifa.ifa_next
    }
    return out.sorted { lhs, rhs in
        if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
        return lhs.name < rhs.name
    }
}

func readBridge(_ f: (UnsafeMutablePointer<CChar>, Int32) -> Int32) -> String {
    var buf = [CChar](repeating: 0, count: 20000)
    buf.withUnsafeMutableBufferPointer { b in _ = f(b.baseAddress!, Int32(b.count)) }
    return String(cString: buf)
}

struct ContentView: View {
    @State private var interfaces = listEthernetAndLANAddresses()
    @AppStorage("port") private var port = "50060"
    @AppStorage("autoStart") private var autoStart = true
    @AppStorage("keepAlive") private var keepAlive = false
    @AppStorage("showFrames") private var showFrames = false
    @AppStorage("fullLandscape") private var fullLandscape = true
    @AppStorage("lang") private var lang = AppLang.en.rawValue

    @State private var vkStarted = false
    @State private var vkFailed = false
    @State private var thermalPaused = false
    @State private var log = ""
    @State private var availMB = 0
    @State private var copied = false

    @StateObject private var status = DeviceStatus()
    @StateObject private var preview = FramePreviewModel()
    @Environment(\.scenePhase) private var scenePhase

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var primaryInterface: NetInterface? {
        interfaces.first
    }

    private var pcCommand: String {
        let ip = primaryInterface?.ip ?? "<ipad-ip>"
        return "set IPHONE_VK=\(ip):\(port)"
    }

    var body: some View {
        TabView {
            homeTab
                .tabItem { Label(L("ホーム", "Home"), systemImage: "cpu") }
            settingsTab
                .tabItem { Label(L("設定", "Settings"), systemImage: "slider.horizontal.3") }
        }
        .tint(.blue)
        .onAppear {
            interfaces = listEthernetAndLANAddresses()
            preview.setOn(showFrames)
            if autoStart { startReceiver() }
        }
        .onChange(of: scenePhase) { _, phase in
            if thermalPaused {
                vkr_set_paused(2)
            } else {
                vkr_set_paused(phase == .active ? 0 : phase == .inactive ? 1 : 2)
            }
            if phase == .background { GPUBackgroundGrace.shared.enteredBackground() }
            if phase == .active { GPUBackgroundGrace.shared.finish() }
        }
        .onChange(of: showFrames) { _, on in
            preview.setOn(on)
        }
        .onChange(of: keepAlive) { _, on in
            if vkStarted { on ? Keeper.shared.start() : Keeper.shared.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: RunLoop.main)) { _ in
            handleThermalState(ProcessInfo.processInfo.thermalState)
        }
        .onReceive(tick) { _ in
            handleThermalState(ProcessInfo.processInfo.thermalState)
            vkr_set_guided(UIAccessibility.isGuidedAccessEnabled ? 1 : 0)
            interfaces = listEthernetAndLANAddresses()
            status.tick()
            log = readBridge { rpc_bridge_log($0, $1) }
            availMB = Int(os_proc_available_memory() / 1_048_576)
        }
    }

    private var homeTab: some View {
        NavigationStack {
            Form {
                Section { GPUCardView() }

                Section(L("Ethernet 接続", "Ethernet Connection")) {
                    if vkFailed {
                        Text("Vulkan receiver failed to start on port \(port). Check the log in Settings.")
                            .foregroundStyle(.red)
                    } else if vkStarted {
                        LabeledContent("Listening", value: "0.0.0.0:\(port)")
                    } else {
                        Button("Start GPU Receiver") { startReceiver() }
                    }

                    if let primary = primaryInterface {
                        LabeledContent(primary.kindLabel, value: "\(primary.ip):\(port)")
                            .font(.body.monospaced())
                        Button {
                            UIPasteboard.general.string = pcCommand
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                        } label: {
                            Label(copied ? "Copied!" : "Copy PC command: \(pcCommand)", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.footnote.monospaced())
                        }
                    } else {
                        Text("No Ethernet or LAN IPv4 address detected yet. Connect the USB-C Ethernet adapter between this iPad and your PC.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(L("状態", "Status")) {
                    if thermalPaused {
                        Text("Thermal protection active: GPU paused until iPad cools down.")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    LabeledContent("PC", value: status.connected ? "Connected" : "Waiting")
                    LabeledContent("Frame rate", value: String(format: "%.1f fps", status.fps))
                    LabeledContent("Temperature") {
                        HStack(spacing: 6) {
                            Circle().fill(status.thermalColor).frame(width: 8, height: 8)
                            Text(status.thermalText)
                        }
                    }
                    LabeledContent("Battery", value: status.batteryText)
                    LabeledContent("Available memory", value: "\(availMB) MB")
                    if status.lowPower {
                        Text("Low Power Mode is on. GPU performance may be reduced.").font(.footnote)
                    }
                }

                Section(L("画面プレビュー", "Output Preview")) {
                    Toggle("Show PC-rendered frames on iPad", isOn: $showFrames)
                    if showFrames {
                        Toggle("Full screen: lock to landscape", isOn: $fullLandscape)
                        FramePreviewView(model: preview, status: status)
                    }
                }
            }
            .navigationTitle("PocketGPU Ethernet")
        }
    }

    private var settingsTab: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("GPU RPC Port", text: $port)
                        .keyboardType(.numberPad)
                        .disabled(vkStarted)
                    Toggle("Start automatically on launch", isOn: $autoStart)
                    Toggle("Keep running in background", isOn: $keepAlive)
                    Text("Bandwidth probe: TCP 50058  |  Logs: TCP 50059")
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }

                Section("Detected Interfaces") {
                    if interfaces.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    } else {
                        ForEach(interfaces, id: \.self) { iface in
                            LabeledContent("\(iface.name) (\(iface.kindLabel))", value: iface.ip)
                                .font(.footnote.monospaced())
                        }
                    }
                }

                Section("Language") {
                    Picker("Language", selection: $lang) {
                        ForEach(AppLang.allCases) { l in Text(l.label).tag(l.rawValue) }
                    }
                }

                Section("Diagnostics Log") {
                    ShareLink(item: diagnosticsText(status: status, log: log)) {
                        Label("Share log", systemImage: "square.and.arrow.up")
                    }
                    Text(log.isEmpty ? "No log entries yet." : log)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func startReceiver() {
        guard !vkStarted, let p = Int32(port), p > 0 && p < 65536 else { return }
        vkStarted = true
        UIApplication.shared.isIdleTimerDisabled = true
        if keepAlive { Keeper.shared.start() }

        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            caches.path.withCString { vkr_set_pcache_dir($0) }
        }

        let serverThread = Thread {
            _ = vkr_serve("0.0.0.0", p)
            DispatchQueue.main.async { vkFailed = true }
        }
        serverThread.stackSize = 8 << 20
        serverThread.qualityOfService = .userInitiated
        serverThread.start()
    }

    private func handleThermalState(_ state: ProcessInfo.ThermalState) {
        vkr_set_thermal(Int32(state.rawValue))
        if state == .critical && !thermalPaused {
            thermalPaused = true
            vkr_set_paused(2)
            vkr_note("Thermal Guard: critical temperature reached, pausing GPU work")
        } else if thermalPaused && (state == .nominal || state == .fair) {
            thermalPaused = false
            if scenePhase == .active {
                vkr_set_paused(0)
                vkr_note("Thermal Guard: cooled down, resuming GPU work")
            }
        }
    }
}
