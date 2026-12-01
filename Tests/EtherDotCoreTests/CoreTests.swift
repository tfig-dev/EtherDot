import Testing
import CoreGraphics
@testable import EtherDotCore

@Suite struct ConnectionStateTests {
    @Test func LinkDownIsDisconnected() {
        #expect(ConnectionState.resolve(linkActive: false, addresses: ["192.168.1.10"]) == .disconnected)
    }

    @Test func LinkWithRoutableAddressIsConnected() {
        #expect(ConnectionState.resolve(linkActive: true, addresses: ["fe80::1", "192.168.1.10"]) == .connected)
        #expect(ConnectionState.resolve(linkActive: true, addresses: ["2001:db8::5"]) == .connected)
    }

    @Test func LinkWithOnlySelfAssignedAddressHasNoAddress() {
        #expect(ConnectionState.resolve(linkActive: true, addresses: ["169.254.10.2", "fe80::1"]) == .noAddress)
        #expect(ConnectionState.resolve(linkActive: true, addresses: []) == .noAddress)
    }
}

@Suite struct MenuBarIconTests {
    @Test func EthernetAlwaysWinsOverWiFi() {
        #expect(MenuBarIconKind.resolve(ethernetConnected: true, wifiConnected: true) == .ethernet)
        #expect(MenuBarIconKind.resolve(ethernetConnected: true, wifiConnected: false) == .ethernet)
    }

    @Test func WiFiOnlyShowsWiFi() {
        #expect(MenuBarIconKind.resolve(ethernetConnected: false, wifiConnected: true) == .wifi)
    }

    @Test func NothingConnectedIsOffline() {
        #expect(MenuBarIconKind.resolve(ethernetConnected: false, wifiConnected: false) == .offline)
    }
}

@Suite struct ConnectionLabelTests {
    @Test func EthernetUsesServiceName() {
        #expect(ConnectionLabel.ethernet(serviceName: "USB 10/100/1000 LAN", hardwareName: "Ethernet", interfaceName: "en7") == "USB 10/100/1000 LAN")
    }

    @Test func EthernetNeverShowsBareType() {
        #expect(ConnectionLabel.ethernet(serviceName: "Ethernet", hardwareName: "Thunderbolt Ethernet Slot 1", interfaceName: "en5") == "Thunderbolt Ethernet Slot 1")
        #expect(ConnectionLabel.ethernet(serviceName: "Ethernet", hardwareName: nil, interfaceName: "en5") == "Ethernet (en5)")
        #expect(ConnectionLabel.ethernet(serviceName: " ", hardwareName: nil, interfaceName: "en5") == "Ethernet (en5)")
    }

    @Test func WiFiUsesSSID() {
        #expect(ConnectionLabel.wifi(ssid: "FIGUEIREDO") == "FIGUEIREDO")
        #expect(ConnectionLabel.wifi(ssid: nil) != "Wi-Fi")
        #expect(ConnectionLabel.wifi(ssid: "") != "Wi-Fi")
    }
}

@Suite struct PopoverSideTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let popover = CGSize(width: 260, height: 220)

    @Test func MenuNearRightEdgeOpensLeft() {
        let menu = CGRect(x: 1100, y: 500, width: 300, height: 370)
        #expect(PopoverSide.best(anchor: menu, screen: screen, popover: popover) == .left)
    }

    @Test func MenuNearLeftEdgeOpensRight() {
        let menu = CGRect(x: 20, y: 500, width: 300, height: 370)
        #expect(PopoverSide.best(anchor: menu, screen: screen, popover: popover) == .right)
    }

    @Test func NarrowScreenFallsBackToBelow() {
        let narrow = CGRect(x: 0, y: 0, width: 420, height: 900)
        let menu = CGRect(x: 60, y: 560, width: 300, height: 310)
        #expect(PopoverSide.best(anchor: menu, screen: narrow, popover: popover) == .below)
    }

    @Test func PrefersSideThatFitsOverRoomierSideThatDoesNot() {
        let tiny = CGRect(x: 0, y: 0, width: 800, height: 300)
        let menu = CGRect(x: 280, y: 100, width: 300, height: 180)
        // Below has only 100 pt and above 20 pt; left (280) is the roomiest side that fits 260.
        #expect(PopoverSide.best(anchor: menu, screen: tiny, popover: popover) == .left)
    }
}

@Suite struct DetailRowTests {
    @Test func DetailRowsListAddressesAndHideLinkLocalIPv6() {
        let info = ConnectionInfo(kind: .ethernet, name: "USB 10/100/1000 LAN", state: .connected, interfaceName: "en7",
                                  addresses: ["192.168.1.20", "fe80::1c2f", "2001:db8::20"], router: "192.168.1.1",
                                  speed: "1000baseT", isPrimary: true)
        let rows = info.detailRows
        #expect(rows.first == DetailRow("Status", "Connected"))
        #expect(rows.contains(DetailRow("IPv4", "192.168.1.20")))
        // Since 1.2 global IPv6 addresses are listed in the advanced rows; link-local ones never.
        #expect(info.advancedRows.contains(DetailRow("IPv6", "2001:db8::20")))
        #expect(!rows.contains { $0.label == "IPv6" })
        #expect(!(rows + info.advancedRows).contains { $0.value == "fe80::1c2f" })
        #expect(rows.contains(DetailRow("Router", "192.168.1.1")))
        #expect(rows.contains(DetailRow("Route", "Primary connection")))
    }

