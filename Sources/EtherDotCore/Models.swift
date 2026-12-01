import Foundation
import CoreGraphics

public enum ConnectionState: String, Equatable, Sendable {
    case connected = "Connected"
    case noAddress = "No IP address"
    case disconnected = "Not connected"
    case off = "Off"

    /// A link with a routable address is connected; a live link that only has
    /// self-assigned or link-local addresses is still waiting for one.
    public static func resolve(linkActive: Bool, addresses: [String]) -> ConnectionState {
        guard linkActive else { return .disconnected }
        return addresses.contains(where: IPAddress.isRoutable) ? .connected : .noAddress
    }
}

public enum IPAddress {
    public static func isIPv6(_ address: String) -> Bool { address.contains(":") }

    /// 255.255.255.0 -> 24. Nil for anything that is not a contiguous IPv4 mask.
    public static func prefixLength(mask: String) -> Int? {
        let parts = mask.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return nil }
        let value = parts.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let ones = value.nonzeroBitCount
        let expected: UInt32 = ones == 0 ? 0 : ~UInt32(0) << (32 - UInt32(ones))
        return value == expected ? ones : nil
    }

    public static func isRoutable(_ address: String) -> Bool {
        let lower = address.lowercased()
        if isIPv6(lower) {
            return !(lower.hasPrefix("fe80") || lower == "::1")
        }
        return !(lower.hasPrefix("169.254.") || lower.hasPrefix("127.") || lower == "0.0.0.0")
    }
}

/// Which glyph the menu bar shows. Same priority as macOS: wired beats wireless.
public enum MenuBarIconKind: Equatable, Sendable {
    case ethernet, wifi, offline

    public static func resolve(ethernetConnected: Bool, wifiConnected: Bool) -> MenuBarIconKind {
        if ethernetConnected { return .ethernet }
        if wifiConnected { return .wifi }
        return .offline
    }
}

public struct DetailRow: Equatable, Sendable {
    public let label: String
    public let value: String
    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

public struct ConnectionInfo: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case ethernet, wifi }

    public var id: String { interfaceName }
    public var kind: Kind
    /// What the user sees: the network service name for Ethernet, the SSID for Wi-Fi.
    public var name: String
    public var state: ConnectionState
    public var interfaceName: String
    public var hardwareName: String?
    public var addresses: [String]
    /// IPv4 subnet masks, in the same order as the IPv4 entries of `addresses`.
    public var subnetMasks: [String] = []
    public var router: String?
    public var dnsServers: [String] = []
    public var searchDomain: String?
    /// The link-layer address in use. On Wi-Fi this is usually the private (randomised) address.
    public var macAddress: String?
    /// The adapter's permanent address, when it differs from the one in use.
    public var hardwareMAC: String?
    public var mtu: Int?
    public var speed: String?
    public var duplex: String?
    public var isPrimary: Bool
    public var signal: Int?
    public var noise: Int?
    public var channel: String?
    public var phyMode: String?
    public var bssid: String?
    public var countryCode: String?
    public var security: String?
    public var transmitRate: Double?

    public init(kind: Kind, name: String, state: ConnectionState, interfaceName: String, hardwareName: String? = nil,
                addresses: [String] = [], router: String? = nil, macAddress: String? = nil, speed: String? = nil,
                isPrimary: Bool = false, signal: Int? = nil, channel: String? = nil, security: String? = nil,
                transmitRate: Double? = nil) {
        self.kind = kind; self.name = name; self.state = state; self.interfaceName = interfaceName
        self.hardwareName = hardwareName; self.addresses = addresses; self.router = router
        self.macAddress = macAddress; self.speed = speed; self.isPrimary = isPrimary
        self.signal = signal; self.channel = channel; self.security = security; self.transmitRate = transmitRate
    }

    public var isConnected: Bool { state == .connected }

    private var ipv4: [String] { addresses.filter { !IPAddress.isIPv6($0) } }
    private var ipv6: [String] { addresses.filter { IPAddress.isIPv6($0) && IPAddress.isRoutable($0) } }
    private var dnsIPv4: [String] { dnsServers.filter { !IPAddress.isIPv6($0) } }
    private var dnsIPv6: [String] { dnsServers.filter(IPAddress.isIPv6) }

    /// Whether the address in use is a private one (it differs from the hardware address).
    public var usesPrivateMAC: Bool {
        guard let macAddress, let hardwareMAC else { return false }
        return macAddress.lowercased() != hardwareMAC.lowercased()
    }

    /// Rows shown whenever the details popover opens.
    public var detailRows: [DetailRow] {
        var rows = [DetailRow("Status", state.rawValue)]
        if isPrimary { rows.append(DetailRow("Route", "Primary connection")) }
        if let hardwareName, hardwareName != name {
            rows.append(DetailRow("Adapter", hardwareName))
        }
        rows.append(DetailRow("Interface", interfaceName))
        for (index, address) in ipv4.enumerated() {
            let prefix = subnetMasks.indices.contains(index) ? IPAddress.prefixLength(mask: subnetMasks[index]) : nil
            rows.append(DetailRow("IPv4", prefix.map { "\(address)/\($0)" } ?? address))
        }
        if let router { rows.append(DetailRow("Router", router)) }
        // IPv4 resolvers are short and familiar; IPv6 resolvers go to the advanced section.
        let dns = dnsIPv4.isEmpty ? dnsServers : dnsIPv4
        if !dns.isEmpty { rows.append(DetailRow("DNS", dns.joined(separator: ", "))) }
        if let speed {
            rows.append(DetailRow("Speed", [speed, duplex].compactMap { $0 }.joined(separator: " · ")))
        }
        if let signal { rows.append(DetailRow("Signal", "\(signal) dBm")) }
        if let channel { rows.append(DetailRow("Channel", channel)) }
        if let security { rows.append(DetailRow("Security", security)) }
        if let transmitRate, transmitRate > 0 { rows.append(DetailRow("Tx rate", "\(Int(transmitRate)) Mbps")) }
        if let macAddress { rows.append(DetailRow("MAC", usesPrivateMAC ? "\(macAddress) (private)" : macAddress)) }
        return rows
    }

    /// Rows shown only when "Show advanced details" is on.
    public var advancedRows: [DetailRow] {
        var rows: [DetailRow] = []
        if let noise { rows.append(DetailRow("Noise", "\(noise) dBm")) }
        if let signal, let noise {
            let snr = signal - noise
            rows.append(DetailRow("SNR", "\(snr) dB · \(SignalQuality.describe(snr: snr))"))
        }
        if let phyMode { rows.append(DetailRow("PHY mode", phyMode)) }
        if let bssid { rows.append(DetailRow("BSSID", bssid)) }
        if let countryCode { rows.append(DetailRow("Country", countryCode)) }
        for address in ipv6 { rows.append(DetailRow("IPv6", address)) }
        if !dnsIPv4.isEmpty, !dnsIPv6.isEmpty { rows.append(DetailRow("DNS IPv6", dnsIPv6.joined(separator: ", "))) }
        if let searchDomain { rows.append(DetailRow("Search domain", searchDomain)) }
        if let mtu { rows.append(DetailRow("MTU", "\(mtu)")) }
        if usesPrivateMAC, let hardwareMAC { rows.append(DetailRow("Hardware MAC", hardwareMAC)) }
        return rows
    }
}

