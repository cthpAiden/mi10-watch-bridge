import SwiftUI

@main
struct AWBridgeWatchApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.ble)
                .environmentObject(model.session)
                .environmentObject(model.map)
                .environmentObject(model.gps)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var page = 0

    var body: some View {
        ZStack {
            TabView(selection: $page) {
                MapPage().tag(0)
                NavView().tag(1)
                NotifView().tag(2)
                StatusView().tag(3)
            }
            .tabViewStyle(.page)
            // The newest notification covers whatever page is open, the way a
            // system notification covers the app.
            if let card = model.card {
                NotifCard(item: card)
                    .transition(.move(edge: .top))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.card)
        .onChange(of: scenePhase) { phase in
            model.setActive(phase == .active)
        }
        .onChange(of: page) { value in
            model.setMapSelected(value == 0)
        }
    }
}

/// A notification from the phone, full screen. Tap "Close" to go back to the
/// page underneath; it also closes by itself after a while.
struct NotifCard: View {
    let item: NotifItem
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: item.isCall ? "phone.fill" : "bell.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(item.app)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundColor(item.isCall ? .green : .orange)
                if !item.title.isEmpty {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(3)
                }
                if !item.text.isEmpty {
                    Text(item.text)
                        .font(.body)
                        .lineLimit(14)
                }
                Button("Close") {
                    model.closeCard()
                }
                .padding(.top, 4)
                // The test card is not a notification of the phone: nothing to remove there.
                if item.id != "test" {
                    Button("Remove on the phone too") {
                        model.dismiss(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

/// Page 2: the next turn, large, and the turns that follow it.
struct NavView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var ble: BLEManager

    var body: some View {
        if let nav = model.nav {
            if nav.later.isEmpty {
                single(nav)
            } else {
                list(nav)
            }
        } else {
            idle
        }
    }

    /// Only the next turn is known (Google Maps tells no more): shown as large as it fits.
    private func single(_ nav: NavState) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if let icon = model.icon {
                    Image(uiImage: icon)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 52, height: 52)
                        .foregroundColor(.green)
                }
                Text(nav.distance)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Text(nav.instruction)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
            if !nav.eta.isEmpty {
                Text(nav.eta)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .padding(.horizontal, 4)
    }

    /// The next turn on top, then the ones after it, each with its distance from here.
    private func list(_ nav: NavState) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let icon = model.icon {
                    Image(uiImage: icon)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .foregroundColor(.green)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(nav.distance)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(nav.instruction)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                }
            }
            ForEach(Array(nav.later.enumerated()), id: \.offset) { _, step in
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: step.symbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.green)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(step.distance)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(step.instruction)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            if !nav.eta.isEmpty {
                Text(nav.eta)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    private var idle: some View {
        VStack(spacing: 6) {
            Image(systemName: ble.connected ? "location.fill" : "antenna.radiowaves.left.and.right")
                .font(.title2)
                .foregroundColor(ble.connected ? .green : .orange)
            Text(ble.connected ? "No directions yet" : ble.status)
                .font(.footnote)
                .multilineTextAlignment(.center)
            if ble.connected {
                Text("Press Start in Google Maps, or share a place to AW Bridge to see the next 3 turns")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Page 3: the phone's notifications. Swipe one away to dismiss it on the phone too.
struct NotifView: View {
    @EnvironmentObject var model: AppModel

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        if model.notifs.isEmpty {
            Text("No notifications")
                .font(.footnote)
                .foregroundColor(.secondary)
        } else {
            List {
                ForEach(model.notifs) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.app)
                                .font(.caption2)
                                .foregroundColor(item.isCall ? .green : .orange)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let time = item.time {
                                Text(NotifView.clock.string(from: time))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        if !item.title.isEmpty {
                            Text(item.title)
                                .font(.headline)
                                .lineLimit(2)
                        }
                        if !item.text.isEmpty {
                            Text(item.text)
                                .font(.footnote)
                                .lineLimit(12)
                        }
                    }
                }
                .onDelete { offsets in
                    // Look the rows up first: dismissing one shifts the others.
                    let items = offsets.compactMap { $0 < model.notifs.count ? model.notifs[$0] : nil }
                    for item in items {
                        model.dismiss(item)
                    }
                }
                Button("Clear all (on the phone too)") {
                    model.dismissAll()
                }
            }
        }
    }
}

/// Using the watch without the phone: the saved map, the watch's own GPS
/// and the way back along the road travelled.
struct OfflineSection: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var map: MapStore
    @EnvironmentObject var gps: WatchGPS
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Without the phone")
                .font(.headline)
            Text("Offline map: \(map.keptCount) tiles, \(megabytes(map.keptBytes))")
                .font(.caption2)
                .foregroundColor(.secondary)
            if map.downloadTotal > 0 {
                ProgressView(value: Double(map.downloadDone), total: Double(max(map.downloadTotal, 1)))
                Text(ble.connected
                     ? "Downloading \(map.downloadDone)/\(map.downloadTotal). Keep the app open and the watch near the phone."
                     : "Paused at \(map.downloadDone)/\(map.downloadTotal): waiting for the phone")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Button("Stop download") {
                    map.stopDownload()
                }
            } else {
                Button("Download map around here (5 km)") {
                    map.downloadAround()
                }
                .disabled(!ble.connected || map.fix == nil)
                if map.route.count > 1 {
                    Button("Download map along the route") {
                        map.downloadAlongRoute()
                    }
                    .disabled(!ble.connected)
                }
            }
            if !map.downloadNote.isEmpty {
                Text(map.downloadNote)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            if map.keptCount > 0 && map.downloadTotal == 0 {
                Button("Delete offline map") {
                    confirmClear = true
                }
                .foregroundColor(.red)
            }

            Text(gpsLine)
                .font(.caption2)
                .foregroundColor(gps.denied ? .orange : .secondary)
            Text("Travelled: \(MapPage.distance(map.trailMetres))")
                .font(.caption2)
                .foregroundColor(.secondary)
            if map.goingBack {
                Button("Stop way back") {
                    model.stopGoingBack()
                }
            } else if map.trail.count > 1 {
                Button("Way back to the start") {
                    model.startGoingBack()
                }
            }
            if map.trail.count > 1 && !map.goingBack {
                Button("Clear travelled trail") {
                    map.clearTrail()
                }
            }
        }
        .confirmationDialog("Delete the whole offline map?", isPresented: $confirmClear) {
            Button("Delete", role: .destructive) {
                map.clearOffline()
            }
        }
    }

    private var gpsLine: String {
        if gps.denied { return "Watch GPS is blocked: Settings > Privacy > Location Services > AW Bridge" }
        if map.usingWatchGPS { return "Using watch GPS" }
        if gps.running { return "Starting watch GPS" }
        return "GPS: from the phone (the watch uses its own when the link is lost)"
    }

    private func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }
}

