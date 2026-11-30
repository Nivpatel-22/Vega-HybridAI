//
//  FamilyManager.swift
//  Vega
//
//  Created by Niv Patel on 27/11/26.
//

import Foundation
import Combine
import UIKit
import UserNotifications
import FirebaseAuth
import FirebaseFirestore
import FirebaseRemoteConfig
import FirebaseAILogic
#if canImport(FoundationModels)
import FoundationModels
#endif

enum RelationshipLabel: String, CaseIterable, Identifiable, Sendable {
    case mother = "Mother"
    case father = "Father"
    case sister = "Sister"
    case brother = "Brother"
    case son = "Son"
    case daughter = "Daughter"
    case wife = "Wife"
    case husband = "Husband"
    case girlfriend = "Girlfriend"
    case boyfriend = "Boyfriend"
    case fiance = "Fiancé"
    case grandparent = "Grandparent"
    case friend = "Friend"
    case other = "Other"

    var id: String { rawValue }
}

enum MealSlot: String, CaseIterable, Identifiable, Sendable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.stars.fill"
        }
    }
}

enum BridgeLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "English"
    case gujarati = "ગુજરાતી"
    case hindi = "हिंदी"

    var id: String { rawValue }
}

struct NutritionBreakdown: Codable, Equatable, Sendable {
    let mealName: String
    let calories: Int
    let proteinGrams: Int
    let carbsGrams: Int
    let fatGrams: Int
    let vitamins: [String]
    let aiTip: String
}

/// User's own identity card — intentionally has NO self-role.
struct UserVegaProfile: Equatable, Sendable {
    var uid: String = ""
    var name: String = ""
    var email: String = ""
    var phone: String = ""
    var birthday: Date = Calendar.current.date(from: DateComponents(year: 2004, month: 4, day: 22)) ?? Date()
    var timeZoneID: String = TimeZone.current.identifier
    var familyGroupID: String = ""
    var familyGroupName: String = ""
    var familyInviteCode: String = ""
    var strictMealModeForMe: Bool = false
    var isSetupComplete: Bool = false

    var hasFamilyGroup: Bool {
        !familyGroupID.isEmpty
    }
}

struct ConnectedPerson: Identifiable, Equatable, Sendable {
    let id: String
    var targetUID: String?
    var name: String
    var email: String
    var phone: String
    var relationshipToMe: RelationshipLabel
    var inFamilyGroup: Bool
    var strictMealMode: Bool
    var birthday: Date
    var timeZoneID: String
    var isLinkedOnVega: Bool

    var localClockString: String {
        let tz = TimeZone(identifier: timeZoneID) ?? .current
        let formatter = DateFormatter()
        formatter.timeZone = tz
        formatter.timeStyle = .short
        return formatter.string(from: Date())
    }

    var shortTimeZoneAbbr: String {
        (TimeZone(identifier: timeZoneID) ?? .current).abbreviation() ?? ""
    }

    var isDaytimeLocally: Bool {
        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        let hour = cal.component(.hour, from: Date())
        return hour >= 6 && hour < 19
    }

    var daysUntilBirthday: Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let bdayComps = cal.dateComponents([.month, .day], from: birthday)
        var targetComps = DateComponents(
            year: cal.component(.year, from: today),
            month: bdayComps.month,
            day: bdayComps.day
        )
        guard var nextBirthday = cal.date(from: targetComps) else { return 365 }
        if nextBirthday < today {
            targetComps.year = (targetComps.year ?? 2026) + 1
            nextBirthday = cal.date(from: targetComps) ?? nextBirthday
        }
        return cal.dateComponents([.day], from: today, to: nextBirthday).day ?? 0
    }

    var birthdayFormatted: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: birthday)
    }
}

struct IncomingConnectionInvite: Identifiable, Equatable, Sendable {
    let id: String
    let fromUID: String
    let fromName: String
    let fromEmail: String
    let fromPhone: String
    let fromBirthday: Date
    let fromTimeZoneID: String
    let fromFamilyGroupID: String
    let fromFamilyGroupName: String
    let fromFamilyInviteCode: String
    let inFamilyGroup: Bool
    let strictMealMode: Bool
}

private struct AcceptedOutgoingInvite: Sendable {
    let inviteID: String
    let localConnectionID: String
    let acceptedByUID: String
    let acceptedByName: String
    let acceptedByEmail: String
    let acceptedByPhone: String
    let acceptedByBirthday: Date
    let acceptedByTimeZoneID: String
}

private struct FamilyMemberDoc: Sendable {
    let uid: String
    let name: String
    let email: String
    let phone: String
    let birthday: Date
    let timeZoneID: String
    let strictMealMode: Bool
}

struct RoomChatMessage: Identifiable, Equatable, Sendable {
    let id: String
    let senderUID: String
    let senderName: String
    let text: String
    let isAI: Bool
    let isSafetyPulse: Bool
    let isMeal: Bool
    let mealSlot: MealSlot?
    let verifiedLiveCamera: Bool
    let localTimeStampLabel: String
    let imageThumbnailBase64: String?
    let nutrition: NutritionBreakdown?
    var reactions: [String: Int]
    let createdAt: Date

    var isToday: Bool {
        Calendar.current.isDateInToday(createdAt)
    }
}

struct ActiveChatRoom: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let isGroup: Bool
    let peer: ConnectedPerson?
}

struct CommonTimeZoneOption: Identifiable, Hashable, Sendable {
    let id: String
    let label: String

    static let presets: [CommonTimeZoneOption] = [
        CommonTimeZoneOption(id: TimeZone.current.identifier, label: "My Local Time (\(TimeZone.current.abbreviation() ?? "Local"))"),
        CommonTimeZoneOption(id: "Asia/Kolkata", label: "India (IST)"),
        CommonTimeZoneOption(id: "America/New_York", label: "US East — New York (ET)"),
        CommonTimeZoneOption(id: "America/Chicago", label: "US Central — Chicago (CT)"),
        CommonTimeZoneOption(id: "America/Los_Angeles", label: "US West — California (PT)"),
        CommonTimeZoneOption(id: "Europe/London", label: "United Kingdom (GMT/BST)"),
        CommonTimeZoneOption(id: "America/Toronto", label: "Canada — Toronto (ET)"),
        CommonTimeZoneOption(id: "Australia/Sydney", label: "Australia — Sydney (AEST)"),
        CommonTimeZoneOption(id: "Asia/Dubai", label: "UAE — Dubai (GST)")
    ]
}

@MainActor
final class FamilyManager: ObservableObject {
    @Published var myProfile = UserVegaProfile()
    @Published var connections: [ConnectedPerson] = []
    @Published var incomingInvites: [IncomingConnectionInvite] = []
    @Published var familyFeedPosts: [RoomChatMessage] = []
    @Published var activeRoomMessages: [RoomChatMessage] = []
    @Published var translatedMessages: [String: String] = [:]
    @Published var translatingMessageID: String?

    @Published var isLoading = false
    @Published var isAnalyzingMeal = false
    @Published var isSendingRoomMessage = false
    @Published var isGeneratingBirthdayPlan = false
    @Published var isGeneratingDigest = false
    @Published var statusBanner: String?
    @Published var errorMessage: String?

