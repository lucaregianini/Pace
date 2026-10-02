import SwiftUI

// MARK: Gear

struct GearListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @State private var editing: Gear?
    @State private var adding = false

    var body: some View {
        List {
            ShoeRotationSection()
            ForEach([false, true], id: \.self) { retired in
                let items = model.user.gear.filter { $0.isRetired == retired }
                if !items.isEmpty {
                    Section(retired ? "Retired" : "Active") {
                        ForEach(items) { g in
                            Button { editing = g } label: { GearRow(gear: g) }
                                .buttonStyle(.pressable)
                        }
                        .onDelete { idx in
                            let ids = idx.map { items[$0].id }
                            model.user.gear.removeAll { ids.contains($0.id) }
                        }
                    }
                }
            }
        }
        .overlay {
            if model.user.gear.isEmpty {
                ContentUnavailableView {
                    Label("Track Your Gear", systemImage: "shoeprints.fill")
                } description: {
                    Text("Add shoes or bikes to see how many \(fmt.isMetric ? "kilometers" : "miles") they've covered and when to replace them.")
                } actions: {
                    Button("Add Gear") { adding = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Gear")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Gear", systemImage: "plus") { adding = true }
            }
        }
        .sheet(item: $editing) { g in GearEditView(gear: g, isNew: false) }
        .sheet(isPresented: $adding) {
            GearEditView(gear: Gear(name: "", kind: .shoes, retireDistance: 800_000, defaultSports: [.run], inUseSince: Date()), isNew: true)
        }
    }
}

struct GearRow: View {
    let gear: Gear
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt

    var body: some View {
        let d = model.distance(of: gear)
        let p = d / max(gear.retireDistance, 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: gear.kind.symbol).foregroundStyle(Color.brand).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(gear.name).font(.headline)
                    if !gear.brand.isEmpty { Text(gear.brand).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(fmt.distanceWithUnit(d, decimals: 0)).font(.subheadline.weight(.semibold).monospacedDigit())
            }
            ProgressView(value: min(1, p))
                .tint(p > 0.9 ? .red : p > 0.75 ? .orange : .brand)
            Text(p >= 1 ? "Past its suggested lifespan" : "\(fmt.distanceWithUnit(max(0, gear.retireDistance - d), decimals: 0)) until replacement")
                .font(.caption).foregroundStyle(p >= 1 ? .red : .secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct GearEditView: View {
    @State var gear: Gear
    @FocusState private var editingNumber: Bool
    let isNew: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $gear.kind) {
                        ForEach(GearKind.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: gear.kind) { _, k in
                        if isNew {
                            gear.defaultSports = k == .shoes ? [.run] : [.ride]
                            gear.retireDistance = k == .shoes ? 800_000 : 15_000_000
                        }
                    }
                    TextField("Name (e.g. Pegasus 41)", text: $gear.name)
                    TextField("Brand", text: $gear.brand)
                }
                Section {
                    LabeledContent("Starting distance") {
                        TextField("0", value: Binding(get: { gear.startDistance / fmt.distUnit },
                                                      set: { gear.startDistance = $0 * fmt.distUnit }),
                                  format: .number.precision(.fractionLength(0)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($editingNumber)
                    }
                    LabeledContent("Replace after") {
                        TextField("800", value: Binding(get: { gear.retireDistance / fmt.distUnit },
                                                        set: { gear.retireDistance = $0 * fmt.distUnit }),
                                  format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .focused($editingNumber)
                    }
                    DatePicker("In use since", selection: $gear.inUseSince, displayedComponents: .date)
                } footer: {
                    Text("Distances in \(fmt.distLabel). Activities after the start date are counted automatically.")
                }
                Section("Use by default for") {
                    ForEach(Sport.allCases.filter(\.tracksDistance)) { s in
                        Toggle(isOn: Binding(
                            get: { gear.defaultSports.contains(s) },
                            set: { on in
                                if on { gear.defaultSports.append(s) } else { gear.defaultSports.removeAll { $0 == s } }
                            })) {
                            Label(s.plural, systemImage: s.symbol)
                        }
                    }
                }
                if !isNew {
                    Section {
                        Toggle("Retired", isOn: $gear.isRetired)
                    }
                }
            }
            .navigationTitle(isNew ? "New Gear" : "Edit Gear")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingNumber = false }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let i = model.user.gear.firstIndex(where: { $0.id == gear.id }) {
                            model.user.gear[i] = gear
                        } else {
                            model.user.gear.append(gear)
                        }
                        dismiss()
                    }
                    .disabled(gear.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: Goals

struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false

    var body: some View {
        List {
            ForEach(model.user.goals) { g in GoalRow(goal: g).padding(.vertical, 4) }
                .onDelete { model.user.goals.remove(atOffsets: $0) }
        }
        .overlay {
            if model.user.goals.isEmpty {
                ContentUnavailableView {
                    Label("No Goals Yet", systemImage: "target")
                } description: {
                    Text("Goals keep you consistent. Try a weekly distance or a yearly total.")
                } actions: {
                    Button("Add Goal") { adding = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Goals")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Add Goal", systemImage: "plus") { adding = true } }
        }
        .sheet(isPresented: $adding) { GoalEditView() }
    }
}

struct GoalEditView: View {
    @FocusState private var editingNumber: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State private var sport: Sport? = .run
    @State private var metric: GoalMetric = .distance
    @State private var period: GoalPeriod = .week
    @State private var amount: Double = 30

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sport", selection: $sport) {
                    Text("All Sports").tag(Sport?.none)
                    ForEach(Sport.allCases) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Period", selection: $period) {
                    ForEach(GoalPeriod.allCases) { Text($0.name).tag($0) }
                }
                Picker("Measure", selection: $metric) {
                    ForEach(GoalMetric.allCases) { Text($0.name).tag($0) }
                }
                LabeledContent("Target") {
                    HStack {
                        TextField("Amount", value: $amount, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($editingNumber)
                        Text(unitLabel).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("New Goal")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingNumber = false }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.user.goals.append(Goal(sport: sport, metric: metric, period: period, target: target))
                        dismiss()
                    }
                    .disabled(amount <= 0)
                }
            }
        }
    }