/// Page 4: link state and controls.
struct StatusView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var session: SessionKeeper
    @EnvironmentObject var map: MapStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(ble.connected ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                    Text(ble.status)
                        .font(.footnote)
                }
                // Which build is installed: a watch app with an unchanged build
                // number is not replaced, so this shows whether an update landed.
                Text("Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Toggle("Dark map (saves battery)", isOn: $map.darkMap)
                OfflineSection()
                Toggle("Keep running in background", isOn: Binding(
                    get: { session.running },
                    set: { wanted in
                        model.setKeepAlive(wanted)
                    }
                ))
                if !session.note.isEmpty {
                    Text(session.note)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if model.alertsAllowed {
                    Text("Notifications: allowed on the watch face")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    Text("Notifications are OFF for AW Bridge. Turn them on in the Watch app on the iPhone: Notifications > AW Bridge.")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
                Button("Test notification (in 5 seconds)") {
                    model.testAlert()
                }
                // What watchOS did with the alerts, to tell where one got lost.
                if !model.alertNote.isEmpty {
                    Text("Diagnostics: \(model.alertNote)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if ble.drops > 0 {
                    // Why the link went, newest first: this is what tells a
                    // radio timeout from the phone or watchOS closing it.
                    Text("Link dropped \(ble.drops) times")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    ForEach(Array(ble.dropLog.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                } else if !ble.lastDrop.isEmpty {
                    Text(ble.lastDrop)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if model.nav != nil {
                    Button("Cancel route") {
                        model.stopRoute()
                    }
                    .disabled(!ble.connected)
                }
                Button("Find my phone") {
                    model.ringPhone()
                }
                .disabled(!ble.connected)
                Button("Stop ringing") {
                    model.stopRinging()
                }
                .disabled(!ble.connected)
            }
            .padding(.horizontal, 4)
        }
        .onAppear {
            model.refreshAlertStatus()
        }
    }
}
