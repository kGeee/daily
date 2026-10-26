import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// A time-of-day picker bound to "minutes after midnight".
struct TimeField: View {
    let title: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { ClockTime(minutes: minutes).on(Date()) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
    }
}

struct MinutesStepper: View {
    let title: String
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 0...120
    var step: Int = 5

    var body: some View {
        Stepper(value: $minutes, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text("\(minutes) min").foregroundStyle(Palette.muted)
            }
        }
    }
}

/// A list of train departure times stored as comma-separated minutes.
struct TrainTimesSection: View {
    let title: String
    let footer: String
    @Binding var raw: String
    @State private var newTime: Date

    init(title: String, footer: String, raw: Binding<String>, suggested: ClockTime) {
        self.title = title
        self.footer = footer
        _raw = raw
        _newTime = State(initialValue: suggested.on(Date()))
    }

    private var times: [Int] { Pref.parseTrains(raw) }

    var body: some View {
        Section {
            if times.isEmpty {
                Text("No trains yet")
                    .foregroundStyle(Palette.muted)
            }
            ForEach(times, id: \.self) { minutes in
                Text(ClockTime(minutes: minutes).label)
            }
            .onDelete { offsets in
                var list = times
                list.remove(atOffsets: offsets)
                raw = Pref.joinTrains(list)
            }
            HStack {
                DatePicker("Add a train", selection: $newTime, displayedComponents: .hourAndMinute)
                Button("Add") {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: newTime)
                    let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                    raw = Pref.joinTrains(times + [minutes])
                    newTime = newTime.addingTimeInterval(20 * 60)
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }
}

struct StationPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Pref.liveStationName) private var liveStationName = ""
    @AppStorage(Pref.liveHomeStops) private var liveHomeStops = ""
    @AppStorage(Pref.liveSunnyvaleStops) private var liveSunnyvaleStops = ""
    @State private var stations: [Transit511.Station] = []
    @State private var errorText: String?
    @State private var loading = true

    var body: some View {
        List {
            if loading {
                HStack { ProgressView(); Text("Loading stations…").foregroundStyle(Palette.muted) }
            }
            if let errorText {
                Text(errorText).foregroundStyle(Palette.gymText)
            }
            ForEach(stations) { station in
                Button {
                    liveStationName = station.name
                    liveHomeStops = station.stopIDs.joined(separator: ",")
                    if let sunnyvale = stations.first(where: { $0.name.localizedCaseInsensitiveContains("Sunnyvale") }) {
                        liveSunnyvaleStops = sunnyvale.stopIDs.joined(separator: ",")
                    }
                    if let mountainView = stations.first(where: { $0.name.localizedCaseInsensitiveContains("Mountain View") }) {
                        UserDefaults.standard.set(mountainView.stopIDs.joined(separator: ","), forKey: Pref.liveMountainViewStops)
                    }
                    dismiss()
                } label: {
                    HStack {
                        Text(station.name).foregroundStyle(Palette.ink)
                        Spacer()
                        if station.name == liveStationName {
                            Image(systemName: "checkmark").foregroundStyle(Palette.commute)
                        }
                    }
                }
            }
        }
        .navigationTitle("Home station")
        .task {
            do {
                stations = try await Transit511.stations(agency: Transit511.Agency.caltrain.id)
            } catch {
                errorText = error.localizedDescription
            }
            loading = false
        }
    }
}