    private var unitLabel: String {
        switch metric {
        case .distance: fmt.distLabel
        case .time: "hours"
        case .elevation: fmt.elevLabel
        case .count: "workouts"
        }
    }

    private var target: Double {
        switch metric {
        case .distance: amount * fmt.distUnit
        case .time: amount * 3600
        case .elevation: fmt.isMetric ? amount : amount / 3.28084
        case .count: amount
        }
    }
}

// MARK: Settings

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReanalyze = false

    var body: some View {
        @Bindable var model = model
        let zones = model.zones
        Form {
            Section("Profile") {
                LabeledContent("Name") {
                    TextField("Name", text: $model.user.athleteName, prompt: Text("Your name"))
                        .multilineTextAlignment(.trailing)
                }
                Picker("Units", selection: $model.user.units) {
                    ForEach(UnitSystem.allCases) { Text($0.name).tag($0) }
                }
            }

            Section {
                Toggle("Custom Max Heart Rate", isOn: Binding(
                    get: { model.user.maxHR != nil },
                    set: { model.user.maxHR = $0 ? model.maxHR : nil }))
                if let m = model.user.maxHR {
                    Stepper("Max HR: \(Int(m)) bpm", value: Binding(get: { m }, set: { model.user.maxHR = $0 }), in: 140...225)
                } else {
                    LabeledContent("Max HR (auto)", value: "\(Int(model.maxHR)) bpm")
                }
                Toggle("Custom Resting Heart Rate", isOn: Binding(
                    get: { model.user.restingHR != nil },
                    set: { model.user.restingHR = $0 ? model.restingHR : nil }))
                if let r = model.user.restingHR {
                    Stepper("Resting HR: \(Int(r)) bpm", value: Binding(get: { r }, set: { model.user.restingHR = $0 }), in: 30...100)
                } else {
                    LabeledContent("Resting HR (auto)", value: "\(Int(model.restingHR)) bpm")
                }
                Picker("Zone Method", selection: $model.user.zoneMethod) {
                    ForEach(ZoneMethod.allCases) { Text($0.name).tag($0) }
                }
            } header: {
                Text("Heart Rate")
            } footer: {
                Text("Auto max HR uses the highest heart rates in your workouts from the past year. Resting HR comes from Apple Health. These drive zones, Relative Effort and Fitness.")
            }

            Section {
                Toggle("Custom FTP", isOn: Binding(
                    get: { model.user.ftp != nil },
                    set: { model.user.ftp = $0 ? (model.ftp ?? 200) : nil }))
                if let f = model.user.ftp {
                    Stepper("FTP: \(Int(f)) W", value: Binding(get: { f }, set: { model.user.ftp = $0 }), in: 80...500, step: 5)
                } else {
                    LabeledContent("FTP (auto)", value: model.ftp.map { "\(Int($0)) W" } ?? "Needs a ride with power")
                }
            } header: {
                Text("Cycling")
            } footer: {
                Text("Auto FTP is 95% of your best 20-minute power from the last 90 days. Used for ride intensity, TSS and power zones.")
            }

            Section("Your Zones") {
                ForEach(0..<5, id: \.self) { z in
                    let r = zones.range(of: z)
                    HStack {
                        Circle().fill(HRZones.colors[z]).frame(width: 10, height: 10)
                        Text("Z\(z + 1) \(HRZones.names[z])")
                        Spacer()
                        Text(r.1.map { "\(r.0)–\($0) bpm" } ?? "\(r.0)+ bpm").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }

            Section {
                Toggle("New Workout Alerts", isOn: Binding(
                    get: { model.user.notifyNewActivities },
                    set: { on in
                        if on {
                            Task {
                                let granted = await Notifier.requestPermission()
                                model.user.notifyNewActivities = granted
                            }
                        } else {
                            model.user.notifyNewActivities = false
                        }
                    }))
                Toggle("Weekly Summary", isOn: Binding(
                    get: { model.user.weeklySummary },
                    set: { on in
                        model.user.weeklySummary = on
                        if on {
                            Task {
                                model.user.weeklySummary = await Notifier.requestPermission()
                                Notifier.scheduleWeeklySummary(model)
                            }
                        } else {
                            Notifier.scheduleWeeklySummary(model)
                        }
                    }))
            } header: {
                Text("Notifications")
            } footer: {
                Text("When your Apple Watch saves a workout, Pace analyzes it in the background and tells you about new personal records. The weekly summary arrives Sunday evening.")
            }

            if WatchWorkouts.isSupported {
                Section {
                    Toggle("Keep Plan on Apple Watch", isOn: $model.user.watchAutoSync)
                } header: {
                    Text("Apple Watch")
                } footer: {
                    Text("Sends your plan's next 7 days to the Workout app as guided workouts with pace or power alerts, and updates them when the coach moves a session.")
                }
            }

            CloudBackupSection()

            Section {
                LabeledContent("Data Source", value: model.user.useDemoData ? "Sample Data" : "Apple Health")
                LabeledContent("Workouts", value: "\(model.activities.count)")
                if model.user.useDemoData {
                    Button("Connect Apple Health") { Task { await model.connectHealth() } }
                } else {
                    Button("Re-request Health Access") { Task { await model.connectHealth() } }
                    Button("Explore Sample Data") { Task { await model.startDemo() } }
                }
                Button("Re-analyze All Workouts") { confirmReanalyze = true }
            } header: {
                Text("Data")
            } footer: {
                Text("Pace only reads from Apple Health. To change permissions, open Settings › Health › Data Access & Devices › Pace. All analysis happens on this iPhone.")
            }

            Section {
                LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Re-analyze every workout?", isPresented: $confirmReanalyze, titleVisibility: .visible) {
            Button("Re-analyze") { model.reanalyzeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This reloads every workout from Apple Health and recomputes best efforts, zones and routes. It runs in the background.")
        }
    }
}

struct CloudBackupSection: View {
    @Environment(AppModel.self) private var model
    @State private var restored: Bool?

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("iCloud Backup", isOn: $model.user.iCloudBackup)
            switch CloudBackup.status(model.user) {
            case .off: EmptyView()
            case .unavailable:
                Text("Sign in to iCloud in Settings to back up.").font(.footnote).foregroundStyle(.secondary)
            case .tooLarge:
                Text("Your data is too large for iCloud key-value storage.").font(.footnote).foregroundStyle(.red)
            case .upToDate(let d):
                LabeledContent("Last backup", value: CloudBackup.lastBackup == nil ? "Pending" : d.formatted(.relative(presentation: .named)))
            }
            if model.user.iCloudBackup && CloudBackup.isAvailable {
                Button("Restore from iCloud") { restored = CloudBackup.restoreNow(model) }
                if let restored {
                    Text(restored ? "Restored." : "No backup found yet.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Backs up your titles, notes, merges, gear, goals, segments, plan and settings, and restores them on a new iPhone. Workouts themselves are in Apple Health.")
        }
    }
}
