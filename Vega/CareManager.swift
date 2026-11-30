//
//  CareManager.swift
//  Vega
//
//  Created by Niv Patel on 26/11/26.
//

import Foundation
import Combine
import AVFoundation
import AudioToolbox
import UserNotifications
import FirebaseFirestore

enum CareCategory: String, CaseIterable, Identifiable, Sendable {
    case medication = "Medication"
    case schedule = "Schedule"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .medication: return "pills.fill"
        case .schedule: return "calendar.badge.clock"
        }
    }
}

struct CareItem: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var note: String
    var category: CareCategory
    var scheduledTime: Date
    var isCompleted: Bool
    var dismissCount: Int
    var isEscalated: Bool

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: scheduledTime)
    }
}

struct FamilyContact: Equatable, Sendable {
    var name: String = ""
    var relationship: String = "Family"
    var phoneNumber: String = ""
    var escalationThreshold: Int = 3

    var isConfigured: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty &&
        !phoneNumber.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

struct EscalationAlert: Identifiable, Equatable, Sendable {
    let id: String
    let itemID: String
    let itemTitle: String
    let dismissCount: Int
    let triggeredAt: Date
    var resolved: Bool
}

struct RingingAlarmState: Identifiable, Equatable, Sendable {
    let id: String
    let item: CareItem
    let attemptNumber: Int
    let threshold: Int
}

struct IncomingFamilyAlarm: Identifiable, Equatable, Sendable {
    let id: String
    let senderUID: String
    let senderName: String
    let itemTitle: String
    let dismissCount: Int
    let senderPhone: String
    let triggeredAt: Date
    let isPreview: Bool
}

@MainActor
final class CareManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var items: [CareItem] = []
    @Published var familyContact = FamilyContact()
    @Published var alerts: [EscalationAlert] = []
    @Published var notificationsAuthorized = false
    @Published var statusBanner: String?
    @Published var errorMessage: String?

    // Full-screen active alarm overlays
    @Published var activeRingingAlarm: RingingAlarmState?
    @Published var incomingFamilyAlarm: IncomingFamilyAlarm?

    private let db = Firestore.firestore()
    private let notificationCenter = UNUserNotificationCenter.current()
    private var activeUID: String?
    private var activeFamilyCode: String?
    private var activeUserDisplayName: String = "Family Member"

    private var audioPlayer: AVAudioPlayer?
    private var vibrationTask: Task<Void, Never>?
    private var alarmWatcherTask: Task<Void, Never>?
    private var demoCountdownTask: Task<Void, Never>?
    private var urgentAlarmListener: ListenerRegistration?
    private var triggeredMinuteKeys: Set<String> = []
    private var acknowledgedUrgentIDs: Set<String> = []

    private static let categoryID = "VEGA_CARE_REMINDER"
    private static let takenActionID = "VEGA_ACTION_TAKEN"
    private static let dismissActionID = "VEGA_ACTION_DISMISS"

    var activeEscalations: [EscalationAlert] {
        alerts.filter { !$0.resolved }
    }

    var escalatedCount: Int {
        activeEscalations.count + (incomingFamilyAlarm == nil ? 0 : 1)
    }

    override init() {
        super.init()
        notificationCenter.delegate = self
        registerNotificationCategories()
    }

    func bootstrap(for uid: String) async {
        activeUID = uid
        await checkNotificationStatus()
        await loadFamilyContact(for: uid)
        await loadItems(for: uid)
        await loadAlerts(for: uid)
        await syncFamilyCodeFromProfile(for: uid)
        startForegroundAlarmWatcher()
    }