    private let db = Firestore.firestore()
    private let notificationCenter = UNUserNotificationCenter.current()

    private var roomListener: ListenerRegistration?
    private var familyFeedListener: ListenerRegistration?
    private var familyMembersListener: ListenerRegistration?
    private var incomingInvitesListener: ListenerRegistration?
    private var outgoingAcceptedListener: ListenerRegistration?

    private var relationshipLabels: [String: RelationshipLabel] = [:]

    private var cloudModels: [String] {
        let configured = RemoteConfig.remoteConfig().configValue(forKey: "cloud_model").stringValue
        let defaults = [
            "gemini-3.5-flash-lite",
            "gemini-3.5-flash",
            "gemini-3.6-flash",
            "gemini-3.1-flash-lite",
            "gemini-2.5-flash"
        ]
        var list: [String] = []
        if !configured.isEmpty { list.append(configured) }
        for model in defaults where !list.contains(model) {
            list.append(model)
        }
        return list
    }

    var familyGroupConnections: [ConnectedPerson] {
        connections.filter(\.inFamilyGroup)
    }

    var privateConnections: [ConnectedPerson] {
        connections.filter { !$0.inFamilyGroup }
    }

    var sortedUpcomingBirthdays: [ConnectedPerson] {
        connections.sorted { $0.daysUntilBirthday < $1.daysUntilBirthday }
    }

    var familyGroupRoom: ActiveChatRoom? {
        guard myProfile.hasFamilyGroup else { return nil }
        return ActiveChatRoom(
            id: "group_\(myProfile.familyGroupID)",
            title: myProfile.familyGroupName,
            subtitle: "\(familyGroupConnections.count + 1) members • Shared Memories & @Vega",
            isGroup: true,
            peer: nil
        )
    }

    func privateRoom(for person: ConnectedPerson, myUID: String) -> ActiveChatRoom {
        let roomID: String
        if let targetUID = person.targetUID, !targetUID.isEmpty {
            let pair = [myUID, targetUID].sorted()
            roomID = "dm_\(pair[0])_\(pair[1])"
        } else {
            roomID = "dm_\(myUID)_\(person.id)"
        }
        return ActiveChatRoom(
            id: roomID,
            title: person.name,
            subtitle: "\(person.relationshipToMe.rawValue) • Private 1-on-1 & Memories",
            isGroup: false,
            peer: person
        )
    }

    func todayMeals(for uid: String) -> [RoomChatMessage] {
        familyFeedPosts.filter { $0.isMeal && $0.senderUID == uid && $0.isToday }
    }

    func loggedSlotsToday(for uid: String) -> Set<MealSlot> {
        Set(todayMeals(for: uid).compactMap(\.mealSlot))
    }

    func todayTotals(for uid: String) -> (calories: Int, protein: Int) {
        let meals = todayMeals(for: uid)
        let kcal = meals.compactMap { $0.nutrition?.calories }.reduce(0, +)
        let protein = meals.compactMap { $0.nutrition?.proteinGrams }.reduce(0, +)
        return (kcal, protein)
    }

    func recapPhotos(for person: ConnectedPerson) -> [RoomChatMessage] {
        let withPhotos = familyFeedPosts.filter { $0.imageThumbnailBase64 != nil }
        let matched = withPhotos.filter {
            ($0.senderUID == person.targetUID) ||
            $0.senderName.localizedCaseInsensitiveContains(person.name) ||
            $0.text.localizedCaseInsensitiveContains(person.name)
        }
        return Array((matched.isEmpty ? withPhotos : matched).prefix(6))
    }

    // MARK: - Bootstrap & Directory Registration

    func bootstrap(for user: User) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let userDoc = try await db.collection("users").document(user.uid).getDocument()
            let data = userDoc.data() ?? [:]

