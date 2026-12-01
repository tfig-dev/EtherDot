import AppKit
import Combine
import Network
import SystemConfiguration
import CoreWLAN
import Darwin
import EtherDotCore

/// Watches the Mac's Ethernet services and Wi-Fi interface.
@MainActor
final class NetworkMonitor: ObservableObject {
    /// Ethernet services whose link is up, connected ones first.
    @Published private(set) var ethernet: [ConnectionInfo] = []
    /// The Wi-Fi interface, or nil when the Mac has none.
    @Published private(set) var wifi: ConnectionInfo?
    @Published private(set) var wifiPowerOn = false

    var activeEthernet: ConnectionInfo? { ethernet.first { $0.isConnected } }
    var wifiConnected: Bool { wifi?.isConnected == true }

    var iconKind: MenuBarIconKind {
        .resolve(ethernetConnected: activeEthernet != nil, wifiConnected: wifiConnected)
    }

    /// Name of the connection the menu bar icon represents.
    var activeName: String? {
        switch iconKind {
        case .ethernet: return activeEthernet?.name
        case .wifi: return wifi?.name
        case .offline: return nil
        }
    }

    func connection(id: String) -> ConnectionInfo? {
        if wifi?.id == id { return wifi }
        return ethernet.first { $0.id == id }
    }