    @Test func SignalLevelIsMonotonic() {
        #expect(SignalStrength.level(rssi: -50) > SignalStrength.level(rssi: -70))
        #expect(SignalStrength.level(rssi: -70) > SignalStrength.level(rssi: -90))
    }
}

@Suite struct AdvancedDetailTests {
    func wifi() -> ConnectionInfo {
        var info = ConnectionInfo(kind: .wifi, name: "Home", state: .connected, interfaceName: "en0",
                                  addresses: ["192.168.1.135", "fe80::1", "2a12:26c0::5"], router: "192.168.1.1",
                                  macAddress: "46:ac:11:9c:60:f5", signal: -61, channel: "40 · 5 GHz · 80 MHz",
                                  security: "WPA2 Personal", transmitRate: 720)
        info.subnetMasks = ["255.255.255.0"]
        info.dnsServers = ["1.1.1.1", "8.8.8.8", "2a12:26c0:0:1::1"]
        info.searchDomain = "home"
        info.noise = -90
        info.phyMode = "802.11ax (Wi-Fi 6)"
        info.bssid = "c4:9a:31:09:8a:92"
        info.countryCode = "PT"
        info.mtu = 1500
        info.hardwareMAC = "a0:78:17:78:8e:4c"
        return info
    }

    @Test func prefixLengthFromMask() {
        #expect(IPAddress.prefixLength(mask: "255.255.255.0") == 24)
        #expect(IPAddress.prefixLength(mask: "255.255.252.0") == 22)
        #expect(IPAddress.prefixLength(mask: "255.255.255.255") == 32)
        #expect(IPAddress.prefixLength(mask: "0.0.0.0") == 0)
        #expect(IPAddress.prefixLength(mask: "255.0.255.0") == nil)
        #expect(IPAddress.prefixLength(mask: "garbage") == nil)
    }

    @Test func basicRowsShowPrefixDnsAndPrivateMAC() {
        let rows = wifi().detailRows
        #expect(rows.contains(DetailRow("IPv4", "192.168.1.135/24")))
        #expect(rows.contains(DetailRow("DNS", "1.1.1.1, 8.8.8.8")))
        #expect(rows.contains(DetailRow("MAC", "46:ac:11:9c:60:f5 (private)")))
        #expect(!rows.contains { $0.label == "Subnet" || $0.label == "Noise" || $0.label == "IPv6" })
    }

    @Test func advancedRowsHoldTheTechnicalValues() {
        let rows = wifi().advancedRows
        #expect(rows.contains(DetailRow("Noise", "-90 dBm")))
        #expect(rows.contains(DetailRow("SNR", "29 dB · Good")))
        #expect(rows.contains(DetailRow("PHY mode", "802.11ax (Wi-Fi 6)")))
        #expect(rows.contains(DetailRow("BSSID", "c4:9a:31:09:8a:92")))
        #expect(rows.contains(DetailRow("Country", "PT")))
        #expect(rows.contains(DetailRow("IPv6", "2a12:26c0::5")))
        #expect(rows.contains(DetailRow("DNS IPv6", "2a12:26c0:0:1::1")))
        #expect(rows.contains(DetailRow("MTU", "1500")))
        #expect(rows.contains(DetailRow("Hardware MAC", "a0:78:17:78:8e:4c")))
        #expect(!rows.contains { $0.value == "fe80::1" })
    }

    @Test func sameMACIsNotPrivate() {
        var info = wifi()
        info.hardwareMAC = "46:AC:11:9C:60:F5"
        #expect(!info.usesPrivateMAC)
        #expect(info.detailRows.contains(DetailRow("MAC", "46:ac:11:9c:60:f5")))
        #expect(!info.advancedRows.contains { $0.label == "Hardware MAC" })
    }

    @Test func ethernetSpeedIncludesDuplex() {
        var info = ConnectionInfo(kind: .ethernet, name: "USB 10/100/1000 LAN", state: .connected, interfaceName: "en7",
                                  speed: "1000baseT")
        info.duplex = "full duplex"
        #expect(info.detailRows.contains(DetailRow("Speed", "1000baseT · full duplex")))
        #expect(info.advancedRows.isEmpty)
    }

    @Test func wifiStandardNames() {
        #expect(WiFiStandard.phyMode(rawValue: 6, is6GHz: false) == "802.11ax (Wi-Fi 6)")
        #expect(WiFiStandard.phyMode(rawValue: 6, is6GHz: true) == "802.11ax (Wi-Fi 6E)")
        #expect(WiFiStandard.phyMode(rawValue: 0, is6GHz: false) == nil)
        #expect(WiFiStandard.channelWidth(rawValue: 3) == "80 MHz")
        #expect(WiFiStandard.channel(number: 40, band: "5 GHz", width: "80 MHz") == "40 · 5 GHz · 80 MHz")
        #expect(WiFiStandard.channel(number: 6, band: nil, width: nil) == "6")
    }

    @Test func snrQuality() {
        #expect(SignalQuality.describe(snr: 45) == "Excellent")
        #expect(SignalQuality.describe(snr: 29) == "Good")
        #expect(SignalQuality.describe(snr: 18) == "Fair")
        #expect(SignalQuality.describe(snr: 8) == "Poor")
    }
}