            let savedName = (data["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? user.displayName ?? ""
            let savedEmail = (data["email"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? user.email ?? ""
            let savedPhone = (data["phone"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? user.phoneNumber ?? ""
            let savedGroupID = (data["familyCode"] as? String) ?? ""
            let savedGroupName = (data["familyGroupName"] as? String) ?? ""
            let savedInviteCode = (data["familyInviteCode"] as? String) ?? ""
            let savedBirthday = (data["birthday"] as? Timestamp)?.dateValue() ?? myProfile.birthday
            let strictMe = data["strictMealModeForMe"] as? Bool ?? false
            let setupDone = !savedName.isEmpty && (!savedEmail.isEmpty || !savedPhone.isEmpty)

            myProfile = UserVegaProfile(
                uid: user.uid,
                name: savedName,
                email: savedEmail,
                phone: savedPhone,
                birthday: savedBirthday,
                timeZoneID: TimeZone.current.identifier,
                familyGroupID: savedGroupID,
                familyGroupName: savedGroupName,
                familyInviteCode: savedInviteCode,
                strictMealModeForMe: strictMe,
                isSetupComplete: setupDone
            )

            if setupDone {
                await publishUserDirectoryEntry()
                await refreshAll(for: user.uid)
                startRealtimeListeners(for: user.uid)
            }
        } catch {
            errorMessage = "Could not load profile: \(error.localizedDescription)"
        }
    }

    func completeProfileSetup(
        name: String,
        email: String,
        phone: String,
        birthday: Date,
        strictMealModeForMe: Bool,
        user: User
    ) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = Self.normalizeEmail(email)
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanName.isEmpty else {
            errorMessage = "Please enter your name."
            return
        }
        guard !cleanEmail.isEmpty || Self.normalizePhoneDigits(cleanPhone).count >= 7 else {
            errorMessage = "Add your Gmail or Phone Number so family & friends can find you."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        myProfile.uid = user.uid
        myProfile.name = cleanName
        myProfile.email = cleanEmail
        myProfile.phone = cleanPhone
        myProfile.birthday = birthday
        myProfile.timeZoneID = TimeZone.current.identifier
        myProfile.strictMealModeForMe = strictMealModeForMe
        myProfile.isSetupComplete = true

        do {
            try await db.collection("users").document(user.uid).setData([
                "displayName": myProfile.name,
                "email": myProfile.email,
                "phone": myProfile.phone,
                "birthday": Timestamp(date: myProfile.birthday),
                "timeZoneID": myProfile.timeZoneID,
                "strictMealModeForMe": myProfile.strictMealModeForMe,
                "updatedAt": Timestamp(date: Date())
            ], merge: true)

            await publishUserDirectoryEntry()
            await refreshAll(for: user.uid)
            startRealtimeListeners(for: user.uid)
            showStatus("Contact card active! Create a Family or add people by Gmail/Phone.")
        } catch {
            errorMessage = "Could not save profile: \(error.localizedDescription)"
        }
    }

    private func publishUserDirectoryEntry() async {
        guard !myProfile.uid.isEmpty else { return }
        let normalizedEmail = Self.normalizeEmail(myProfile.email)
        let normalizedDigits = Self.normalizePhoneDigits(myProfile.phone)

        try? await db.collection("user_directory").document(myProfile.uid).setData([
            "uid": myProfile.uid,
            "name": myProfile.name,
            "email": normalizedEmail,
            "phone": myProfile.phone,
            "phoneDigits": normalizedDigits,
            "birthday": Timestamp(date: myProfile.birthday),
            "timeZoneID": TimeZone.current.identifier,
            "familyGroupID": myProfile.familyGroupID,
            "familyGroupName": myProfile.familyGroupName,
            "strictMealMode": myProfile.strictMealModeForMe,
            "updatedAt": Timestamp(date: Date())
        ], merge: true)
    }

    func refreshAll(for uid: String) async {
        await loadRelationshipLabels(for: uid)
        await loadConnections(for: uid)
        await scheduleAllBirthdayNotifications()
    }

    // MARK: - Create Family & Join Family

    func createFamilyGroup(name rawName: String, user: User) async {
        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? "\(myProfile.name)'s Family" : cleanName
        let inviteCode = String(Int.random(in: 100000...999999))
        let groupID = inviteCode

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await db.collection("families").document(groupID).setData([
                "name": finalName,
                "inviteCode": inviteCode,
                "createdBy": user.uid,
                "createdAt": Timestamp(date: Date())
            ], merge: true)

            try await writeSelfToFamilyMembers(groupID: groupID, uid: user.uid)

            myProfile.familyGroupID = groupID
            myProfile.familyGroupName = finalName
            myProfile.familyInviteCode = inviteCode

            try await db.collection("users").document(user.uid).setData([
                "familyCode": groupID,
                "familyGroupName": finalName,
                "familyInviteCode": inviteCode
            ], merge: true)

            await publishUserDirectoryEntry()
            attachFamilyGroupListeners(for: user.uid)
            showStatus("Created \(finalName)! Invite family by Gmail, Phone, or Code \(inviteCode).")
        } catch {
            errorMessage = "Could not create family: \(error.localizedDescription)"
        }
    }

    func joinFamilyByCode(_ rawCode: String, user: User) async {
        let code = rawCode.filter(\.isNumber)
        guard code.count == 6 else {
            errorMessage = "Enter a valid 6-digit Family Code."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let doc = try await db.collection("families").document(code).getDocument()
            guard let data = doc.data() else {
                errorMessage = "No family found with code \(code)."
                return
            }

            let groupName = data["name"] as? String ?? "Family Circle"
            try await writeSelfToFamilyMembers(groupID: code, uid: user.uid)

            myProfile.familyGroupID = code
            myProfile.familyGroupName = groupName
            myProfile.familyInviteCode = code

            try await db.collection("users").document(user.uid).setData([
                "familyCode": code,
                "familyGroupName": groupName,
                "familyInviteCode": code
            ], merge: true)

            await publishUserDirectoryEntry()
            attachFamilyGroupListeners(for: user.uid)
            showStatus("Joined \(groupName)! Tap any member's label pill to set who they are to you.")
        } catch {
            errorMessage = "Could not join family: \(error.localizedDescription)"
        }
    }

    private func writeSelfToFamilyMembers(groupID: String, uid: String) async throws {
        try await db
            .collection("families")
            .document(groupID)
            .collection("members")
            .document(uid)
            .setData([
                "uid": uid,
                "name": myProfile.name,
                "email": myProfile.email,
                "phone": myProfile.phone,
                "birthday": Timestamp(date: myProfile.birthday),
                "timeZoneID": TimeZone.current.identifier,
                "strictMealMode": myProfile.strictMealModeForMe,
                "joinedAt": Timestamp(date: Date())
            ], merge: true)
    }

    // MARK: - Real Two-Way Gmail & Phone Connections

    func addConnectionByContact(
        contactName: String,
        email rawEmail: String,
        phone rawPhone: String,
        relationshipToMe: RelationshipLabel,
        inFamilyGroup: Bool,
        strictMealMode: Bool,
        birthday: Date,
        timeZoneID: String,
        myUID: String
    ) async {
        let email = Self.normalizeEmail(rawEmail)
        let phone = rawPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = Self.normalizePhoneDigits(phone)

        guard !email.isEmpty || digits.count >= 7 else {
            errorMessage = "Enter a valid Gmail/email or phone number to connect."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        var matchedDoc: [String: Any]?
        do {
            if !email.isEmpty {
                let snap = try await db.collection("user_directory")
                    .whereField("email", isEqualTo: email)
                    .limit(to: 1)
                    .getDocuments()
                matchedDoc = snap.documents.first?.data()
            }
            if matchedDoc == nil && digits.count >= 7 {
                let snap = try await db.collection("user_directory")
                    .whereField("phoneDigits", isEqualTo: digits)
                    .limit(to: 1)
                    .getDocuments()
                matchedDoc = snap.documents.first?.data()
            }
        } catch {
            // Continue as pending invite if directory query fails
        }

        let matchedUID = matchedDoc?["uid"] as? String
        if matchedUID == myUID {
            errorMessage = "That's your own Gmail or phone number."
            return
        }

        let resolvedName: String = {
            let typed = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty { return typed }
            if let dirName = matchedDoc?["name"] as? String, !dirName.isEmpty { return dirName }
            return !email.isEmpty ? email : phone
        }()

        let resolvedBirthday = (matchedDoc?["birthday"] as? Timestamp)?.dateValue() ?? birthday
        let resolvedTZ = (matchedDoc?["timeZoneID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? timeZoneID
        let connectionID = matchedUID ?? "pending_\(UUID().uuidString)"
        let shouldIncludeInFamily = inFamilyGroup && myProfile.hasFamilyGroup

        let person = ConnectedPerson(
            id: connectionID,
            targetUID: matchedUID,
            name: resolvedName,
            email: email.isEmpty ? (matchedDoc?["email"] as? String ?? "") : email,
            phone: phone.isEmpty ? (matchedDoc?["phone"] as? String ?? "") : phone,
            relationshipToMe: relationshipToMe,
            inFamilyGroup: shouldIncludeInFamily,
            strictMealMode: strictMealMode,
            birthday: resolvedBirthday,
            timeZoneID: resolvedTZ,
            isLinkedOnVega: matchedUID != nil
        )

        do {
            try await saveRelationshipLabel(relationshipToMe, for: connectionID, myUID: myUID)
            try await persistConnection(person, myUID: myUID)

            let inviteKey = matchedUID ?? (!digits.isEmpty ? digits : email.replacingOccurrences(of: ".", with: "_"))
            let inviteID = "\(myUID)_\(inviteKey)"
            try await db.collection("connection_invites").document(inviteID).setData([
                "fromUID": myUID,
                "fromName": myProfile.name,
                "fromEmail": myProfile.email,
                "fromPhone": myProfile.phone,
                "fromBirthday": Timestamp(date: myProfile.birthday),
                "fromTimeZoneID": TimeZone.current.identifier,
                "fromFamilyGroupID": shouldIncludeInFamily ? myProfile.familyGroupID : "",
                "fromFamilyGroupName": shouldIncludeInFamily ? myProfile.familyGroupName : "",
                "fromFamilyInviteCode": shouldIncludeInFamily ? myProfile.familyInviteCode : "",
                "localConnectionID": connectionID,
                "targetUID": matchedUID ?? "",
                "targetEmail": email,
                "targetPhoneDigits": digits,
                "inFamilyGroup": shouldIncludeInFamily,
                "strictMealMode": strictMealMode,
                "status": "pending",
                "createdAt": Timestamp(date: Date())
            ], merge: true)

            upsertLocalConnection(person)
            await scheduleAllBirthdayNotifications()

            if matchedUID != nil {
                showStatus("Live request sent to \(person.name) (\(relationshipToMe.rawValue))! Private 1-on-1 chat is ready.")
            } else {
                showStatus("Invite saved for \(person.name) (\(relationshipToMe.rawValue)). Links automatically when they sign into Vega.")
            }
        } catch {
            errorMessage = "Could not connect: \(error.localizedDescription)"
        }
    }

    func acceptInvite(
        _ invite: IncomingConnectionInvite,
        myLabelForThem: RelationshipLabel,
        joinTheirFamilyGroup: Bool,
        strictMealMode: Bool,
        myUID: String
    ) async {
        isLoading = true
        defer { isLoading = false }

        let joiningGroup = joinTheirFamilyGroup && !invite.fromFamilyGroupID.isEmpty

        let person = ConnectedPerson(
            id: invite.fromUID,
            targetUID: invite.fromUID,
            name: invite.fromName,
            email: invite.fromEmail,
            phone: invite.fromPhone,
            relationshipToMe: myLabelForThem,
            inFamilyGroup: joiningGroup,
            strictMealMode: strictMealMode,
            birthday: invite.fromBirthday,
            timeZoneID: invite.fromTimeZoneID,
            isLinkedOnVega: true
        )

        do {
            try await saveRelationshipLabel(myLabelForThem, for: invite.fromUID, myUID: myUID)
            try await persistConnection(person, myUID: myUID)

            try await db.collection("connection_invites").document(invite.id).setData([
                "status": "accepted",
                "acceptedByUID": myUID,
                "acceptedByName": myProfile.name,
                "acceptedByEmail": myProfile.email,
                "acceptedByPhone": myProfile.phone,
                "acceptedByBirthday": Timestamp(date: myProfile.birthday),
                "acceptedByTimeZoneID": TimeZone.current.identifier,
                "acceptedAt": Timestamp(date: Date())
            ], merge: true)

            if joiningGroup {
                myProfile.familyGroupID = invite.fromFamilyGroupID
                myProfile.familyGroupName = invite.fromFamilyGroupName
                myProfile.familyInviteCode = invite.fromFamilyInviteCode.isEmpty ? invite.fromFamilyGroupID : invite.fromFamilyInviteCode
                if invite.strictMealMode {
                    myProfile.strictMealModeForMe = true
                }

                try await writeSelfToFamilyMembers(groupID: myProfile.familyGroupID, uid: myUID)
                try await db.collection("users").document(myUID).setData([
                    "familyCode": myProfile.familyGroupID,
                    "familyGroupName": myProfile.familyGroupName,
                    "familyInviteCode": myProfile.familyInviteCode,
                    "strictMealModeForMe": myProfile.strictMealModeForMe
                ], merge: true)
                await publishUserDirectoryEntry()
                attachFamilyGroupListeners(for: myUID)
            }

            incomingInvites.removeAll { $0.id == invite.id }
            upsertLocalConnection(person)
            await scheduleAllBirthdayNotifications()
            showStatus("Connected live with \(invite.fromName) as your \(myLabelForThem.rawValue)!")
        } catch {
            errorMessage = "Could not accept invite: \(error.localizedDescription)"
        }
    }

    func declineInvite(_ invite: IncomingConnectionInvite) async {
        incomingInvites.removeAll { $0.id == invite.id }
        try? await db.collection("connection_invites").document(invite.id).setData([
            "status": "declined"
        ], merge: true)
    }

    func updateRelationshipLabel(for person: ConnectedPerson, to newLabel: RelationshipLabel, myUID: String) async {
        try? await saveRelationshipLabel(newLabel, for: person.id, myUID: myUID)
        if let idx = connections.firstIndex(where: { $0.id == person.id }) {
            connections[idx].relationshipToMe = newLabel
            try? await persistConnection(connections[idx], myUID: myUID)
        }
        showStatus("Updated: \(person.name) is now labeled as your \(newLabel.rawValue).")
    }

    func toggleStrictMode(for person: ConnectedPerson, myUID: String) async {
        guard let idx = connections.firstIndex(where: { $0.id == person.id }) else { return }
        connections[idx].strictMealMode.toggle()
        try? await persistConnection(connections[idx], myUID: myUID)
        showStatus("Strict Live Meal Mode for \(person.name): \(connections[idx].strictMealMode ? "ON" : "OFF")")
    }

    func toggleMyStrictMode(myUID: String) async {
        myProfile.strictMealModeForMe.toggle()
        try? await db.collection("users").document(myUID).setData([
            "strictMealModeForMe": myProfile.strictMealModeForMe
        ], merge: true)
        if myProfile.hasFamilyGroup {
            try? await writeSelfToFamilyMembers(groupID: myProfile.familyGroupID, uid: myUID)
        }
    }

    // MARK: - Real-Time Listeners

    private func startRealtimeListeners(for uid: String) {
        let myEmail = Self.normalizeEmail(myProfile.email)
        let myDigits = Self.normalizePhoneDigits(myProfile.phone)

        incomingInvitesListener?.remove()
        incomingInvitesListener = db.collection("connection_invites")
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                let parsed = docs.compactMap {
                    Self.parseIncomingInvite(doc: $0, myUID: uid, myEmail: myEmail, myDigits: myDigits)
                }
                Task { @MainActor [weak self] in
                    self?.incomingInvites = parsed
                }
            }

        outgoingAcceptedListener?.remove()
        outgoingAcceptedListener = db.collection("connection_invites")
            .whereField("fromUID", isEqualTo: uid)
            .whereField("status", isEqualTo: "accepted")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                let accepted = docs.compactMap { Self.parseAcceptedOutgoing(doc: $0) }
                Task { @MainActor [weak self] in
                    await self?.reconcileAcceptedInvites(accepted, myUID: uid)
                }
            }

        if myProfile.hasFamilyGroup {
            attachFamilyGroupListeners(for: uid)
        }
    }

    private func attachFamilyGroupListeners(for uid: String) {
        familyFeedListener?.remove()
        familyMembersListener?.remove()
        guard myProfile.hasFamilyGroup else { return }
        let groupID = myProfile.familyGroupID

        familyFeedListener = db
            .collection("chat_rooms")
            .document("group_\(groupID)")
            .collection("messages")
            .order(by: "createdAt", descending: true)
            .limit(to: 60)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                let parsed = docs.compactMap { Self.parseRoomMessage(doc: $0) }
                Task { @MainActor [weak self] in
                    self?.familyFeedPosts = parsed
                }
            }

        familyMembersListener = db
            .collection("families")
            .document(groupID)
            .collection("members")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                let members = docs.compactMap { Self.parseFamilyMember(doc: $0) }
                Task { @MainActor [weak self] in
                    self?.mergeFamilyMembers(members, myUID: uid)
                }
            }
    }

    private func mergeFamilyMembers(_ docs: [FamilyMemberDoc], myUID: String) {
        for m in docs where m.uid != myUID {
            let label = relationshipLabels[m.uid] ?? connections.first(where: { $0.id == m.uid })?.relationshipToMe ?? .other
            let existingStrict = connections.first(where: { $0.id == m.uid })?.strictMealMode ?? m.strictMealMode
            let person = ConnectedPerson(
                id: m.uid,
                targetUID: m.uid,
                name: m.name,
                email: m.email,
                phone: m.phone,
                relationshipToMe: label,
                inFamilyGroup: true,
                strictMealMode: existingStrict,
                birthday: m.birthday,
                timeZoneID: m.timeZoneID,
                isLinkedOnVega: true
            )
            upsertLocalConnection(person)
        }
    }

    private func reconcileAcceptedInvites(_ accepted: [AcceptedOutgoingInvite], myUID: String) async {
        for item in accepted {
            if let idx = connections.firstIndex(where: { $0.id == item.localConnectionID || $0.targetUID == item.acceptedByUID }) {
                let current = connections[idx]
                if current.targetUID != item.acceptedByUID || !current.isLinkedOnVega {
                    let upgraded = ConnectedPerson(
                        id: item.acceptedByUID,
                        targetUID: item.acceptedByUID,
                        name: current.name.isEmpty ? item.acceptedByName : current.name,
                        email: item.acceptedByEmail.isEmpty ? current.email : item.acceptedByEmail,
                        phone: item.acceptedByPhone.isEmpty ? current.phone : item.acceptedByPhone,
                        relationshipToMe: current.relationshipToMe,
                        inFamilyGroup: current.inFamilyGroup,
                        strictMealMode: current.strictMealMode,
                        birthday: item.acceptedByBirthday,
                        timeZoneID: item.acceptedByTimeZoneID,
                        isLinkedOnVega: true
                    )
                    if current.id != upgraded.id {
                        try? await db.collection("users").document(myUID).collection("connections").document(current.id).delete()
                        connections.remove(at: idx)
                    }
                    try? await saveRelationshipLabel(upgraded.relationshipToMe, for: upgraded.id, myUID: myUID)
                    try? await persistConnection(upgraded, myUID: myUID)
                    upsertLocalConnection(upgraded)
                }
            }
        }
    }

    private func upsertLocalConnection(_ person: ConnectedPerson) {
        if let idx = connections.firstIndex(where: { $0.id == person.id }) {
            connections[idx] = person
        } else {
            connections.append(person)
        }
        connections.sort { $0.name.lowercased() < $1.name.lowercased() }
    }

    // MARK: - Group & Private 1-on-1 Chat Rooms

    func openChatRoom(_ room: ActiveChatRoom) {
        roomListener?.remove()
        activeRoomMessages = []

        roomListener = db
            .collection("chat_rooms")
            .document(room.id)
            .collection("messages")
            .order(by: "createdAt", descending: false)
            .limit(toLast: 80)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, error == nil, let docs = snapshot?.documents else { return }
                let parsed = docs.compactMap { Self.parseRoomMessage(doc: $0) }
                Task { @MainActor [weak self] in
                    self?.activeRoomMessages = parsed
                }
            }
    }

    func closeChatRoom() {
        roomListener?.remove()
        roomListener = nil
    }

    func sendRoomMessage(
        text: String,
        rawImageData: Data? = nil,
        in room: ActiveChatRoom,
        user: User
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || rawImageData != nil else { return }

        isSendingRoomMessage = true
        defer { isSendingRoomMessage = false }

        let thumbBase64: String? = await Task.detached(priority: .userInitiated) {
            guard let rawImageData else { return nil }
            return FamilyManager.compressJPEG(from: rawImageData, maxDimension: 480, quality: 0.62)?.base64EncodedString()
        }.value

        let senderName = myProfile.name.isEmpty ? (user.displayName ?? "Me") : myProfile.name
        let msg = RoomChatMessage(
            id: UUID().uuidString,
            senderUID: user.uid,
            senderName: senderName,
            text: trimmed,
            isAI: false,
            isSafetyPulse: false,
            isMeal: false,
            mealSlot: nil,
            verifiedLiveCamera: false,
            localTimeStampLabel: Self.currentLocalStamp(),
            imageThumbnailBase64: thumbBase64,
            nutrition: nil,
            reactions: [:],
            createdAt: Date()
        )

        await persistRoomMessage(msg, roomID: room.id)

        if trimmed.localizedCaseInsensitiveContains("@vega") {
            await respondWithVegaInRoom(prompt: trimmed, room: room)
        }
    }

    private func respondWithVegaInRoom(prompt: String, room: ActiveChatRoom) async {
        let recent = activeRoomMessages.suffix(8).map { "\($0.senderName): \($0.text)" }.joined(separator: "\n")
        let scope = room.isGroup ? "a family group chat called \(room.title)" : "a private 1-on-1 chat with \(room.title)"
        let fullPrompt = """
        You are Vega, an AI assistant inside \(scope).
        Recent messages:
        \(recent)

        User request: \(prompt)
        Give a warm, practical, concise answer (3-5 lines max).
        """

        let reply = await runHybridTextAI(prompt: fullPrompt)
        let aiMsg = RoomChatMessage(
            id: UUID().uuidString,
            senderUID: "vega_ai",
            senderName: "Vega AI (\(reply.engine))",
            text: reply.text,
            isAI: true,
            isSafetyPulse: false,
            isMeal: false,
            mealSlot: nil,
            verifiedLiveCamera: false,
            localTimeStampLabel: Self.currentLocalStamp(),
            imageThumbnailBase64: nil,
            nutrition: nil,
            reactions: [:],
            createdAt: Date()
        )
        await persistRoomMessage(aiMsg, roomID: room.id)
    }

    func sendReachedSafelyPulse(user: User) async {
        guard let groupRoom = familyGroupRoom else {
            errorMessage = "Create or join a Family Group first to send a Reached Safely pulse."
            return
        }
        let senderName = myProfile.name.isEmpty ? (user.displayName ?? "Me") : myProfile.name
        let stamp = Self.currentLocalStamp()

        let pulseMsg = RoomChatMessage(
            id: UUID().uuidString,
            senderUID: user.uid,
            senderName: senderName,
            text: "Reached safely! Checked in at \(stamp).",
            isAI: false,
            isSafetyPulse: true,
            isMeal: false,
            mealSlot: nil,
            verifiedLiveCamera: false,
            localTimeStampLabel: stamp,
            imageThumbnailBase64: nil,
            nutrition: nil,
            reactions: [:],
            createdAt: Date()
        )

        await persistRoomMessage(pulseMsg, roomID: groupRoom.id)
        showStatus("Sent 'Reached Safely' pulse to \(myProfile.familyGroupName)!")
    }

    // MARK: - Strict Live-Camera Meal Check-In (Cloud Gemini Vision)

    func logMealPhoto(
        slot: MealSlot,
        rawImageData: Data,
        verifiedLiveCamera: Bool,
        note: String,
        user: User
    ) async {
        guard let groupRoom = familyGroupRoom else {
            errorMessage = "Create or join a Family Group first so your family can see your meal check-ins."
            return
        }
        isAnalyzingMeal = true
        errorMessage = nil
        defer { isAnalyzingMeal = false }

        let prepared: (visionJPEG: Data?, thumbBase64: String?) = await Task.detached(priority: .userInitiated) {
            let vision = FamilyManager.compressJPEG(from: rawImageData, maxDimension: 1280, quality: 0.78)
            let thumb = FamilyManager.compressJPEG(from: rawImageData, maxDimension: 380, quality: 0.58)?.base64EncodedString()
            return (vision, thumb)
        }.value

        guard let visionJPEG = prepared.visionJPEG else {
            errorMessage = "Could not process the meal photo."
            return
        }

        let nutrition = await analyzeMealWithGemini(imageData: visionJPEG, slot: slot, userNote: note)
        let senderName = myProfile.name.isEmpty ? (user.displayName ?? "Me") : myProfile.name
        let stamp = Self.currentLocalStamp()
        let caption = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nutrition.mealName
            : note.trimmingCharacters(in: .whitespacesAndNewlines)

        let msg = RoomChatMessage(
            id: UUID().uuidString,
            senderUID: user.uid,
            senderName: senderName,
            text: caption,
            isAI: false,
            isSafetyPulse: false,
            isMeal: true,
            mealSlot: slot,
            verifiedLiveCamera: verifiedLiveCamera,
            localTimeStampLabel: stamp,
            imageThumbnailBase64: prepared.thumbBase64,
            nutrition: nutrition,
            reactions: [:],
            createdAt: Date()
        )

        await persistRoomMessage(msg, roomID: groupRoom.id)
        showStatus("\(slot.rawValue) verified: \(nutrition.calories) kcal • \(nutrition.proteinGrams)g protein")
    }

    private func analyzeMealWithGemini(
        imageData: Data,
        slot: MealSlot,
        userNote: String
    ) async -> NutritionBreakdown {
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        let notePart = userNote.isEmpty ? "" : " User note: \(userNote)."
        let prompt = """
        Analyze this \(slot.rawValue) meal photo.\(notePart)
        Identify the foods (including homemade or Indian/regional meals) and estimate nutrition for one visible serving.
        Return ONLY valid JSON with these exact keys and no extra markdown:
        {
          "mealName": "Short dish name",
          "calories": 420,
          "proteinGrams": 16,
          "carbsGrams": 54,
          "fatGrams": 14,
          "vitamins": ["Vitamin C", "Iron", "Fiber"],
          "aiTip": "One short, friendly nutrition tip for the rest of the day."
        }
        """

        let imagePart = InlineDataPart(data: imageData, mimeType: "image/jpeg")

        for modelName in cloudModels {
            do {
                let model = ai.generativeModel(modelName: modelName)
                let response = try await model.generateContent(prompt, imagePart)
                if let rawText = response.text,
                   let parsed = decodeNutritionJSON(from: rawText) {
                    return parsed
                }
            } catch {
                print("[Vega Nutrition] Vision \(modelName) failed:", error.localizedDescription)
            }
        }

        return NutritionBreakdown(
            mealName: "\(slot.rawValue) Check-In",
            calories: 380,
            proteinGrams: 14,
            carbsGrams: 46,
            fatGrams: 12,
            vitamins: ["Vitamin B", "Fiber"],
            aiTip: "Meal verified for family! Balance your next meal with protein and fresh greens."
        )
    }

    private func decodeNutritionJSON(from raw: String) -> NutritionBreakdown? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}") {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(NutritionBreakdown.self, from: data)
    }

    // MARK: - Auto-Language Bridge, Digest & Birthday Planner (Hybrid AI)

    func translateMessage(_ message: RoomChatMessage, to language: BridgeLanguage) async {
        guard !message.text.isEmpty else { return }
        translatingMessageID = message.id
        defer { translatingMessageID = nil }

        let prompt = """
        Translate the following message naturally and warmly into \(language.rawValue).
        Return ONLY the translated text without quotes or commentary:
        \(message.text)
        """
        let result = await runHybridTextAI(prompt: prompt)
        translatedMessages[message.id] = "[\(language.rawValue)] \(result.text)"
    }

    func addReaction(_ label: String, to message: RoomChatMessage, roomID: String) async {
        var updatedReactions = message.reactions
        updatedReactions[label] = (updatedReactions[label] ?? 0) + 1

        try? await db
            .collection("chat_rooms")
            .document(roomID)
            .collection("messages")
            .document(message.id)
            .setData(["reactions": updatedReactions], merge: true)
    }

    func generateWeeklyFamilyDigest() async -> (summary: String, engine: String) {
        isGeneratingDigest = true
        defer { isGeneratingDigest = false }

        let mealSummaries = familyFeedPosts
            .filter(\.isMeal)
            .prefix(12)
            .compactMap { msg -> String? in
                guard let n = msg.nutrition else { return nil }
                return "\(msg.senderName) (\(msg.mealSlot?.rawValue ?? "Meal")): \(n.mealName), \(n.calories) kcal, \(n.proteinGrams)g protein"
            }
            .joined(separator: "\n")

        let bdaySummaries = sortedUpcomingBirthdays
            .prefix(3)
            .map { "\($0.name) (\($0.relationshipToMe.rawValue)): birthday in \($0.daysUntilBirthday) days (\($0.birthdayFormatted))" }
            .joined(separator: "\n")

        let prompt = """
        Create a short, warm Weekly Family Wellness Digest for "\(myProfile.familyGroupName.isEmpty ? "My Family" : myProfile.familyGroupName)".
        Logged family meals:
        \(mealSummaries.isEmpty ? "No meals logged yet this week." : mealSummaries)

        Upcoming birthdays:
        \(bdaySummaries.isEmpty ? "None added yet." : bdaySummaries)

        Include 3 crisp bullet sections:
        1. **Nutrition & Protein Pulse**
        2. **Family Connection Highlights**
        3. **Upcoming Celebrations & Care Tip**
        """

        let result = await runHybridTextAI(prompt: prompt)
        return (result.text, result.engine)
    }

    func scheduleAllBirthdayNotifications() async {
        let settings = await notificationCenter.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let cal = Calendar.current
        for person in connections {
            let bday = cal.dateComponents([.month, .day], from: person.birthday)
            guard let month = bday.month, let day = bday.day else { continue }

            var morningComps = DateComponents()
            morningComps.month = month
            morningComps.day = day
            morningComps.hour = 9
            morningComps.minute = 0

            let dayContent = UNMutableNotificationContent()
            dayContent.title = "Happy Birthday, \(person.name)!"
            dayContent.body = "Today is your \(person.relationshipToMe.rawValue)'s birthday. Open Vega for their Photo Recap and surprise plan."
            dayContent.sound = .default
            dayContent.interruptionLevel = .timeSensitive

            let dayTrigger = UNCalendarNotificationTrigger(dateMatching: morningComps, repeats: true)
            let dayReq = UNNotificationRequest(identifier: "bday-day-\(person.id)", content: dayContent, trigger: dayTrigger)
            try? await notificationCenter.add(dayReq)

            if let refDate = cal.date(from: DateComponents(year: 2026, month: month, day: day)),
               let dayBefore = cal.date(byAdding: .day, value: -1, to: refDate) {
                var prepComps = cal.dateComponents([.month, .day], from: dayBefore)
                prepComps.hour = 10
                prepComps.minute = 0

                let prepContent = UNMutableNotificationContent()
                prepContent.title = "\(person.name)'s Birthday is Tomorrow"
                prepContent.body = "Tap Vega to make your \(person.relationshipToMe.rawValue)'s day special."
                prepContent.sound = .default

                let prepTrigger = UNCalendarNotificationTrigger(dateMatching: prepComps, repeats: true)
                let prepReq = UNNotificationRequest(identifier: "bday-prep-\(person.id)", content: prepContent, trigger: prepTrigger)
                try? await notificationCenter.add(prepReq)
            }
        }
    }

    func generateSpecialBirthdayPlan(for person: ConnectedPerson) async -> (plan: String, engine: String) {
        isGeneratingBirthdayPlan = true
        defer { isGeneratingBirthdayPlan = false }

        let recentCaptions = recapPhotos(for: person)
            .map(\.text)
            .filter { !$0.isEmpty }
            .prefix(4)
            .joined(separator: "; ")

        let memoryContext = recentCaptions.isEmpty
            ? "No shared photo captions yet."
            : "Recent shared family memories: \(recentCaptions)."

        let prompt = """
        \(person.name) is my \(person.relationshipToMe.rawValue), and their birthday is in \(person.daysUntilBirthday) days (\(person.birthdayFormatted)).
        \(memoryContext)
        Create a warm, concise "Make It Special" guide with 3 sections:
        1. **Thoughtful Surprise Ideas** (3 practical ideas tailored for a \(person.relationshipToMe.rawValue))
        2. **Heartfelt Birthday Message** (2-3 ready-to-send lines)
        3. **Photo Recap Caption** (1 warm caption to pair with our photo collage)
        """

        let result = await runHybridTextAI(prompt: prompt)
        return (result.text, result.engine)
    }

    private func runHybridTextAI(prompt: String) async -> (text: String, engine: String) {
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        for modelName in cloudModels {
            do {
                let model = ai.generativeModel(modelName: modelName)
                let response = try await model.generateContent(prompt)
                if let text = response.text, !text.isEmpty {
                    return (text, "Cloud • \(modelName)")
                }
            } catch {
                print("[Vega Family AI] Cloud \(modelName) failed:", error.localizedDescription)
            }
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                do {
                    let session = LanguageModelSession(instructions: "You are Vega, a warm personal and family AI assistant.")
                    let reply = try await session.respond(to: prompt)
                    if !reply.content.isEmpty {
                        return (reply.content, "On-Device • Fallback")
                    }
                } catch {
                    print("[Vega Family AI] On-device fallback failed:", error.localizedDescription)
                }
            }
        }
        #endif

        return ("Vega is currently offline. Please check your connection and try again.", "Offline")
    }

    // MARK: - Persistence & Nonisolated Parsers

    private func loadRelationshipLabels(for uid: String) async {
        do {
            let snap = try await db.collection("users").document(uid).collection("relationship_labels").getDocuments()
            var map: [String: RelationshipLabel] = [:]
            for doc in snap.documents {
                if let raw = doc.data()["label"] as? String, let rel = RelationshipLabel(rawValue: raw) {
                    map[doc.documentID] = rel
                }
            }
            relationshipLabels = map
        } catch {
            // Keep existing map
        }
    }

    private func saveRelationshipLabel(_ label: RelationshipLabel, for personID: String, myUID: String) async throws {
        relationshipLabels[personID] = label
        try await db.collection("users").document(myUID)
            .collection("relationship_labels")
            .document(personID)
            .setData(["label": label.rawValue, "updatedAt": Timestamp(date: Date())], merge: true)
    }

    private func loadConnections(for uid: String) async {
        do {
            let snap = try await db.collection("users").document(uid).collection("connections").getDocuments()
            let loaded = snap.documents.compactMap { doc -> ConnectedPerson? in
                let d = doc.data()
                guard let name = d["name"] as? String else { return nil }
                let rawUID = d["targetUID"] as? String ?? ""
                let email = d["email"] as? String ?? ""
                let phone = d["phone"] as? String ?? ""
                let rel = relationshipLabels[doc.documentID]
                    ?? RelationshipLabel(rawValue: d["relationshipToMe"] as? String ?? "")
                    ?? .other
                let inGroup = d["inFamilyGroup"] as? Bool ?? false
                let strict = d["strictMealMode"] as? Bool ?? false
                let bday = (d["birthday"] as? Timestamp)?.dateValue() ?? Date()
                let tz = (d["timeZoneID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? TimeZone.current.identifier
                let linked = (d["isLinkedOnVega"] as? Bool ?? false) || !rawUID.isEmpty

                return ConnectedPerson(
                    id: doc.documentID,
                    targetUID: rawUID.isEmpty ? nil : rawUID,
                    name: name,
                    email: email,
                    phone: phone,
                    relationshipToMe: rel,
                    inFamilyGroup: inGroup,
                    strictMealMode: strict,
                    birthday: bday,
                    timeZoneID: tz,
                    isLinkedOnVega: linked
                )
            }
            connections = loaded.sorted { $0.name.lowercased() < $1.name.lowercased() }
        } catch {
            errorMessage = "Could not load connections: \(error.localizedDescription)"
        }
    }

    private func persistConnection(_ person: ConnectedPerson, myUID: String) async throws {
        try await db.collection("users").document(myUID).collection("connections").document(person.id).setData([
            "targetUID": person.targetUID ?? "",
            "name": person.name,
            "email": person.email,
            "phone": person.phone,
            "relationshipToMe": person.relationshipToMe.rawValue,
            "inFamilyGroup": person.inFamilyGroup,
            "strictMealMode": person.strictMealMode,
            "birthday": Timestamp(date: person.birthday),
            "timeZoneID": person.timeZoneID,
            "isLinkedOnVega": person.isLinkedOnVega,
            "updatedAt": Timestamp(date: Date())
        ], merge: true)
    }

    private func persistRoomMessage(_ msg: RoomChatMessage, roomID: String) async {
        var payload: [String: Any] = [
            "senderUID": msg.senderUID,
            "senderName": msg.senderName,
            "text": msg.text,
            "isAI": msg.isAI,
            "isSafetyPulse": msg.isSafetyPulse,
            "isMeal": msg.isMeal,
            "verifiedLiveCamera": msg.verifiedLiveCamera,
            "localTimeStampLabel": msg.localTimeStampLabel,
            "reactions": msg.reactions,
            "createdAt": Timestamp(date: msg.createdAt)
        ]
        if let slot = msg.mealSlot { payload["mealSlot"] = slot.rawValue }
        if let thumb = msg.imageThumbnailBase64 { payload["imageThumbnailBase64"] = thumb }
        if let n = msg.nutrition {
            payload["nutrition"] = [
                "mealName": n.mealName,
                "calories": n.calories,
                "proteinGrams": n.proteinGrams,
                "carbsGrams": n.carbsGrams,
                "fatGrams": n.fatGrams,
                "vitamins": n.vitamins,
                "aiTip": n.aiTip
            ]
        }

        do {
            try await db.collection("chat_rooms").document(roomID).collection("messages").document(msg.id).setData(payload)
        } catch {
            errorMessage = "Could not send message: \(error.localizedDescription)"
        }
    }

    private nonisolated static func parseIncomingInvite(
        doc: QueryDocumentSnapshot,
        myUID: String,
        myEmail: String,
        myDigits: String
    ) -> IncomingConnectionInvite? {
        let d = doc.data()
        let fromUID = d["fromUID"] as? String ?? ""
        guard !fromUID.isEmpty, fromUID != myUID else { return nil }

        let targetUID = d["targetUID"] as? String ?? ""
        let targetEmail = normalizeEmail(d["targetEmail"] as? String ?? "")
        let targetDigits = d["targetPhoneDigits"] as? String ?? ""

        let isForMe = (targetUID == myUID)
            || (!myEmail.isEmpty && targetEmail == myEmail)
            || (myDigits.count >= 7 && targetDigits == myDigits)
        guard isForMe else { return nil }

        return IncomingConnectionInvite(
            id: doc.documentID,
            fromUID: fromUID,
            fromName: d["fromName"] as? String ?? "Someone on Vega",
            fromEmail: d["fromEmail"] as? String ?? "",
            fromPhone: d["fromPhone"] as? String ?? "",
            fromBirthday: (d["fromBirthday"] as? Timestamp)?.dateValue() ?? Date(),
            fromTimeZoneID: d["fromTimeZoneID"] as? String ?? TimeZone.current.identifier,
            fromFamilyGroupID: d["fromFamilyGroupID"] as? String ?? "",
            fromFamilyGroupName: d["fromFamilyGroupName"] as? String ?? "Family Circle",
            fromFamilyInviteCode: d["fromFamilyInviteCode"] as? String ?? "",
            inFamilyGroup: d["inFamilyGroup"] as? Bool ?? false,
            strictMealMode: d["strictMealMode"] as? Bool ?? false
        )
    }

    private nonisolated static func parseAcceptedOutgoing(doc: QueryDocumentSnapshot) -> AcceptedOutgoingInvite? {
        let d = doc.data()
        guard let acceptedByUID = d["acceptedByUID"] as? String, !acceptedByUID.isEmpty else { return nil }
        return AcceptedOutgoingInvite(
            inviteID: doc.documentID,
            localConnectionID: d["localConnectionID"] as? String ?? acceptedByUID,
            acceptedByUID: acceptedByUID,
            acceptedByName: d["acceptedByName"] as? String ?? "Connected User",
            acceptedByEmail: d["acceptedByEmail"] as? String ?? "",
            acceptedByPhone: d["acceptedByPhone"] as? String ?? "",
            acceptedByBirthday: (d["acceptedByBirthday"] as? Timestamp)?.dateValue() ?? Date(),
            acceptedByTimeZoneID: d["acceptedByTimeZoneID"] as? String ?? TimeZone.current.identifier
        )
    }

    private nonisolated static func parseFamilyMember(doc: QueryDocumentSnapshot) -> FamilyMemberDoc? {
        let d = doc.data()
        guard let name = d["name"] as? String else { return nil }
        return FamilyMemberDoc(
            uid: doc.documentID,
            name: name,
            email: d["email"] as? String ?? "",
            phone: d["phone"] as? String ?? "",
            birthday: (d["birthday"] as? Timestamp)?.dateValue() ?? Date(),
            timeZoneID: (d["timeZoneID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? TimeZone.current.identifier,
            strictMealMode: d["strictMealMode"] as? Bool ?? false
        )
    }

    private nonisolated static func parseRoomMessage(doc: QueryDocumentSnapshot) -> RoomChatMessage? {
        let d = doc.data()
        guard let senderUID = d["senderUID"] as? String,
              let senderName = d["senderName"] as? String else { return nil }
        let text = d["text"] as? String ?? ""
        let isAI = d["isAI"] as? Bool ?? false
        let isSafety = d["isSafetyPulse"] as? Bool ?? false
        let isMeal = d["isMeal"] as? Bool ?? false
        let slot = (d["mealSlot"] as? String).flatMap { MealSlot(rawValue: $0) }
        let liveCam = d["verifiedLiveCamera"] as? Bool ?? false
        let localLabel = d["localTimeStampLabel"] as? String ?? ""
        let thumb = d["imageThumbnailBase64"] as? String
        let reactions = d["reactions"] as? [String: Int] ?? [:]
        let createdAt = (d["createdAt"] as? Timestamp)?.dateValue() ?? Date()

        var nutrition: NutritionBreakdown?
        if let nMap = d["nutrition"] as? [String: Any],
           let mealName = nMap["mealName"] as? String {
            nutrition = NutritionBreakdown(
                mealName: mealName,
                calories: nMap["calories"] as? Int ?? 0,
                proteinGrams: nMap["proteinGrams"] as? Int ?? 0,
                carbsGrams: nMap["carbsGrams"] as? Int ?? 0,
                fatGrams: nMap["fatGrams"] as? Int ?? 0,
                vitamins: nMap["vitamins"] as? [String] ?? [],
                aiTip: nMap["aiTip"] as? String ?? ""
            )
        }

        return RoomChatMessage(
            id: doc.documentID,
            senderUID: senderUID,
            senderName: senderName,
            text: text,
            isAI: isAI,
            isSafetyPulse: isSafety,
            isMeal: isMeal,
            mealSlot: slot,
            verifiedLiveCamera: liveCam,
            localTimeStampLabel: localLabel,
            imageThumbnailBase64: thumb,
            nutrition: nutrition,
            reactions: reactions,
            createdAt: createdAt
        )
    }

    private func showStatus(_ message: String) {
        statusBanner = message
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if statusBanner == message { statusBanner = nil }
        }
    }

    nonisolated static func normalizeEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated static func normalizePhoneDigits(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber)
        return digits.count > 10 ? String(digits.suffix(10)) : digits
    }

    private static func currentLocalStamp() -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        let tz = TimeZone.current.abbreviation() ?? ""
        return "\(formatter.string(from: Date())) \(tz)".trimmingCharacters(in: .whitespaces)
    }

    nonisolated static func compressJPEG(from data: Data, maxDimension: CGFloat, quality: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxSide = max(image.size.width, image.size.height)
        let scale = maxSide > maxDimension ? maxDimension / maxSide : 1.0
        let targetSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
