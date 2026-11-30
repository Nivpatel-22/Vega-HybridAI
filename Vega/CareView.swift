//
//  CareView.swift
//  Vega
//
//  Created by Niv Patel on 26/11/26.
//

import SwiftUI

struct CareView: View {
    @ObservedObject var care: CareManager
    let uid: String

    @Environment(\.openURL) private var openURL
    @State private var showingAddSheet = false
    @State private var showingContactSheet = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    private var completedCount: Int {
        care.items.filter(\.isCompleted).count
    }

    private var totalCount: Int {
        care.items.count
    }

    private var adherenceProgress: Double {
        guard totalCount > 0 else { return 0 }
        return Double(completedCount) / Double(totalCount)
    }

    private var nextUpcomingItem: CareItem? {
        care.items.first { !$0.isCompleted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let status = care.statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(pistachioAccent)
                            Text(status)
                                .font(.caption.weight(.medium))
                            Spacer()
                        }
                        .padding(12)
                        .background(pistachioAccent.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let error = care.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.red.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Daily Adherence Ring & Next-Alarm Hero Dashboard
                    adherenceHeroCard

                    if !care.activeEscalations.isEmpty {
                        VStack(spacing: 10) {
                            ForEach(care.activeEscalations) { alert in
                                escalationCard(for: alert)
                            }
                        }
                    }

                    familyContactCard

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Medication & Care Alarms")
                                .font(.headline)
                            Spacer()
                            if !care.notificationsAuthorized {
                                Button("Enable Alerts") {
                                    Task { await care.requestNotificationPermission() }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(skyAccent)
                            }
                        }

                        if care.items.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "alarm.waves.left.and.right.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(pistachioAccent)
                                Text("No medicine alarms scheduled")
                                    .font(.subheadline.weight(.semibold))
                                Text("Tap + above to add a medicine alarm. Missing 3 rings automatically triggers an alarm on your family member's iPhone.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                            .padding(.horizontal, 20)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
                        } else {
                            ForEach(care.items) { item in
                                careItemCard(item)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(pearlBackground)
            .navigationTitle("Vega Care Alarms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(skyAccent)
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddCareItemSheet(care: care, uid: uid)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingContactSheet) {
                FamilyContactSheet(care: care, uid: uid)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        }
        .preferredColorScheme(.light)
    }

    private var adherenceHeroCard: some View {
        let pct = Int(round(adherenceProgress * 100))

        return HStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.14), lineWidth: 10)

                Circle()
                    .trim(from: 0, to: adherenceProgress)
                    .stroke(
                        AngularGradient(
                            colors: [skyAccent, pistachioAccent, skyAccent],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.6, dampingFraction: 0.8), value: adherenceProgress)

                VStack(spacing: 1) {
                    Text(totalCount == 0 ? "—" : "\(pct)%")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(totalCount == 0 ? "Ready" : "\(completedCount)/\(totalCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 82, height: 82)

            VStack(alignment: .leading, spacing: 6) {
                Text("Daily Care Adherence")
                    .font(.subheadline.weight(.bold))

                if let next = nextUpcomingItem {
                    Label("Next: \(next.title) • \(next.formattedTime)", systemImage: "alarm.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(skyAccent)
                        .lineLimit(1)
                } else if totalCount > 0 {
                    Label("All doses completed today!", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(pistachioAccent)
                } else {
                    Text("Add a medication or say it in Vega Chat.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: care.activeEscalations.isEmpty ? "shield.checkered" : "exclamationmark.triangle.fill")
                        .font(.caption2)
                    Text(
                        care.activeEscalations.isEmpty
                            ? "3-Alarm Family Shield Active"
                            : "\(care.activeEscalations.count) Active Escalation"
                    )
                    .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    (care.activeEscalations.isEmpty ? pistachioAccent : Color.red).opacity(0.14)
                )
                .foregroundStyle(care.activeEscalations.isEmpty ? pistachioAccent : .red)
                .clipShape(Capsule())
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, y: 4)
    }

    private func escalationCard(for alert: EscalationAlert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bell.and.waves.left.and.right.fill")
                    .foregroundStyle(.red)
                Text("3rd Alarm — Family Alerted")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.red)
                Spacer()
                Button("Resolve") {
                    Task { await care.resolveAlert(alert, uid: uid) }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            Text("\"\(alert.itemTitle)\" was dismissed \(alert.dismissCount) times. Live alarm dispatched to your Family Circle in Firestore.")
                .font(.caption)
                .foregroundStyle(.primary)

            HStack(spacing: 8) {
                if let smsURL = care.smsAlertURL(for: alert) {
                    Button {
                        openURL(smsURL)
                    } label: {
                        Label("SMS \(care.familyContact.name)", systemImage: "message.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.red.opacity(0.9))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                if let callURL = care.callFamilyURL() {
                    Button {
                        openURL(callURL)
                    } label: {
                        Label("Call", systemImage: "phone.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.white)
                            .foregroundStyle(.red)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.red.opacity(0.35), lineWidth: 1)
                            )
                    }
                }
            }

            Button {
                care.triggerPreviewFamilyAlarm(for: alert)
            } label: {
                Label("Preview Family Member's Ringing Alarm", systemImage: "iphone.radiowaves.left.and.right")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .foregroundStyle(.red)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.red.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.red.opacity(0.28), lineWidth: 1)
        )
    }

    private var familyContactCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.2.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(skyAccent)

            VStack(alignment: .leading, spacing: 3) {
                Text("3rd-Alarm Escalation Contact")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if care.familyContact.isConfigured {
                    Text("\(care.familyContact.name) (\(care.familyContact.relationship))")
                        .font(.subheadline.weight(.semibold))
                    Text("\(care.familyContact.phoneNumber) • Rings family on miss #\(care.familyContact.escalationThreshold)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not configured yet")
                        .font(.subheadline.weight(.semibold))
                    Text("Add a trusted family contact for 3rd-alarm escalation.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(care.familyContact.isConfigured ? "Edit" : "Set Up") {
                showingContactSheet = true
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(pearlBackground)
            .foregroundStyle(skyAccent)
            .clipShape(Capsule())
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private func careItemCard(_ item: CareItem) -> some View {
        let threshold = max(1, care.familyContact.escalationThreshold)
        let stripeColor: Color = item.isEscalated ? .red : (item.isCompleted ? pistachioAccent : skyAccent)

        return HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(stripeColor)
                .frame(width: 4)
                .padding(.vertical, 10)
                .padding(.leading, 6)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.category.icon)
                        .font(.title3)
                        .foregroundStyle(stripeColor)
                        .frame(width: 36, height: 36)
                        .background(stripeColor.opacity(0.12))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .strikethrough(item.isCompleted)
                            Spacer()
                            Label(item.formattedTime, systemImage: "alarm.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(skyAccent)
                        }

                        if !item.note.isEmpty {
                            Text(item.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            Text(item.category.rawValue)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(pearlBackground)
                                .clipShape(Capsule())

                            if item.isCompleted {
                                Text("Taken ✓")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(pistachioAccent)
                            } else if item.dismissCount > 0 {
                                Text("Missed: \(item.dismissCount)/\(threshold)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(item.isEscalated ? .red : .orange)
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                HStack(spacing: 8) {
                    if item.isCompleted {
                        Button {
                            Task { await care.resetItem(item, uid: uid) }
                        } label: {
                            Label("Reset Alarm", systemImage: "arrow.counterclockwise")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(pearlBackground)
                                .foregroundStyle(.secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    } else {
                        Button {
                            Task { await care.markTaken(item, uid: uid) }
                        } label: {
                            Label("Taken", systemImage: "checkmark")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(pistachioAccent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        Button {
                            Task { await care.recordDismissal(item, uid: uid) }
                        } label: {
                            Label("Dismiss", systemImage: "clock.arrow.circlepath")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.orange.opacity(0.14))
                                .foregroundStyle(.orange)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    Button {
                        Task { await care.fireDemoNotification(for: item) }
                    } label: {
                        Image(systemName: "alarm.waves.left.and.right")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(skyAccent.opacity(0.14))
                            .foregroundStyle(skyAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Button(role: .destructive) {
                        Task { await care.deleteItem(item, uid: uid) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.red.opacity(0.08))
                            .foregroundStyle(.red)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .padding(14)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(item.isEscalated ? Color.red.opacity(0.45) : Color.clear, lineWidth: 1.2)
        )
    }
}

// MARK: - Global Full-Screen Personal Medication Alarm Overlay

struct PersonalAlarmRingingView: View {
    let ringing: RingingAlarmState
    let onTaken: () -> Void
    let onDismiss: () -> Void

    @State private var pulse = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        let isFinal = ringing.attemptNumber >= ringing.threshold

        ZStack {
            pearlBackground.ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                Text("ALARM \(ringing.attemptNumber) OF \(ringing.threshold)")
                    .font(.caption.weight(.bold))
                    .tracking(1.5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background((isFinal ? Color.red : skyAccent).opacity(0.14))
                    .foregroundStyle(isFinal ? .red : skyAccent)
                    .clipShape(Capsule())

                ZStack {
                    Circle()
                        .fill((isFinal ? Color.red : skyAccent).opacity(0.14))
                        .frame(width: pulse ? 170 : 128, height: pulse ? 170 : 128)
                        .animation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: pulse)

                    Circle()
                        .fill(isFinal ? Color.red : skyAccent)
                        .frame(width: 108, height: 108)
                        .overlay(
                            Image(systemName: ringing.item.category.icon)
                                .font(.system(size: 44))
                                .foregroundStyle(.white)
                        )
                }

                VStack(spacing: 8) {
                    Text(ringing.item.title)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)

                    if !ringing.item.note.isEmpty {
                        Text(ringing.item.note)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    Text(
                        isFinal
                            ? "Final warning: dismissing again will ring your family member's iPhone."
                            : "Scheduled for \(ringing.item.formattedTime)"
                    )
                    .font(.subheadline.weight(isFinal ? .semibold : .regular))
                    .foregroundStyle(isFinal ? .red : .secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                }

                Spacer()

                VStack(spacing: 14) {
                    Button(action: onTaken) {
                        Label("I Took It ✓", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(pistachioAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    Button(action: onDismiss) {
                        Label(
                            isFinal ? "Dismiss (Rings Family Phone)" : "Dismiss • Re-ring in 10s",
                            systemImage: "bell.slash.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(isFinal ? Color.red.opacity(0.12) : Color.orange.opacity(0.14))
                        .foregroundStyle(isFinal ? .red : .orange)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .onAppear { pulse = true }
        .preferredColorScheme(.light)
    }
}

// MARK: - Global Full-Screen Incoming Family Emergency Alarm (3rd Miss)

struct FamilyEmergencyAlarmView: View {
    let alarm: IncomingFamilyAlarm
    let onCall: () -> Void
    let onAcknowledge: () -> Void

    @State private var pulse = false

    var body: some View {
        ZStack {
            Color(red: 0.99, green: 0.95, blue: 0.95).ignoresSafeArea()

            VStack(spacing: 26) {
                Spacer()

                Text("FAMILY CARE EMERGENCY ALARM")
                    .font(.caption.weight(.bold))
                    .tracking(1.4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.15))
                    .foregroundStyle(.red)
                    .clipShape(Capsule())

                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.16))
                        .frame(width: pulse ? 180 : 132, height: pulse ? 180 : 132)
                        .animation(.easeInOut(duration: 0.65).repeatForever(autoreverses: true), value: pulse)

                    Circle()
                        .fill(Color.red)
                        .frame(width: 112, height: 112)
                        .overlay(
                            Image(systemName: "bell.and.waves.left.and.right.fill")
                                .font(.system(size: 42))
                                .foregroundStyle(.white)
                        )
                }

                VStack(spacing: 10) {
                    Text("\(alarm.senderName) Needs Check-In")
                        .font(.title.bold())
                        .multilineTextAlignment(.center)

                    Text("Missed \"\(alarm.itemTitle)\" \(alarm.dismissCount) times in a row.")
                        .font(.headline)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)

                    Text("Triggered at \(alarm.triggeredAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)

                Spacer()

                VStack(spacing: 14) {
                    Button(action: onCall) {
                        Label("Call \(alarm.senderName) Now", systemImage: "phone.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(Color.red)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    Button(action: onAcknowledge) {
                        Text("I'll Check On Them • Stop Alarm")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.white)
                            .foregroundStyle(.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                            )
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .onAppear { pulse = true }
        .preferredColorScheme(.light)
    }
}

private struct AddCareItemSheet: View {
    @ObservedObject var care: CareManager
    let uid: String
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var note = ""
    @State private var category: CareCategory = .medication
    @State private var scheduledTime = Date()

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $category) {
                    ForEach(CareCategory.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
                .pickerStyle(.segmented)

                TextField(category == .medication ? "Medication name (e.g. Vitamin D)" : "Schedule title", text: $title)
                TextField("Dosage or note (optional)", text: $note)
                DatePicker("Alarm Time", selection: $scheduledTime, displayedComponents: .hourAndMinute)
            }
            .navigationTitle("Add Medicine Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await care.addItem(
                                title: title,
                                note: note,
                                category: category,
                                scheduledTime: scheduledTime,
                                uid: uid
                            )
                            dismiss()
                        }
                    }
                    .foregroundStyle(skyAccent)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct FamilyContactSheet: View {
    @ObservedObject var care: CareManager
    let uid: String
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var relationship = "Mother"
    @State private var phoneNumber = "+91"
    @State private var threshold = 3

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)

    var body: some View {
        NavigationStack {
            Form {
                Section("Trusted Contact") {
                    TextField("Full Name", text: $name)
                    TextField("Who are they to you? (Mother, Sister, Partner)", text: $relationship)
                    TextField("Phone Number", text: $phoneNumber)
                        .keyboardType(.phonePad)
                }

                Section("3-Time Rule") {
                    Stepper("Ring family on miss #\(threshold)", value: $threshold, in: 1...5)
                }
            }
            .navigationTitle("Family Escalation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let contact = FamilyContact(
                            name: name.trimmingCharacters(in: .whitespaces),
                            relationship: relationship.trimmingCharacters(in: .whitespaces),
                            phoneNumber: phoneNumber.trimmingCharacters(in: .whitespaces),
                            escalationThreshold: threshold
                        )
                        Task {
                            await care.saveFamilyContact(contact, uid: uid)
                            dismiss()
                        }
                    }
                    .foregroundStyle(skyAccent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || phoneNumber.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = care.familyContact.name
                relationship = care.familyContact.relationship.isEmpty ? "Mother" : care.familyContact.relationship
                phoneNumber = care.familyContact.phoneNumber.isEmpty ? "+91" : care.familyContact.phoneNumber
                threshold = care.familyContact.escalationThreshold
            }
        }
        .preferredColorScheme(.light)
    }
}