    private let pathMonitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "EtherDot.NetworkMonitor")
    private var store: SCDynamicStore?
    private var wifiEvents: WiFiEventObserver?
    private var services: [CachedService]?
    private var refreshScheduled = false
    private var liveTimer: Timer?

    /// What rarely changes about a network service. Enumerating services reads the
    /// preferences and the IOKit registry (about 5 ms of CPU), so it is cached and
    /// only rebuilt when the configuration itself changes.
    private struct CachedService {
        let isWiFi: Bool
        let device: String
        let serviceID: String?
        let serviceName: String?
        let hardwareName: String?
        let macAddress: String?
        let interface: SCNetworkInterface
    }

    /// Demo mode shows fixed sample data; it is only used to render the README screenshots.
    private let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
        if demo {
            loadDemoData()
            return
        }
        startStoreNotifications()
        wifiEvents = WiFiEventObserver { [weak self] in
            Task { @MainActor [weak self] in self?.scheduleRefresh() }
        }
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleRefresh() }
        }
        pathMonitor.start(queue: queue)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.services = nil
                self?.scheduleRefresh()
            }
        }
        // Safety net in case a notification is ever missed: one cheap refresh a minute
        // (cached services, about half a millisecond of CPU).
        let safety = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        safety.tolerance = 15
        RunLoop.main.add(safety, forMode: .common)
        refresh()
    }

    // MARK: Change notifications (no polling)

    /// configd pushes a message whenever a link, an address, the primary route or the
    /// service configuration changes. Between changes the app does not wake up at all.
    private func startStoreNotifications() {
        var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                            retain: nil, release: nil, copyDescription: nil)
        let callback: SCDynamicStoreCallBack = { _, changedKeys, info in
            guard let info else { return }
            let monitor = Unmanaged<NetworkMonitor>.fromOpaque(info).takeUnretainedValue()
            let keys = changedKeys as? [String] ?? []
            MainActor.assumeIsolated { monitor.storeChanged(keys) }
        }
        store = SCDynamicStoreCreate(nil, "EtherDot" as CFString, callback, &context)
        guard let store else { return }
        let keys = [
            "State:/Network/Global/IPv4", "State:/Network/Global/IPv6",
            "State:/Network/Interface", "Setup:/Network/Global/IPv4",
        ]
        let patterns = [
            "State:/Network/Interface/[^/]+/Link", "State:/Network/Interface/[^/]+/IPv4",
            "State:/Network/Interface/[^/]+/IPv6", "State:/Network/Service/[^/]+/IPv4",
            "State:/Network/Service/[^/]+/DNS",
            "Setup:/Network/Service/[^/]+", "Setup:/Network/Service/[^/]+/Interface",
        ]
        SCDynamicStoreSetNotificationKeys(store, keys as CFArray, patterns as CFArray)
        SCDynamicStoreSetDispatchQueue(store, DispatchQueue.main)
    }

    private func storeChanged(_ keys: [String]) {
        // Adapters added or removed, services renamed or reordered: rebuild the cache.
        if keys.contains(where: { $0.hasPrefix("Setup:") || $0 == "State:/Network/Interface" }) {
            services = nil
        }
        scheduleRefresh()
    }

    /// Coalesces bursts of notifications (plugging a cable fires several) into one refresh.
    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    /// Signal strength and transmit rate have no change notification, so they are
    /// only polled while the menu is open.
    func setLiveUpdates(_ on: Bool) {
        liveTimer?.invalidate()
        liveTimer = nil
        guard on, !demo else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        liveTimer = timer
    }

    private func loadServices() -> [CachedService] {
        if let services { return services }
        var loaded: [CachedService] = []
        for service in Self.currentServices() where SCNetworkServiceGetEnabled(service) {
            guard let interface = SCNetworkServiceGetInterface(service),
                  let type = SCNetworkInterfaceGetInterfaceType(interface),
                  let device = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            let isWiFi = type == kSCNetworkInterfaceTypeIEEE80211
            guard isWiFi || type == kSCNetworkInterfaceTypeEthernet else { continue }
            loaded.append(CachedService(
                isWiFi: isWiFi,
                device: device,
                serviceID: SCNetworkServiceGetServiceID(service) as String?,
                serviceName: SCNetworkServiceGetName(service) as String?,
                hardwareName: SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?,
                macAddress: SCNetworkInterfaceGetHardwareAddressString(interface) as String?,
                interface: interface
            ))
        }
        services = loaded
        return loaded
    }

    #if DEBUG
    private func loadDemoData() {
        var wired = ConnectionInfo(kind: .ethernet, name: "USB 10/100/1000 LAN", state: .connected, interfaceName: "en7",
                                   addresses: ["192.168.1.24", "2001:db8:1f:7d00:1c2a:46cf:88c4:8afa"], router: "192.168.1.1",
                                   macAddress: "00:e0:4c:68:01:2a", speed: "1000baseT", isPrimary: true)
        wired.duplex = "full duplex"
        wired.subnetMasks = ["255.255.255.0"]
        wired.dnsServers = ["1.1.1.1", "8.8.8.8", "2606:4700:4700::1111"]
        wired.searchDomain = "home"
        wired.mtu = 1500
        wired.hardwareMAC = "00:e0:4c:68:01:2a"
        ethernet = [wired]
        var wireless = ConnectionInfo(kind: .wifi, name: "Home Network", state: .connected, interfaceName: "en0", hardwareName: "Wi-Fi",
                                      addresses: ["192.168.1.87"], router: "192.168.1.1", macAddress: "4a:1c:93:7e:20:5b",
                                      signal: -52, channel: "44 · 5 GHz · 80 MHz", security: "WPA3 Personal", transmitRate: 866)
        wireless.subnetMasks = ["255.255.255.0"]
        wireless.dnsServers = ["1.1.1.1", "8.8.8.8"]
        wireless.searchDomain = "home"
        wireless.noise = -91
        wireless.phyMode = "802.11ax (Wi-Fi 6)"
        wireless.bssid = "c4:9a:31:00:00:01"
        wireless.countryCode = "PT"
        wireless.mtu = 1500
        wireless.hardwareMAC = "a0:78:17:00:00:01"
        wifi = wireless
        wifiPowerOn = true
    }
    #else
    private func loadDemoData() {}
    #endif

    /// Set ETHERDOT_TRACE=1 to log every refresh; scripts/perf.sh uses it to count them.
    private static let trace = ProcessInfo.processInfo.environment["ETHERDOT_TRACE"] != nil
    private var refreshCount = 0

    func refresh() {
        guard !demo else { return }
        if Self.trace {
            refreshCount += 1
            FileHandle.standardError.write("refresh \(refreshCount) servicesCached=\(services != nil)\n".data(using: .utf8)!)
        }
        let snapshot = Self.interfaceSnapshot()
        let addresses = snapshot.addresses
        let primary = (storeValue("State:/Network/Global/IPv4")?["PrimaryInterface"] as? String)
            ?? (storeValue("State:/Network/Global/IPv6")?["PrimaryInterface"] as? String)

        var wired: [ConnectionInfo] = []
        let cached = loadServices()
        let wifiService = cached.first { $0.isWiFi }

        for service in cached where !service.isWiFi {
            let device = service.device
            let linkActive = storeValue("State:/Network/Interface/\(device)/Link")?["Active"] as? Bool ?? false
            guard linkActive else { continue }
            let own = addresses[device] ?? []
            let media = Self.media(service.interface)
            var info = ConnectionInfo(
                kind: .ethernet,
                name: ConnectionLabel.ethernet(serviceName: service.serviceName, hardwareName: service.hardwareName, interfaceName: device),
                state: .resolve(linkActive: true, addresses: own),
                interfaceName: device,
                hardwareName: service.hardwareName,
                addresses: own,
                macAddress: snapshot.links[device]?.mac ?? service.macAddress,
                speed: media.subtype,
                isPrimary: device == primary
            )
            info.duplex = media.duplex
            fillServiceDetails(&info, serviceID: service.serviceID, hardwareMAC: service.macAddress, link: snapshot.links[device])
            wired.append(info)
        }
        wired.sort { ($0.isPrimary ? 0 : 1, $0.isConnected ? 0 : 1, $0.interfaceName) < ($1.isPrimary ? 0 : 1, $1.isConnected ? 0 : 1, $1.interfaceName) }

        var wireless: ConnectionInfo?
        var power = false
        if let client = CWWiFiClient.shared().interface(), let device = client.interfaceName {
            power = client.powerOn()
            let own = addresses[device] ?? []
            let linkActive = storeValue("State:/Network/Interface/\(device)/Link")?["Active"] as? Bool ?? false
            let state: ConnectionState = power ? .resolve(linkActive: linkActive, addresses: own) : .off
            let associated = state != .off && state != .disconnected
            let hardwareMAC = wifiService?.macAddress ?? client.hardwareAddress()
            var info = ConnectionInfo(
                kind: .wifi,
                name: ConnectionLabel.wifi(ssid: client.ssid()),
                state: state,
                interfaceName: device,
                hardwareName: wifiService?.serviceName,
                addresses: associated ? own : [],
                macAddress: snapshot.links[device]?.mac ?? hardwareMAC,
                isPrimary: device == primary
            )
            if associated {
                let channel = client.wlanChannel()
                info.signal = client.rssiValue()
                info.noise = client.noiseMeasurement()
                info.channel = Self.describe(channel)
                info.phyMode = WiFiStandard.phyMode(rawValue: client.activePHYMode().rawValue,
                                                    is6GHz: channel?.channelBand == .band6GHz)
                info.security = Self.describe(client.security())
                info.transmitRate = client.transmitRate()
                info.bssid = client.bssid()          // needs Location permission
                info.countryCode = client.countryCode()
                fillServiceDetails(&info, serviceID: wifiService?.serviceID, hardwareMAC: hardwareMAC, link: snapshot.links[device])
            } else {
                info.hardwareMAC = hardwareMAC
            }
            wireless = info
        }

        if ethernet != wired { ethernet = wired }
        if wifi != wireless { wifi = wireless }
        if wifiPowerOn != power { wifiPowerOn = power }
    }

    private func storeValue(_ key: String) -> [String: Any]? {
        SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any]
    }

    /// Router, subnet, DNS, MTU and the hardware MAC, shared by Ethernet and Wi-Fi.
    private func fillServiceDetails(_ info: inout ConnectionInfo, serviceID: String?, hardwareMAC: String?, link: LinkInfo?) {
        info.hardwareMAC = hardwareMAC
        info.mtu = link?.mtu
        guard let serviceID else { return }
        let ipv4 = storeValue("State:/Network/Service/\(serviceID)/IPv4")
        info.router = ipv4?["Router"] as? String
        info.subnetMasks = ipv4?["SubnetMasks"] as? [String] ?? []
        let dns = storeValue("State:/Network/Service/\(serviceID)/DNS")
        info.dnsServers = dns?["ServerAddresses"] as? [String] ?? []
        info.searchDomain = dns?["DomainName"] as? String
    }

    private static func currentServices() -> [SCNetworkService] {
        guard let preferences = SCPreferencesCreate(nil, "EtherDot" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(preferences),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService] else { return [] }
        return services
    }

    /// The negotiated media, e.g. "1000baseT", and its duplex mode.
    private static func media(_ interface: SCNetworkInterface) -> (subtype: String?, duplex: String?) {
        var current: Unmanaged<CFDictionary>?
        var active: Unmanaged<CFDictionary>?
        guard SCNetworkInterfaceCopyMediaOptions(interface, &current, &active, nil, false) else { return (nil, nil) }
        let currentOptions = current?.takeRetainedValue() as? [String: Any]
        let activeOptions = active?.takeRetainedValue() as? [String: Any]
        let key = kSCPropNetEthernetMediaSubType as String
        let subtype = (activeOptions?[key] as? String) ?? (currentOptions?[key] as? String)
        let options = (activeOptions?[kSCPropNetEthernetMediaOptions as String] as? [String]) ?? []
        let duplex = options.contains("full-duplex") ? "full duplex" : options.contains("half-duplex") ? "half duplex" : nil
        return (subtype == "autoselect" || subtype == "none" ? nil : subtype, duplex)
    }

    private static func describe(_ channel: CWChannel?) -> String? {
        guard let channel else { return nil }
        let band: String
        switch channel.channelBand {
        case .band2GHz: band = "2.4 GHz"
        case .band5GHz: band = "5 GHz"
        case .band6GHz: band = "6 GHz"
        default: band = ""
        }
        return WiFiStandard.channel(number: channel.channelNumber, band: band.isEmpty ? nil : band,
                                    width: WiFiStandard.channelWidth(rawValue: channel.channelWidth.rawValue))
    }

    static func describe(_ security: CWSecurity) -> String? {
        switch security {
        case .none: return "None"
        case .WEP: return "WEP"
        case .wpaPersonal, .wpaPersonalMixed: return "WPA Personal"
        case .wpa2Personal: return "WPA2 Personal"
        case .personal: return "WPA/WPA2 Personal"
        case .wpa3Personal: return "WPA3 Personal"
        case .wpa3Transition: return "WPA2/WPA3 Personal"
        case .dynamicWEP, .wpaEnterprise, .wpaEnterpriseMixed, .wpa2Enterprise, .enterprise, .wpa3Enterprise: return "Enterprise"
        case .OWE, .oweTransition: return "Enhanced Open"
        default: return nil
        }
    }

    struct LinkInfo: Equatable {
        let mac: String?
        let mtu: Int
    }

    /// IP addresses plus the link-layer address in use and the MTU of every interface,
    /// from a single getifaddrs system call.
    static func interfaceSnapshot() -> (addresses: [String: [String]], links: [String: LinkInfo]) {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return ([:], [:]) }
        defer { freeifaddrs(first) }
        var addresses: [String: [String]] = [:]
        var links: [String: LinkInfo] = [:]
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            let family = address.pointee.sa_family

            if family == UInt8(AF_LINK) {
                let mtu = entry.pointee.ifa_data.map { Int($0.assumingMemoryBound(to: if_data.self).pointee.ifi_mtu) } ?? 0
                links[name] = LinkInfo(mac: linkLayerAddress(address), mtu: mtu)
                continue
            }
            guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            // Drop the "%en0" scope suffix from link-local IPv6 addresses.
            let text = String(cString: host).split(separator: "%").first.map(String.init) ?? ""
            addresses[name, default: []].append(text)
        }
        return (addresses.mapValues { Array(Set($0)).sorted() }, links)
    }

    /// Formats the 6-byte address inside a sockaddr_dl as aa:bb:cc:dd:ee:ff.
    private static func linkLayerAddress(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        UnsafeRawPointer(address).withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { link in
            let nameLength = Int(link.pointee.sdl_nlen)
            guard link.pointee.sdl_alen == 6,
                  let offset = MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data) else { return nil }
            let bytes = UnsafeRawPointer(link).advanced(by: offset + nameLength).assumingMemoryBound(to: UInt8.self)
            let mac = (0..<6).map { String(format: "%02x", bytes[$0]) }.joined(separator: ":")
            return mac == "00:00:00:00:00:00" ? nil : mac
        }
    }
}

/// Forwards CoreWLAN change events (network joined or left, radio switched on or off).
final class WiFiEventObserver: NSObject, CWEventDelegate {
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()
        let client = CWWiFiClient.shared()
        client.delegate = self
        for event in [CWEventType.ssidDidChange, .powerDidChange, .linkDidChange] {
            try? client.startMonitoringEvent(with: event)
        }
    }

    func ssidDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
    func linkDidChangeForWiFiInterface(withName interfaceName: String) { onChange() }
}