    func attachFamilyCircle(code: String?, senderName: String, uid: String) {
        activeUID = uid
        if !senderName.trimmingCharacters(in: .whitespaces).isEmpty {
            activeUserDisplayName = senderName
        }

        guard let code, !code.isEmpty else {
            urgentAlarmListener?.remove()
            urgentAlarmListener = nil
            activeFamilyCode = nil
            return
        }

        if activeFamilyCode == code, urgentAlarmListener != nil {
            return
        }

        activeFamilyCode = code
        urgentAlarmListener?.remove()

        // Real-time listener: when another family member hits their 3rd dismissal, THIS phone rings immediately
        urgentAlarmListener = db
            .collection("families")
            .document(code)
            .collection("urgent_alarms")
            .whereField("resolved", isEqualTo: false)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let matching = docs.compactMap { doc -> IncomingFamilyAlarm? in
                        let data = doc.data()
                        let senderUID = data["senderUID"] as? String ?? ""
                        guard !senderUID.isEmpty, senderUID != uid else { return nil }
                        guard !self.acknowledgedUrgentIDs.contains(doc.documentID) else { return nil }
                        return IncomingFamilyAlarm(
                            id: doc.documentID,
                            senderUID: senderUID,
                            senderName: data["senderName"] as? String ?? "Family Member",
                            itemTitle: data["itemTitle"] as? String ?? "Medication",
                            dismissCount: data["dismissCount"] as? Int ?? 3,
                            senderPhone: data["senderPhone"] as? String ?? "",
                            triggeredAt: (data["triggeredAt"] as? Timestamp)?.dateValue() ?? Date(),
                            isPreview: false
                        )
                    }

                    if let firstUrgent = matching.first {
                        if self.incomingFamilyAlarm?.id != firstUrgent.id {
                            self.incomingFamilyAlarm = firstUrgent
                            self.startLoopingAlarmSound(urgent: true)
                        }
                    } else if let current = self.incomingFamilyAlarm, !current.isPreview {
                        self.incomingFamilyAlarm = nil
                        self.stopLoopingAlarmSound()
                    }
                }
            }
    }

    private func syncFamilyCodeFromProfile(for uid: String) async {
        do {
            let doc = try await db.collection("users").document(uid).getDocument()
            let code = doc.data()?["familyCode"] as? String
            let savedName = doc.data()?["displayName"] as? String ?? activeUserDisplayName
            attachFamilyCircle(code: code, senderName: savedName, uid: uid)
        } catch {
            // Non-blocking check
        }
    }

    // MARK: - Looping Alarm Audio & Vibration Engine

    func startLoopingAlarmSound(urgent: Bool) {
        stopLoopingAlarmSound()

        do {
            let session = AVAudioSession.sharedInstance()
            // .playback allows the alarm to sound loudly even if the iPhone mute switch is on
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)

            let wavData = Self.makeAlarmWAVData(urgent: urgent)
            let player = try AVAudioPlayer(data: wavData)
            player.numberOfLoops = -1
            player.volume = 1.0
            player.prepareToPlay()
            player.play()
            audioPlayer = player
        } catch {
            AudioServicesPlayAlertSound(1005)
        }

        vibrationTask = Task {
            while !Task.isCancelled {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(nanoseconds: urgent ? 900_000_000 : 1_400_000_000)
            }
        }
    }

    func stopLoopingAlarmSound() {
        vibrationTask?.cancel()
        vibrationTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Synthesizes a clean, unmistakable looping PCM WAV alarm chime in memory (no external asset files needed).
    nonisolated private static func makeAlarmWAVData(urgent: Bool) -> Data {
        let sampleRate = 22050
        let duration = urgent ? 1.1 : 1.5
        let numSamples = Int(Double(sampleRate) * duration)
        var pcm = Data(capacity: numSamples * 2)

        for i in 0..<numSamples {
            let t = Double(i) / Double(sampleRate)
            var freq: Double = 0
            var amp: Double = 0

            if urgent {
                // Urgent dual-tone emergency pulse for 3rd-miss Family Alarm
                if t < 0.22 { freq = 987.77; amp = 0.85 }
                else if t >= 0.26 && t < 0.48 { freq = 1318.51; amp = 0.85 }
                else if t >= 0.54 && t < 0.76 { freq = 987.77; amp = 0.85 }
                else if t >= 0.80 && t < 1.00 { freq = 1318.51; amp = 0.85 }
            } else {
                // Clear rising triple-chime medicine alarm
                if t < 0.18 { freq = 659.25; amp = 0.78 }
                else if t >= 0.24 && t < 0.42 { freq = 880.00; amp = 0.78 }
                else if t >= 0.48 && t < 0.74 { freq = 1046.50; amp = 0.82 }
            }

            let sampleVal: Int16
            if freq > 0 {
                let wave = sin(2.0 * Double.pi * freq * t) + 0.25 * sin(4.0 * Double.pi * freq * t)
                let clamped = max(-1.0, min(1.0, wave * amp))
                sampleVal = Int16(clamped * Double(Int16.max))
            } else {
                sampleVal = 0
            }

            var le = sampleVal.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }

        let dataSize = UInt32(pcm.count)
        let chunkSize = UInt32(36) + dataSize
        var header = Data(capacity: 44 + pcm.count)

        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }

        header.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // RIFF
        appendU32(chunkSize)
        header.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // WAVE
        header.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // fmt
        appendU32(16)                                        // PCM subchunk size
        appendU16(1)                                         // PCM format
        appendU16(1)                                         // Mono
        appendU32(UInt32(sampleRate))                        // Sample rate
        appendU32(UInt32(sampleRate * 2))                    // Byte rate
        appendU16(2)                                         // Block align
        appendU16(16)                                        // Bits per sample
        header.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // data
        appendU32(dataSize)
        header.append(pcm)
        return header
    }

    // MARK: - Foreground Alarm Watcher

    private func startForegroundAlarmWatcher() {
        alarmWatcherTask?.cancel()
        alarmWatcherTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self else { break }
                self.checkDueAlarms()
            }
        }
    }

    private func checkDueAlarms() {
        guard activeRingingAlarm == nil, incomingFamilyAlarm == nil else { return }
        let cal = Calendar.current
        let now = Date()
        let nowComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)

        for item in items where !item.isCompleted && !item.isEscalated {
            let itemComps = cal.dateComponents([.hour, .minute], from: item.scheduledTime)
            if itemComps.hour == nowComps.hour && itemComps.minute == nowComps.minute {
                let minuteKey = "\(item.id)-\(nowComps.year ?? 0)-\(nowComps.month ?? 0)-\(nowComps.day ?? 0)-\(nowComps.hour ?? 0)-\(nowComps.minute ?? 0)"
                if !triggeredMinuteKeys.contains(minuteKey) {
                    triggeredMinuteKeys.insert(minuteKey)
                    triggerFullScreenAlarm(for: item)
                    break
                }
            }
        }
    }

    func triggerFullScreenAlarm(for item: CareItem) {
        let threshold = max(1, familyContact.escalationThreshold)
        let attempt = min(threshold, item.dismissCount + 1)
        activeRingingAlarm = RingingAlarmState(
            id: UUID().uuidString,
            item: item,
            attemptNumber: attempt,
            threshold: threshold
        )
        startLoopingAlarmSound(urgent: attempt >= threshold)
    }

    func handleActiveAlarmTaken(uid: String) async {
        guard let ringing = activeRingingAlarm else { return }
        stopLoopingAlarmSound()
        activeRingingAlarm = nil
        await markTaken(ringing.item, uid: uid)
    }

    func handleActiveAlarmDismissed(uid: String) async {
        guard let ringing = activeRingingAlarm else { return }
        stopLoopingAlarmSound()
        activeRingingAlarm = nil
        await recordDismissal(ringing.item, uid: uid)
    }

    func triggerPreviewFamilyAlarm(for alert: EscalationAlert) {
        incomingFamilyAlarm = IncomingFamilyAlarm(
            id: "preview-\(alert.id)",
            senderUID: activeUID ?? "preview",
            senderName: activeUserDisplayName,
            itemTitle: alert.itemTitle,
            dismissCount: alert.dismissCount,
            senderPhone: familyContact.phoneNumber,
            triggeredAt: alert.triggeredAt,
            isPreview: true
        )
        startLoopingAlarmSound(urgent: true)
    }

    func acknowledgeIncomingFamilyAlarm() async {
        guard let incoming = incomingFamilyAlarm else { return }
        stopLoopingAlarmSound()
        acknowledgedUrgentIDs.insert(incoming.id)
        incomingFamilyAlarm = nil

        if !incoming.isPreview, let code = activeFamilyCode {
            try? await db
                .collection("families")
                .document(code)
                .collection("urgent_alarms")
                .document(incoming.id)
                .setData([
                    "resolved": true,
                    "acknowledgedBy": activeUID ?? "",
                    "acknowledgedAt": Timestamp(date: Date())
                ], merge: true)
        }
        showStatus("Family alarm acknowledged.")
    }

    // MARK: - Notifications Setup

    private func registerNotificationCategories() {
        let taken = UNNotificationAction(
            identifier: Self.takenActionID,
            title: "Mark Taken ✓",
            options: []
        )
        let dismiss = UNNotificationAction(
            identifier: Self.dismissActionID,
            title: "Dismiss (Re-ring)",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [taken, dismiss],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        notificationCenter.setNotificationCategories([category])
    }

    func checkNotificationStatus() async {
        let settings = await notificationCenter.notificationSettings()
        notificationsAuthorized = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
    }

    func requestNotificationPermission() async {
        do {
            let granted = try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
            notificationsAuthorized = granted
            if !granted {
                errorMessage = "Enable Notifications in iPhone Settings -> Notifications -> Vega so lock-screen alarms can alert you."
            } else {
                errorMessage = nil
            }
        } catch {
            errorMessage = "Notification permission failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Firestore Sync

    func loadFamilyContact(for uid: String) async {
        do {
            let doc = try await db
                .collection("users")
                .document(uid)
                .collection("care_settings")
                .document("family_contact")
                .getDocument()

            if let data = doc.data() {
                familyContact = FamilyContact(
                    name: data["name"] as? String ?? "",
                    relationship: data["relationship"] as? String ?? "Family",
                    phoneNumber: data["phoneNumber"] as? String ?? "",
                    escalationThreshold: max(1, data["escalationThreshold"] as? Int ?? 3)
                )
            }
        } catch {
            errorMessage = "Could not load family contact: \(error.localizedDescription)"
        }
    }

    func saveFamilyContact(_ contact: FamilyContact, uid: String) async {
        familyContact = contact
        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("care_settings")
                .document("family_contact")
                .setData([
                    "name": contact.name,
                    "relationship": contact.relationship,
                    "phoneNumber": contact.phoneNumber,
                    "escalationThreshold": contact.escalationThreshold,
                    "updatedAt": Timestamp(date: Date())
                ])
            showStatus("Trusted contact saved (escalates after \(contact.escalationThreshold) dismissals).")
        } catch {
            errorMessage = "Failed to save contact: \(error.localizedDescription)"
        }
    }

    func loadItems(for uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .collection("care_items")
                .order(by: "scheduledTime", descending: false)
                .getDocuments()

            items = snapshot.documents.compactMap { doc in
                let data = doc.data()
                guard let title = data["title"] as? String else { return nil }
                let note = data["note"] as? String ?? ""
                let rawCat = data["category"] as? String ?? CareCategory.medication.rawValue
                let category = CareCategory(rawValue: rawCat) ?? .medication
                let time = (data["scheduledTime"] as? Timestamp)?.dateValue() ?? Date()
                let isCompleted = data["isCompleted"] as? Bool ?? false
                let dismissCount = data["dismissCount"] as? Int ?? 0
                let isEscalated = data["isEscalated"] as? Bool ?? false
                return CareItem(
                    id: doc.documentID,
                    title: title,
                    note: note,
                    category: category,
                    scheduledTime: time,
                    isCompleted: isCompleted,
                    dismissCount: dismissCount,
                    isEscalated: isEscalated
                )
            }
        } catch {
            errorMessage = "Could not load Care schedule: \(error.localizedDescription)"
        }
    }

    func loadAlerts(for uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .collection("care_alerts")
                .order(by: "triggeredAt", descending: true)
                .limit(to: 20)
                .getDocuments()

            alerts = snapshot.documents.compactMap { doc in
                let data = doc.data()
                guard let itemID = data["itemID"] as? String,
                      let itemTitle = data["itemTitle"] as? String else { return nil }
                let dismissCount = data["dismissCount"] as? Int ?? 0
                let triggeredAt = (data["triggeredAt"] as? Timestamp)?.dateValue() ?? Date()
                let resolved = data["resolved"] as? Bool ?? false
                return EscalationAlert(
                    id: doc.documentID,
                    itemID: itemID,
                    itemTitle: itemTitle,
                    dismissCount: dismissCount,
                    triggeredAt: triggeredAt,
                    resolved: resolved
                )
            }
        } catch {
            errorMessage = "Could not load escalation alerts: \(error.localizedDescription)"
        }
    }

    // MARK: - Care Item Actions

    func addItem(
        title: String,
        note: String,
        category: CareCategory,
        scheduledTime: Date,
        uid: String
    ) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if !notificationsAuthorized {
            await requestNotificationPermission()
        }

        let item = CareItem(
            id: UUID().uuidString,
            title: trimmed,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            scheduledTime: scheduledTime,
            isCompleted: false,
            dismissCount: 0,
            isEscalated: false
        )

        items.append(item)
        items.sort { $0.scheduledTime < $1.scheduledTime }
        await persistItem(item, uid: uid)
        await scheduleThreeStepAlarm(for: item)
    }

    func markTaken(_ item: CareItem, uid: String) async {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isCompleted = true
        items[idx].dismissCount = 0
        items[idx].isEscalated = false
        demoCountdownTask?.cancel()
        cancelAllNotifications(for: item.id)
        await persistItem(items[idx], uid: uid)

        for alert in alerts where alert.itemID == item.id && !alert.resolved {
            await resolveAlert(alert, uid: uid)
        }
        showStatus("Marked \"\(item.title)\" taken. Alarms cleared.")
    }

    func resetItem(_ item: CareItem, uid: String) async {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isCompleted = false
        items[idx].dismissCount = 0
        items[idx].isEscalated = false
        await persistItem(items[idx], uid: uid)
        await scheduleThreeStepAlarm(for: items[idx])
    }

    func recordDismissal(_ item: CareItem, uid: String) async {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isCompleted = false
        items[idx].dismissCount += 1

        let threshold = max(1, familyContact.escalationThreshold)
        let currentCount = items[idx].dismissCount

        if currentCount >= threshold {
            items[idx].isEscalated = true
            demoCountdownTask?.cancel()
            cancelAllNotifications(for: item.id)
            await persistItem(items[idx], uid: uid)
            await triggerEscalation(for: items[idx], uid: uid)
        } else {
            await persistItem(items[idx], uid: uid)
            await scheduleFollowUpReRing(for: items[idx], attempt: currentCount + 1, threshold: threshold)
            let updatedItem = items[idx]
            let remaining = threshold - currentCount
            showStatus("Dismissed (\(currentCount)/\(threshold)). Re-ringing in 10s • Escalates to family in \(remaining) more.")

            // Auto re-ring the full-screen alarm in 10 seconds if app stays open
            demoCountdownTask?.cancel()
            demoCountdownTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if let latest = self.items.first(where: { $0.id == updatedItem.id }),
                   !latest.isCompleted, !latest.isEscalated {
                    self.triggerFullScreenAlarm(for: latest)
                }
            }
        }
    }

    func deleteItem(_ item: CareItem, uid: String) async {
        items.removeAll { $0.id == item.id }
        cancelAllNotifications(for: item.id)

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("care_items")
                .document(item.id)
                .delete()
        } catch {
            errorMessage = "Delete failed: \(error.localizedDescription)"
        }
    }

    func resolveAlert(_ alert: EscalationAlert, uid: String) async {
        if let idx = alerts.firstIndex(where: { $0.id == alert.id }) {
            alerts[idx].resolved = true
        }
        if let itemIdx = items.firstIndex(where: { $0.id == alert.itemID }) {
            items[itemIdx].isEscalated = false
            items[itemIdx].dismissCount = 0
            await persistItem(items[itemIdx], uid: uid)
        }

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("care_alerts")
                .document(alert.id)
                .setData([
                    "resolved": true,
                    "resolvedAt": Timestamp(date: Date())
                ], merge: true)

            if let code = activeFamilyCode {
                try? await db
                    .collection("families")
                    .document(code)
                    .collection("urgent_alarms")
                    .document(alert.id)
                    .setData(["resolved": true], merge: true)
            }
        } catch {
            errorMessage = "Could not resolve alert: \(error.localizedDescription)"
        }
    }

    private func triggerEscalation(for item: CareItem, uid: String) async {
        let alert = EscalationAlert(
            id: UUID().uuidString,
            itemID: item.id,
            itemTitle: item.title,
            dismissCount: item.dismissCount,
            triggeredAt: Date(),
            resolved: false
        )
        alerts.insert(alert, at: 0)

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("care_alerts")
                .document(alert.id)
                .setData([
                    "itemID": alert.itemID,
                    "itemTitle": alert.itemTitle,
                    "dismissCount": alert.dismissCount,
                    "contactName": familyContact.name,
                    "contactPhone": familyContact.phoneNumber,
                    "triggeredAt": Timestamp(date: alert.triggeredAt),
                    "resolved": false
                ])

            // Broadcast urgent cross-device alarm to the connected Family Circle so their phone rings!
            if let code = activeFamilyCode {
                try await db
                    .collection("families")
                    .document(code)
                    .collection("urgent_alarms")
                    .document(alert.id)
                    .setData([
                        "senderUID": uid,
                        "senderName": activeUserDisplayName,
                        "itemID": item.id,
                        "itemTitle": item.title,
                        "dismissCount": item.dismissCount,
                        "senderPhone": familyContact.phoneNumber,
                        "triggeredAt": Timestamp(date: alert.triggeredAt),
                        "resolved": false
                    ])
            }
        } catch {
            errorMessage = "Escalation sync failed: \(error.localizedDescription)"
        }

        let content = UNMutableNotificationContent()
        content.title = "3rd Alarm Missed — Family Alerted!"
        let targetName = familyContact.isConfigured ? familyContact.name : "your Family Circle"
        content.body = "\"\(item.title)\" was dismissed \(item.dismissCount) times. Alarm sent to \(targetName)."
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let req = UNNotificationRequest(identifier: "escalation-\(alert.id)", content: content, trigger: trigger)
        try? await notificationCenter.add(req)

        AudioServicesPlayAlertSound(1005)
        showStatus("3rd-Alarm Rule triggered! Live family alarm dispatched for \"\(item.title)\".")
    }

    // MARK: - 3-Time Alarm Scheduling

    private func notificationIDs(for itemID: String) -> [String] {
        [
            itemID,
            "\(itemID)-attempt-1",
            "\(itemID)-attempt-2",
            "\(itemID)-attempt-3",
            "\(itemID)-immediate",
            "\(itemID)-rering",
            "\(itemID)-demo-1",
            "\(itemID)-demo-2",
            "\(itemID)-demo-3"
        ]
    }

    private func cancelAllNotifications(for itemID: String) {
        let ids = notificationIDs(for: itemID)
        notificationCenter.removePendingNotificationRequests(withIdentifiers: ids)
        notificationCenter.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func scheduleThreeStepAlarm(for item: CareItem) async {
        await checkNotificationStatus()
        cancelAllNotifications(for: item.id)

        let threshold = max(1, familyContact.escalationThreshold)
        let calendar = Calendar.current

        if notificationsAuthorized {
            do {
                for attempt in 1...threshold {
                    let offsetMinutes = (attempt - 1) * 2
                    let fireDate = calendar.date(byAdding: .minute, value: offsetMinutes, to: item.scheduledTime) ?? item.scheduledTime
                    let comps = calendar.dateComponents([.hour, .minute], from: fireDate)

                    let content = makeAlarmContent(for: item, attempt: attempt, threshold: threshold)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let request = UNNotificationRequest(
                        identifier: "\(item.id)-attempt-\(attempt)",
                        content: content,
                        trigger: trigger
                    )
                    try await notificationCenter.add(request)
                }
            } catch {
                errorMessage = "Notification schedule error: \(error.localizedDescription)"
            }
        }
        showStatus("3-step ringing alarm armed for \(item.formattedTime).")
    }

    private func scheduleFollowUpReRing(for item: CareItem, attempt: Int, threshold: Int) async {
        guard notificationsAuthorized else { return }
        let content = makeAlarmContent(for: item, attempt: attempt, threshold: threshold)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
        let req = UNNotificationRequest(identifier: "\(item.id)-rering", content: content, trigger: trigger)
        try? await notificationCenter.add(req)
    }

    /// Fires a REAL looping full-screen alarm in 3 seconds (plus lock-screen notifications) for instant testing & demos.
    func fireDemoNotification(for item: CareItem) async {
        if !notificationsAuthorized {
            await requestNotificationPermission()
        }

        let threshold = max(1, familyContact.escalationThreshold)
        if notificationsAuthorized {
            let content = makeAlarmContent(for: item, attempt: min(threshold, item.dismissCount + 1), threshold: threshold)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 4, repeats: false)
            let req = UNNotificationRequest(identifier: "\(item.id)-demo-1", content: content, trigger: trigger)
            try? await notificationCenter.add(req)
        }

        showStatus("Alarm ringing in 3 seconds…")
        demoCountdownTask?.cancel()
        demoCountdownTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if let latest = self.items.first(where: { $0.id == item.id }) {
                self.triggerFullScreenAlarm(for: latest)
            }
        }
    }

    private func makeAlarmContent(for item: CareItem, attempt: Int, threshold: Int) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let prefix = item.category == .medication ? "Medication Alarm" : "Vega Schedule Alarm"
        content.title = "\(prefix) (\(attempt)/\(threshold))"

        if attempt >= threshold {
            content.body = "Final alarm for \(item.title)! Dismissing again rings your family member's phone."
        } else {
            content.body = item.note.isEmpty
                ? "Time for \(item.title). Tap to open alarm or long-press to Mark Taken."
                : "\(item.title) — \(item.note)"
        }

        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = Self.categoryID
        content.userInfo = [
            "careItemID": item.id,
            "attemptNumber": attempt
        ]
        return content
    }

    // MARK: - On-Device Chat Intent Parser

    @discardableResult
    func tryCreateFromChat(_ prompt: String, uid: String) async -> CareItem? {
        let lower = prompt.lowercased()
        let triggers = ["remind me", "reminder", "schedule", "take my", "medication", "medicine", "pill", "tablet", "alarm"]
        guard triggers.contains(where: { lower.contains($0) }) else { return nil }

        let isMedication = ["medication", "medicine", "pill", "tablet", "dose", "vitamin", "take "].contains { lower.contains($0) }
        let category: CareCategory = isMedication ? .medication : .schedule

        var detectedTime = Date().addingTimeInterval(3600)
        var cleanedTitle = prompt
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            let nsRange = NSRange(prompt.startIndex..., in: prompt)
            if let match = detector.firstMatch(in: prompt, options: [], range: nsRange),
               let date = match.date {
                detectedTime = date
                if let swiftRange = Range(match.range, in: prompt) {
                    cleanedTitle.removeSubrange(swiftRange)
                }
            }
        }

        let prefixes = [
            "remind me to ", "remind me ", "set a reminder to ", "set a reminder for ",
            "set an alarm for ", "set alarm for ", "add medication ", "add a reminder to ", "schedule "
        ]
        var working = cleanedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in prefixes {
            if working.lowercased().hasPrefix(prefix) {
                working = String(working.dropFirst(prefix.count))
                break
            }
        }

        working = working
            .replacingOccurrences(of: " at ", with: " ", options: .caseInsensitive)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))

        if working.isEmpty {
            working = isMedication ? "Medication Dose" : "Scheduled Check-In"
        } else {
            working = working.prefix(1).uppercased() + working.dropFirst()
        }

        await addItem(
            title: working,
            note: "Added from Vega Chat",
            category: category,
            scheduledTime: detectedTime,
            uid: uid
        )
        return items.first(where: { $0.title == working })
    }

    // MARK: - Family Alert URLs

    func smsAlertURL(for alert: EscalationAlert) -> URL? {
        let digits = familyContact.phoneNumber.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else { return nil }
        let body = "Vega Care Alarm: \(alert.itemTitle) was missed \(alert.dismissCount) times. Please check in right away."
        let encoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "sms:\(digits)?&body=\(encoded)")
    }

    func callFamilyURL(overridePhone: String? = nil) -> URL? {
        let raw = overridePhone ?? familyContact.phoneNumber
        let digits = raw.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel://\(digits)")
    }

    // MARK: - Helpers & Notification Delegate

    private func persistItem(_ item: CareItem, uid: String) async {
        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("care_items")
                .document(item.id)
                .setData([
                    "title": item.title,
                    "note": item.note,
                    "category": item.category.rawValue,
                    "scheduledTime": Timestamp(date: item.scheduledTime),
                    "isCompleted": item.isCompleted,
                    "dismissCount": item.dismissCount,
                    "isEscalated": item.isEscalated,
                    "updatedAt": Timestamp(date: Date())
                ])
        } catch {
            errorMessage = "Firestore save failed: \(error.localizedDescription)"
        }
    }

    private func showStatus(_ message: String) {
        statusBanner = message
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if statusBanner == message {
                statusBanner = nil
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let itemID = notification.request.content.userInfo["careItemID"] as? String
        if let itemID {
            await MainActor.run {
                if self.activeRingingAlarm == nil,
                   let item = self.items.first(where: { $0.id == itemID }),
                   !item.isCompleted {
                    self.triggerFullScreenAlarm(for: item)
                }
            }
        }
        return [.banner, .list, .sound, .badge]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let itemID = response.notification.request.content.userInfo["careItemID"] as? String
        let actionID = response.actionIdentifier
        guard let itemID else { return }

        await MainActor.run {
            guard let uid = self.activeUID,
                  let item = self.items.first(where: { $0.id == itemID }) else { return }

            if actionID == Self.takenActionID {
                Task { await self.markTaken(item, uid: uid) }
            } else if actionID == Self.dismissActionID || actionID == UNNotificationDismissActionIdentifier {
                Task { await self.recordDismissal(item, uid: uid) }
            } else {
                // Tapping the notification banner opens the full-screen ringing alarm
                if !item.isCompleted {
                    self.triggerFullScreenAlarm(for: item)
                }
            }
        }
    }
}