/// Plain-language rating of a Wi-Fi signal-to-noise ratio.
public enum SignalQuality {
    public static func describe(snr: Int) -> String {
        switch snr {
        case 40...: return "Excellent"
        case 25...: return "Good"
        case 15...: return "Fair"
        default: return "Poor"
        }
    }
}

/// Human-readable names for CoreWLAN's numeric Wi-Fi values.
public enum WiFiStandard {
    /// `CWPHYMode` raw value: 1 a, 2 b, 3 g, 4 n, 5 ac, 6 ax, 7 be.
    public static func phyMode(rawValue: Int, is6GHz: Bool) -> String? {
        switch rawValue {
        case 1: return "802.11a"
        case 2: return "802.11b"
        case 3: return "802.11g"
        case 4: return "802.11n (Wi-Fi 4)"
        case 5: return "802.11ac (Wi-Fi 5)"
        case 6: return is6GHz ? "802.11ax (Wi-Fi 6E)" : "802.11ax (Wi-Fi 6)"
        case 7: return "802.11be (Wi-Fi 7)"
        default: return nil
        }
    }

    /// `CWChannelWidth` raw value: 1 20 MHz, 2 40 MHz, 3 80 MHz, 4 160 MHz.
    public static func channelWidth(rawValue: Int) -> String? {
        switch rawValue {
        case 1: return "20 MHz"
        case 2: return "40 MHz"
        case 3: return "80 MHz"
        case 4: return "160 MHz"
        default: return nil
        }
    }

    /// "40 · 5 GHz · 80 MHz"
    public static func channel(number: Int, band: String?, width: String?) -> String {
        ([String(number)] + [band, width].compactMap { $0 }).joined(separator: " · ")
    }
}

public enum ConnectionLabel {
    public static let hiddenWiFiName = "Wi-Fi network"

    /// The network service name ("USB 10/100/1000 LAN"), never the bare connection type.
    public static func ethernet(serviceName: String?, hardwareName: String?, interfaceName: String) -> String {
        for candidate in [serviceName, hardwareName] {
            if let value = candidate?.trimmingCharacters(in: .whitespaces), !value.isEmpty, value.lowercased() != "ethernet" {
                return value
            }
        }
        return "Ethernet (\(interfaceName))"
    }

    public static func wifi(ssid: String?) -> String {
        if let ssid, !ssid.isEmpty { return ssid }
        return hiddenWiFiName
    }
}

public enum PopoverSide: Equatable, Sendable, CaseIterable {
    case left, right, below, above

    /// Picks the side of `anchor` with the most free screen space, preferring
    /// sides the popover actually fits on. Rects use AppKit's bottom-left origin.
    public static func best(anchor: CGRect, screen: CGRect, popover: CGSize) -> PopoverSide {
        let options: [(side: PopoverSide, room: CGFloat, needed: CGFloat)] = [
            (.left, anchor.minX - screen.minX, popover.width),
            (.right, screen.maxX - anchor.maxX, popover.width),
            (.below, anchor.minY - screen.minY, popover.height),
            (.above, screen.maxY - anchor.maxY, popover.height),
        ]
        let sorted = options.sorted { $0.room > $1.room }
        return (sorted.first { $0.room >= $0.needed } ?? sorted[0]).side
    }
}

public enum SignalStrength {
    /// Maps RSSI in dBm to 0...1 for the Wi-Fi bars.
    public static func level(rssi: Int) -> Double {
        switch rssi {
        case (-55)...: return 1
        case (-67)...: return 0.67
        case (-80)...: return 0.34
        default: return 0.1
        }
    }
}
