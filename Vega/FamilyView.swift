//
//  FamilyView.swift
//  Vega
//
//  Created by Niv Patel on 27/11/26.
//

import SwiftUI
import UIKit
import PhotosUI
import FirebaseAuth

struct FamilyView: View {
    @ObservedObject var family: FamilyManager
    let user: User

    @State private var showingAddConnection = false
    @State private var showingCreateOrJoinFamily = false
    @State private var showingDigest = false
    @State private var activeMealSlot: MealSlot?
    @State private var activeChatRoom: ActiveChatRoom?
    @State private var selectedBirthdayPerson: ConnectedPerson?
    @State private var editingRolePerson: ConnectedPerson?
    @State private var acceptingInvite: IncomingConnectionInvite?
    @State private var copiedCode = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            Group {
                if !family.myProfile.isSetupComplete {
                    FamilyProfileSetupView(family: family, user: user)
                } else {
                    dashboardScroll
                }
            }
            .background(pearlBackground)
            .navigationTitle(family.myProfile.hasFamilyGroup ? family.myProfile.familyGroupName : "Vega Connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if family.myProfile.isSetupComplete {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showingCreateOrJoinFamily = true
                        } label: {
                            Image(systemName: family.myProfile.hasFamilyGroup ? "house.fill" : "house.badge.plus")
                                .foregroundStyle(skyAccent)
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingAddConnection = true
                        } label: {
                            Label("Add", systemImage: "person.badge.plus")
                                .foregroundStyle(pistachioAccent)
                        }
                    }
                }
            }
            .sheet(isPresented: $showingAddConnection) {
                AddConnectionSheet(family: family, myUID: user.uid)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingCreateOrJoinFamily) {
                CreateOrJoinFamilySheet(family: family, user: user)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $acceptingInvite) { invite in
                AcceptInviteSheet(invite: invite, family: family, myUID: user.uid)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingRolePerson) { person in
                EditRelationshipLabelSheet(person: person, family: family, myUID: user.uid)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $activeMealSlot) { slot in
                LogMealCameraSheet(
                    slot: slot,
                    strictRequired: family.myProfile.strictMealModeForMe,
                    family: family,
                    user: user
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $selectedBirthdayPerson) { person in
                BirthdaySpecialSheet(person: person, family: family)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingDigest) {
                WeeklyDigestSheet(family: family)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $activeChatRoom) { room in
                RoomChatSheet(room: room, family: family, user: user)
            }
        }
        .preferredColorScheme(.light)
    }

    private var dashboardScroll: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(pistachioAccent)
                    Text("FOR YOURS • Family Group & Private 1-on-1 rooms stay isolated from personal AI")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if let status = family.statusBanner {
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

                if let error = family.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.red.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Live Abroad Timezone & Meal Ring Presence Strip
                livePresenceStrip

                if !family.incomingInvites.isEmpty {
                    incomingInvitesSection
                }

                familyGroupSection

                if family.myProfile.hasFamilyGroup {
                    quickActionsRow
                    dailyMealCheckInCard
                }

                peopleDirectorySection

                if !family.sortedUpcomingBirthdays.isEmpty {
                    birthdaysStripCard
                }

                if family.myProfile.hasFamilyGroup {
                    sharedMemoriesFeed
                }
            }
            .padding(16)
        }
    }

    private var livePresenceStrip: some View {
        let myMealsCount = family.loggedSlotsToday(for: user.uid).count
        let myClock = Date().formatted(date: .omitted, time: .shortened)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Live Circle & Timezones", systemImage: "globe.asia.australia.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(family.connections.count + 1) in circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(pistachioAccent)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    // Self Avatar Pill
                    presenceAvatarBubble(
                        initial: String((family.myProfile.name.isEmpty ? "M" : family.myProfile.name).prefix(1)).uppercased(),
                        name: "You",
                        subtitle: myClock,
                        mealCount: myMealsCount,
                        isDaytime: true,
                        tint: skyAccent,
                        showRing: family.myProfile.hasFamilyGroup
                    )

                    ForEach(family.connections) { person in
                        let count = person.targetUID.map { family.loggedSlotsToday(for: $0).count } ?? 0
                        Button {
                            activeChatRoom = family.privateRoom(for: person, myUID: user.uid)
                        } label: {
                            presenceAvatarBubble(
                                initial: String(person.name.prefix(1)).uppercased(),
                                name: person.name.split(separator: " ").first.map(String.init) ?? person.name,
                                subtitle: "\(person.localClockString) \(person.shortTimeZoneAbbr)",
                                mealCount: count,
                                isDaytime: person.isDaytimeLocally,
                                tint: person.inFamilyGroup ? pistachioAccent : .purple,
                                showRing: person.inFamilyGroup
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Quick Add Circle Button
                    Button {
                        showingAddConnection = true
                    } label: {
                        VStack(spacing: 6) {
                            Circle()
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4]))
                                .foregroundStyle(skyAccent.opacity(0.6))
                                .frame(width: 54, height: 54)
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.headline)
                                        .foregroundStyle(skyAccent)
                                )
                            Text("Add")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(skyAccent)
                            Text("Email/Phone")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 68)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private func presenceAvatarBubble(
        initial: String,
        name: String,
        subtitle: String,
        mealCount: Int,
        isDaytime: Bool,
        tint: Color,
        showRing: Bool
    ) -> some View {
        let progress = min(1.0, Double(mealCount) / 3.0)

        return VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    if showRing {
                        Circle()
                            .stroke(Color.gray.opacity(0.15), lineWidth: 3.5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }

                    Circle()
                        .fill(tint.opacity(0.14))
                        .frame(width: 46, height: 46)
                        .overlay(
                            Text(initial)
                                .font(.headline)
                                .foregroundStyle(tint)
                        )
                }
                .frame(width: 56, height: 56)

                Image(systemName: isDaytime ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isDaytime ? .orange : .indigo)
                    .padding(4)
                    .background(Color.white)
                    .clipShape(Circle())
                    .shadow(color: Color.black.opacity(0.1), radius: 2, y: 1)
            }

            Text(name)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(subtitle)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 72)
    }

    private var incomingInvitesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Live Connection Requests", systemImage: "person.crop.circle.badge.questionmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(skyAccent)

            ForEach(family.incomingInvites) { invite in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(invite.fromName)
                            .font(.subheadline.weight(.bold))
                        Text(invite.fromEmail.isEmpty ? invite.fromPhone : invite.fromEmail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(invite.inFamilyGroup ? "Invited you to \(invite.fromFamilyGroupName)" : "Wants a private 1-on-1 connection")
                            .font(.caption2)
                            .foregroundStyle(pistachioAccent)
                    }
                    Spacer()
                    Button("Accept") {
                        acceptingInvite = invite
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(pistachioAccent)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())

                    Button {
                        Task { await family.declineInvite(invite) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                            .padding(8)
                            .background(pearlBackground)
                            .clipShape(Circle())
                    }
                }
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(skyAccent.opacity(0.32), lineWidth: 1)
                )
            }
        }
    }

    private var familyGroupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let groupRoom = family.familyGroupRoom {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Family Group")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(family.myProfile.familyGroupName)
                            .font(.headline)
                    }
                    Spacer()
                    Button {
                        UIPasteboard.general.string = family.myProfile.familyInviteCode
                        copiedCode = true
                        Task {
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            copiedCode = false
                        }
                    } label: {
                        Label(
                            copiedCode ? "Copied" : "Code: \(family.myProfile.familyInviteCode)",
                            systemImage: copiedCode ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(pearlBackground)
                        .foregroundStyle(copiedCode ? pistachioAccent : skyAccent)
                        .clipShape(Capsule())
                    }
                }

                Button {
                    activeChatRoom = groupRoom
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(skyAccent.opacity(0.16))
                            .frame(width: 44, height: 44)
                            .overlay(Image(systemName: "person.3.fill").foregroundStyle(skyAccent))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Open Family Group Chat")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("Shared Memories • Type @Vega • Gujarati/Hindi/English Translate")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(pearlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Create or Join a Family")
                        .font(.headline)
                    Text("Create your Family Group for shared meals, memories, and 3rd-alarm medicine escalation—or join an existing family with a 6-digit code or Gmail/Phone invite.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        showingCreateOrJoinFamily = true
                    } label: {
                        Label("Create or Join Family Group", systemImage: "house.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(skyAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private var quickActionsRow: some View {
        HStack(spacing: 10) {
            Button {
                Task { await family.sendReachedSafelyPulse(user: user) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                    Text("Reached Safely")
                        .font(.caption.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(pistachioAccent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                showingDigest = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                    Text("Weekly Digest")
                        .font(.caption.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(skyAccent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var peopleDirectorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Family, Partner & Friends")
                    .font(.headline)
                Spacer()
                Button("+ Add by Gmail / Phone") {
                    showingAddConnection = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(skyAccent)
            }

            if family.connections.isEmpty {
                Text("Connect with your Mother, Father, Sister, Partner, or Friends using their Gmail or Phone Number. You only label who THEY are to you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(family.connections) { person in
                    connectionRow(person)
                }
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private func connectionRow(_ person: ConnectedPerson) -> some View {
        let mealCount = person.targetUID.map { family.loggedSlotsToday(for: $0).count } ?? 0

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill((person.inFamilyGroup ? pistachioAccent : skyAccent).opacity(0.16))
                    .frame(width: 42, height: 42)
                    .overlay(
                        Text(String(person.name.prefix(1)).uppercased())
                            .font(.headline)
                            .foregroundStyle(person.inFamilyGroup ? pistachioAccent : skyAccent)
                    )
                    .onTapGesture {
                        activeChatRoom = family.privateRoom(for: person, myUID: user.uid)
                    }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(person.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)

                        Button {
                            editingRolePerson = person
                        } label: {
                            Text(person.relationshipToMe.rawValue)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.white)
                                .foregroundStyle(skyAccent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        if !person.inFamilyGroup {
                            Text("Private 1-on-1")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.purple.opacity(0.12))
                                .foregroundStyle(.purple)
                                .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 8) {
                        Label(
                            "\(person.localClockString) \(person.shortTimeZoneAbbr)",
                            systemImage: person.isDaytimeLocally ? "sun.max.fill" : "moon.stars.fill"
                        )
                        .font(.caption2)
                        .foregroundStyle(person.isDaytimeLocally ? .orange : .indigo)

                        if person.inFamilyGroup {
                            Text("• Meals \(mealCount)/3")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(mealCount >= 2 ? pistachioAccent : .secondary)
                        }

                        Text(person.isLinkedOnVega ? "• Live" : "• Invited")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(person.isLinkedOnVega ? pistachioAccent : .secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    activeChatRoom = family.privateRoom(for: person, myUID: user.uid)
                }

                Spacer()

                Button {
                    activeChatRoom = family.privateRoom(for: person, myUID: user.uid)
                } label: {
                    Image(systemName: "bubble.left.fill")
                        .font(.subheadline)
                        .foregroundStyle(skyAccent)
                        .padding(8)
                }
                .buttonStyle(.plain)
            }

            HStack {
                if person.inFamilyGroup {
                    Button {
                        Task { await family.toggleStrictMode(for: person, myUID: user.uid) }
                    } label: {
                        Label(
                            person.strictMealMode ? "Strict Live Meal Proof: ON" : "Strict Meal Mode: OFF",
                            systemImage: person.strictMealMode ? "camera.fill" : "camera"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(person.strictMealMode ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        editingRolePerson = person
                    } label: {
                        Label("Edit Relation", systemImage: "tag.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    selectedBirthdayPerson = person
                } label: {
                    Label("B'day \(person.birthdayFormatted)", systemImage: "gift.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(pistachioAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(10)
        .background(pearlBackground.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var dailyMealCheckInCard: some View {
        let logged = family.loggedSlotsToday(for: user.uid)
        let meals = family.todayMeals(for: user.uid)
        let totals = family.todayTotals(for: user.uid)
        let carbsTotal = meals.compactMap { $0.nutrition?.carbsGrams }.reduce(0, +)
        let fatTotal = meals.compactMap { $0.nutrition?.fatGrams }.reduce(0, +)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Daily Meal Check-Ins")
                            .font(.subheadline.weight(.bold))
                        if family.myProfile.strictMealModeForMe {
                            Text("STRICT LIVE CAM")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18))
                                .foregroundStyle(.orange)
                                .clipShape(Capsule())
                        }
                    }
                    Text("Cloud Gemini Vision logs calories, protein & vitamins for family")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await family.toggleMyStrictMode(myUID: user.uid) }
                } label: {
                    Text(family.myProfile.strictMealModeForMe ? "Strict: ON" : "Strict: OFF")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(family.myProfile.strictMealModeForMe ? Color.orange.opacity(0.16) : pearlBackground)
                        .foregroundStyle(family.myProfile.strictMealModeForMe ? .orange : .secondary)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 8) {
                ForEach(MealSlot.allCases) { slot in
                    let isDone = logged.contains(slot)
                    Button {
                        activeMealSlot = slot
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : slot.icon)
                                .font(.title3)
                                .foregroundStyle(isDone ? pistachioAccent : skyAccent)
                            Text(slot.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(isDone ? "Verified" : (family.myProfile.strictMealModeForMe ? "Live Cam" : "Add Photo"))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(isDone ? pistachioAccent : .orange)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(isDone ? pistachioAccent.opacity(0.1) : pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isDone ? pistachioAccent.opacity(0.4) : Color.gray.opacity(0.15), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Visual Daily Macro Progress Bars
            if totals.calories > 0 || totals.protein > 0 {
                VStack(spacing: 8) {
                    MacroGoalProgressRow(
                        label: "Calories",
                        valueText: "\(totals.calories) / 2000 kcal",
                        progress: min(1.0, Double(totals.calories) / 2000.0),
                        color: .orange
                    )
                    MacroGoalProgressRow(
                        label: "Protein",
                        valueText: "\(totals.protein) / 60g",
                        progress: min(1.0, Double(totals.protein) / 60.0),
                        color: pistachioAccent
                    )
                    HStack(spacing: 12) {
                        Label("Carbs: \(carbsTotal)g", systemImage: "leaf.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(skyAccent)
                        Label("Healthy Fats: \(fatTotal)g", systemImage: "drop.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.purple)
                        Spacer()
                    }
                    .padding(.top, 2)
                }
                .padding(10)
                .background(pearlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private var birthdaysStripCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Upcoming Birthdays & Photo Recaps", systemImage: "gift.fill")
                .font(.subheadline.weight(.bold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(family.sortedUpcomingBirthdays) { person in
                        let days = person.daysUntilBirthday
                        Button {
                            selectedBirthdayPerson = person
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(person.relationshipToMe.rawValue)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(skyAccent)
                                    Spacer()
                                    Text(days == 0 ? "TODAY!" : "In \(days)d")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(days <= 7 ? Color.orange.opacity(0.18) : pearlBackground)
                                        .foregroundStyle(days <= 7 ? .orange : .secondary)
                                        .clipShape(Capsule())
                                }

                                Text(person.name)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text("\(person.birthdayFormatted) • Plan & Recap →")
                                    .font(.caption2)
                                    .foregroundStyle(pistachioAccent)
                            }
                            .frame(width: 175, alignment: .leading)
                            .padding(12)
                            .background(pearlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private var sharedMemoriesFeed: some View {
        let highlights = family.familyFeedPosts.filter { $0.isMeal || $0.imageThumbnailBase64 != nil || $0.isSafetyPulse }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Family Nutrition & Memory Wall")
                    .font(.headline)
                Spacer()
                if let groupRoom = family.familyGroupRoom {
                    Button("Open Chat") {
                        activeChatRoom = groupRoom
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(skyAccent)
                }
            }

            if highlights.isEmpty {
                Text("Log a meal above, tap 'Reached Safely', or share a photo in your Family Group Chat to build your live memory wall.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if let groupRoom = family.familyGroupRoom {
                ForEach(highlights.prefix(12)) { post in
                    FamilyFeedPostCard(
                        post: post,
                        skyAccent: skyAccent,
                        pistachioAccent: pistachioAccent,
                        pearlBackground: pearlBackground,
                        onReact: { label in
                            Task { await family.addReaction(label, to: post, roomID: groupRoom.id) }
                        }
                    )
                }
            }
        }
    }
}

private struct MacroGoalProgressRow: View {
    let label: String
    let valueText: String
    let progress: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(color.opacity(0.14))
                    Capsule()
                        .fill(color)
                        .frame(width: max(6, geo.size.width * progress))
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: progress)
                }
            }
            .frame(height: 7)
        }
    }
}

// MARK: - Profile Setup (Zero Self-Role)

private struct FamilyProfileSetupView: View {
    @ObservedObject var family: FamilyManager
    let user: User

    @State private var name = ""
    @State private var email = ""
    @State private var phone = "+91"
    @State private var birthday = Calendar.current.date(from: DateComponents(year: 2004, month: 4, day: 22)) ?? Date()
    @State private var strictForMe = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    Image(systemName: "person.3.sequence.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(pistachioAccent)
                    Text("Set Up Your Contact Card")
                        .font(.title3.bold())
                    Text("Family & friends connect with you using your Gmail or Phone Number. You never pick a role for yourself—only who each contact is to you.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                VStack(spacing: 12) {
                    TextField("Your Name", text: $name)
                        .padding(12)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Your Gmail / Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .padding(12)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Your Phone Number", text: $phone)
                        .keyboardType(.phonePad)
                        .padding(12)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    DatePicker("Your Birthday", selection: $birthday, displayedComponents: .date)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Toggle("Strict Live-Camera Meal Proof for Me", isOn: $strictForMe)
                        .font(.subheadline)
                        .tint(pistachioAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        Task {
                            await family.completeProfileSetup(
                                name: name,
                                email: email,
                                phone: phone,
                                birthday: birthday,
                                strictMealModeForMe: strictForMe,
                                user: user
                            )
                        }
                    } label: {
                        HStack {
                            if family.isLoading { ProgressView().tint(.white) }
                            Text("Save Contact Card")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(skyAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(family.isLoading)
                }
                .padding(18)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: Color.black.opacity(0.05), radius: 12, y: 6)

                if let error = family.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .onAppear {
            if name.isEmpty { name = user.displayName ?? "" }
            if email.isEmpty { email = user.email ?? "" }
            if phone == "+91", let p = user.phoneNumber, !p.isEmpty { phone = p }
        }
    }
}

// MARK: - Create or Join Family Group Sheet

private struct CreateOrJoinFamilySheet: View {
    @ObservedObject var family: FamilyManager
    let user: User
    @Environment(\.dismiss) private var dismiss

    @State private var mode = 0
    @State private var familyName = ""
    @State private var joinCode = ""

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            Form {
                Picker("Action", selection: $mode) {
                    Text("Create Family").tag(0)
                    Text("Join by Code").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    Section("Create a New Family Group") {
                        TextField("Family Name (e.g. Patel Family)", text: $familyName)
                        Text("Creates a private group chat, shared meal wall, and 3rd-alarm escalation circle. You can invite members by Gmail, Phone, or 6-digit code.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Join an Existing Family") {
                        TextField("6-digit Family Code", text: $joinCode)
                            .keyboardType(.numberPad)
                        Text("Once joined, tap any member's label pill to set who they are to you (Mother, Father, Sister, etc.).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(mode == 0 ? "Create Family" : "Join Family")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == 0 ? "Create" : "Join") {
                        Task {
                            if mode == 0 {
                                await family.createFamilyGroup(name: familyName, user: user)
                            } else {
                                await family.joinFamilyByCode(joinCode, user: user)
                            }
                            if family.errorMessage == nil { dismiss() }
                        }
                    }
                    .foregroundStyle(mode == 0 ? skyAccent : pistachioAccent)
                    .disabled(mode == 1 && joinCode.filter(\.isNumber).count != 6)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - Add Connection & Edit Relationship Label Sheets

private struct AddConnectionSheet: View {
    @ObservedObject var family: FamilyManager
    let myUID: String
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var relationship: RelationshipLabel = .mother
    @State private var inFamilyGroup = true
    @State private var strictMealMode = false
    @State private var birthday = Calendar.current.date(from: DateComponents(year: 1985, month: 6, day: 15)) ?? Date()
    @State private var selectedTimeZoneID = TimeZone.current.identifier

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)

    var body: some View {
        NavigationStack {
            Form {
                Section("Connect via Gmail or Phone Number") {
                    TextField("Their Name (optional if already on Vega)", text: $name)
                    TextField("Gmail / Email address", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    TextField("Phone Number (+91 / +1…)", text: $phone)
                        .keyboardType(.phonePad)
                }

                Section("Who is this person to you?") {
                    Picker("Relationship", selection: $relationship) {
                        ForEach(RelationshipLabel.allCases) { label in
                            Text(label.rawValue).tag(label)
                        }
                    }

                    if family.myProfile.hasFamilyGroup {
                        Toggle("Invite into \(family.myProfile.familyGroupName)", isOn: $inFamilyGroup)
                    } else {
                        Text("Connecting as a Private 1-on-1 contact (create a Family Group anytime to share a group room).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Strict Live-Camera Meal Proof (Great for Abroad)", isOn: $strictMealMode)
                }

                Section("Birthday & Local Timezone") {
                    DatePicker("Birthday", selection: $birthday, displayedComponents: .date)
                    Picker("Their Timezone", selection: $selectedTimeZoneID) {
                        ForEach(CommonTimeZoneOption.presets) { tz in
                            Text(tz.label).tag(tz.id)
                        }
                    }
                }
            }
            .navigationTitle("Add by Gmail / Phone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") {
                        Task {
                            await family.addConnectionByContact(
                                contactName: name,
                                email: email,
                                phone: phone,
                                relationshipToMe: relationship,
                                inFamilyGroup: inFamilyGroup,
                                strictMealMode: strictMealMode,
                                birthday: birthday,
                                timeZoneID: selectedTimeZoneID,
                                myUID: myUID
                            )
                            dismiss()
                        }
                    }
                    .foregroundStyle(skyAccent)
                    .disabled(email.trimmingCharacters(in: .whitespaces).isEmpty && phone.filter(\.isNumber).count < 7)
                }
            }
            .onAppear {
                inFamilyGroup = family.myProfile.hasFamilyGroup
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct EditRelationshipLabelSheet: View {
    let person: ConnectedPerson
    @ObservedObject var family: FamilyManager
    let myUID: String
    @Environment(\.dismiss) private var dismiss

    @State private var selected: RelationshipLabel = .other

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)

    var body: some View {
        NavigationStack {
            Form {
                Section("Who is \(person.name) to you?") {
                    Picker("Relationship", selection: $selected) {
                        ForEach(RelationshipLabel.allCases) { label in
                            Text(label.rawValue).tag(label)
                        }
                    }
                    Text("Only you see this label. \(person.name) sets their own label for you on their phone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Relationship")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await family.updateRelationshipLabel(for: person, to: selected, myUID: myUID)
                            dismiss()
                        }
                    }
                    .foregroundStyle(skyAccent)
                }
            }
            .onAppear { selected = person.relationshipToMe }
        }
        .preferredColorScheme(.light)
    }
}

private struct AcceptInviteSheet: View {
    let invite: IncomingConnectionInvite
    @ObservedObject var family: FamilyManager
    let myUID: String
    @Environment(\.dismiss) private var dismiss

    @State private var myLabelForThem: RelationshipLabel = .brother
    @State private var joinGroup = true
    @State private var strictMeals = false

    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            Form {
                Section("Incoming Request") {
                    Text("\(invite.fromName) wants to connect with you on Vega.")
                        .font(.subheadline)
                }

                Section("Who is \(invite.fromName) to you?") {
                    Picker("Relationship", selection: $myLabelForThem) {
                        ForEach(RelationshipLabel.allCases) { label in
                            Text(label.rawValue).tag(label)
                        }
                    }

                    if invite.inFamilyGroup {
                        Toggle("Join \(invite.fromFamilyGroupName)", isOn: $joinGroup)
                    }
                    Toggle("Strict Live Meal Accountability", isOn: $strictMeals)
                }
            }
            .navigationTitle("Accept Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Accept") {
                        Task {
                            await family.acceptInvite(
                                invite,
                                myLabelForThem: myLabelForThem,
                                joinTheirFamilyGroup: invite.inFamilyGroup ? joinGroup : false,
                                strictMealMode: strictMeals,
                                myUID: myUID
                            )
                            dismiss()
                        }
                    }
                    .foregroundStyle(pistachioAccent)
                }
            }
            .onAppear {
                joinGroup = invite.inFamilyGroup
                strictMeals = invite.strictMealMode
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - Live Group & Private 1-on-1 Chat Room

private struct RoomChatSheet: View {
    let room: ActiveChatRoom
    @ObservedObject var family: FamilyManager
    let user: User
    @Environment(\.dismiss) private var dismiss

    @State private var inputText = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var attachedData: Data?
    @State private var attachedPreview: UIImage?
    @State private var bridgeLanguage: BridgeLanguage = .gujarati
    @State private var showMemoriesOnly = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    private var displayedMessages: [RoomChatMessage] {
        showMemoriesOnly
            ? family.activeRoomMessages.filter { $0.imageThumbnailBase64 != nil }
            : family.activeRoomMessages
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Picker("Translate To", selection: $bridgeLanguage) {
                        ForEach(BridgeLanguage.allCases) { lang in
                            Text(lang.rawValue).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button {
                        showMemoriesOnly.toggle()
                    } label: {
                        Label(showMemoriesOnly ? "Chat" : "Memories", systemImage: showMemoriesOnly ? "bubble.left.fill" : "photo.stack.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(showMemoriesOnly ? pistachioAccent : pearlBackground)
                            .foregroundStyle(showMemoriesOnly ? .white : skyAccent)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white)
                .overlay(alignment: .bottom) { Divider() }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if displayedMessages.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: showMemoriesOnly ? "photo.on.rectangle.angled" : "bubble.left.and.bubble.right")
                                        .font(.largeTitle)
                                        .foregroundStyle(pistachioAccent)
                                    Text(showMemoriesOnly ? "No shared memories here yet" : "Start chatting or mention @Vega")
                                        .font(.subheadline.weight(.semibold))
                                    Text(room.isGroup ? "Try: \"@Vega suggest a high-protein vegetarian dinner for our family\"" : "Private 1-on-1 room. Only you and \(room.title) can see messages and photos here.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(.top, 60)
                                .padding(.horizontal, 24)
                            }

                            ForEach(displayedMessages) { msg in
                                roomBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(14)
                    }
                    .background(pearlBackground)
                    .onChange(of: family.activeRoomMessages.count) { _, _ in
                        if let lastID = displayedMessages.last?.id {
                            withAnimation { proxy.scrollTo(lastID, anchor: .bottom) }
                        }
                    }
                }

                if let preview = attachedPreview {
                    HStack(spacing: 10) {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 46, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text("Memory photo attached")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button {
                            attachedData = nil
                            attachedPreview = nil
                            selectedPhoto = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .overlay(alignment: .top) { Divider() }
                }

                HStack(spacing: 8) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title3)
                            .foregroundStyle(skyAccent)
                            .frame(width: 36, height: 36)
                            .background(pearlBackground)
                            .clipShape(Circle())
                    }

                    TextField("Message (type @Vega for AI)…", text: $inputText, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Button {
                        let text = inputText
                        let img = attachedData
                        inputText = ""
                        attachedData = nil
                        attachedPreview = nil
                        selectedPhoto = nil
                        Task {
                            await family.sendRoomMessage(text: text, rawImageData: img, in: room, user: user)
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle((inputText.trimmingCharacters(in: .whitespaces).isEmpty && attachedData == nil) ? .gray.opacity(0.4) : skyAccent)
                    }
                    .disabled(family.isSendingRoomMessage || (inputText.trimmingCharacters(in: .whitespaces).isEmpty && attachedData == nil))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.white)
                .overlay(alignment: .top) { Divider() }
            }
            .navigationTitle(room.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(skyAccent)
                }
            }
            .onChange(of: selectedPhoto) { _, newItem in
                guard let newItem else { return }
                Task {
                    guard let raw = try? await newItem.loadTransferable(type: Data.self) else { return }
                    let preview: UIImage? = await Task.detached(priority: .userInitiated) {
                        guard let t = FamilyManager.compressJPEG(from: raw, maxDimension: 220, quality: 0.7) else { return nil }
                        return UIImage(data: t)
                    }.value
                    attachedData = raw
                    attachedPreview = preview
                }
            }
            .onAppear { family.openChatRoom(room) }
            .onDisappear { family.closeChatRoom() }
        }
        .preferredColorScheme(.light)
    }

    private func roomBubble(_ msg: RoomChatMessage) -> some View {
        let isMine = msg.senderUID == user.uid

        return HStack {
            if isMine { Spacer(minLength: 42) }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(msg.senderName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(msg.isAI ? pistachioAccent : .secondary)
                    if !msg.localTimeStampLabel.isEmpty {
                        Text(msg.localTimeStampLabel)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    if msg.isSafetyPulse {
                        Label("Reached Safely Check-In", systemImage: "checkmark.shield.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isMine ? .white : pistachioAccent)
                    }

                    if let b64 = msg.imageThumbnailBase64 {
                        AsyncFamilyPhotoView(base64: b64, maxHeight: 190)
                    }

                    if !msg.text.isEmpty {
                        Text(LocalizedStringKey(msg.text))
                            .font(.subheadline)
                    }

                    if let translated = family.translatedMessages[msg.id] {
                        Text(translated)
                            .font(.caption)
                            .padding(8)
                            .background((isMine ? Color.white : pistachioAccent).opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if let n = msg.nutrition {
                        Text("\(n.calories) kcal • \(n.proteinGrams)g protein • \(n.vitamins.prefix(3).joined(separator: ", "))")
                            .font(.caption2.weight(.semibold))
                            .opacity(0.9)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(
                    msg.isSafetyPulse
                        ? pistachioAccent
                        : (msg.isAI ? pistachioAccent.opacity(0.16) : (isMine ? skyAccent : Color.white))
                )
                .foregroundStyle((isMine || msg.isSafetyPulse) ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.04), radius: 5, y: 2)

                if !msg.text.isEmpty {
                    Button {
                        Task { await family.translateMessage(msg, to: bridgeLanguage) }
                    } label: {
                        HStack(spacing: 4) {
                            if family.translatingMessageID == msg.id {
                                ProgressView().scaleEffect(0.65)
                            }
                            Text("Translate to \(bridgeLanguage.rawValue)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(skyAccent)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if !isMine { Spacer(minLength: 42) }
        }
    }
}

// MARK: - Strict Live-Camera Meal Check-In Sheet

private struct LogMealCameraSheet: View {
    let slot: MealSlot
    let strictRequired: Bool
    @ObservedObject var family: FamilyManager
    let user: User
    @Environment(\.dismiss) private var dismiss

    @State private var showingLiveCamera = false
    @State private var selectedItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var previewImage: UIImage?
    @State private var capturedViaLiveCamera = false
    @State private var note = ""

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let previewImage {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 210)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        if capturedViaLiveCamera {
                            Label("Live Camera Verified", systemImage: "checkmark.seal.fill")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(pistachioAccent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .padding(10)
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 38))
                            .foregroundStyle(strictRequired ? .orange : skyAccent)
                        Text(strictRequired ? "Strict Mode: Live Camera Photo Required" : "Capture your \(slot.rawValue) plate")
                            .font(.subheadline.weight(.semibold))
                        Text("Cloud Gemini Vision calculates calories, protein, carbs, fats & vitamins for your family.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .background(pearlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                HStack(spacing: 10) {
                    Button {
                        showingLiveCamera = true
                    } label: {
                        Label("Take Live Photo", systemImage: "camera.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(skyAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !strictRequired {
                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            Label("Gallery", systemImage: "photo")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(pearlBackground)
                                .foregroundStyle(skyAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                TextField("Optional note (e.g. dal dhokli, lassi, roti)", text: $note)
                    .padding(12)
                    .background(pearlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    guard let imageData else { return }
                    Task {
                        await family.logMealPhoto(
                            slot: slot,
                            rawImageData: imageData,
                            verifiedLiveCamera: capturedViaLiveCamera,
                            note: note,
                            user: user
                        )
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if family.isAnalyzingMeal {
                            ProgressView().tint(.white)
                            Text("Scanning with Gemini Vision…")
                        } else {
                            Image(systemName: "sparkles")
                            Text("Analyze & Share \(slot.rawValue)")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(imageData == nil ? Color.gray.opacity(0.35) : pistachioAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(imageData == nil || family.isAnalyzingMeal)

                Spacer()
            }
            .padding(20)
            .navigationTitle("\(slot.rawValue) Check-In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showingLiveCamera) {
                CameraPickerView { data in
                    imageData = data
                    capturedViaLiveCamera = true
                    previewImage = UIImage(data: data)
                }
                .ignoresSafeArea()
            }
            .onChange(of: selectedItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    guard let raw = try? await newItem.loadTransferable(type: Data.self) else { return }
                    let preview: UIImage? = await Task.detached(priority: .userInitiated) {
                        guard let t = FamilyManager.compressJPEG(from: raw, maxDimension: 500, quality: 0.75) else { return nil }
                        return UIImage(data: t)
                    }.value
                    imageData = raw
                    capturedViaLiveCamera = false
                    previewImage = preview
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct CameraPickerView: UIViewControllerRepresentable {
    let onImageCaptured: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraPickerView
        init(_ parent: CameraPickerView) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
               let data = image.jpegData(compressionQuality: 0.85) {
                parent.onImageCaptured(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Upgraded Feed Post Card (With Macro Gauge Bars & Vitamin Chips)

private struct FamilyFeedPostCard: View {
    let post: RoomChatMessage
    let skyAccent: Color
    let pistachioAccent: Color
    let pearlBackground: Color
    let onReact: (String) -> Void

    private let quickReactions = ["Looks delicious", "Add protein!", "Proud of you"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.senderName)
                        .font(.subheadline.weight(.bold))
                    Text(post.localTimeStampLabel.isEmpty ? post.createdAt.formatted(date: .abbreviated, time: .shortened) : post.localTimeStampLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if post.verifiedLiveCamera {
                    Label("Live Cam", systemImage: "checkmark.seal.fill")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(pistachioAccent.opacity(0.16))
                        .foregroundStyle(pistachioAccent)
                        .clipShape(Capsule())
                }
                if let slot = post.mealSlot {
                    Label(slot.rawValue, systemImage: slot.icon)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(pearlBackground)
                        .foregroundStyle(skyAccent)
                        .clipShape(Capsule())
                }
            }

            if post.isSafetyPulse {
                Label(post.text, systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(pistachioAccent)
            } else {
                if let b64 = post.imageThumbnailBase64 {
                    AsyncFamilyPhotoView(base64: b64, maxHeight: 210)
                }
                if !post.text.isEmpty {
                    Text(post.text).font(.subheadline.weight(.medium))
                }
            }

            if let n = post.nutrition {
                let totalGrams = max(1, n.proteinGrams + n.carbsGrams + n.fatGrams)

                VStack(alignment: .leading, spacing: 9) {
                    // Stacked proportional macro bar
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            Capsule()
                                .fill(pistachioAccent)
                                .frame(width: max(8, geo.size.width * CGFloat(n.proteinGrams) / CGFloat(totalGrams)))
                            Capsule()
                                .fill(skyAccent)
                                .frame(width: max(8, geo.size.width * CGFloat(n.carbsGrams) / CGFloat(totalGrams)))
                            Capsule()
                                .fill(Color.purple.opacity(0.75))
                                .frame(width: max(8, geo.size.width * CGFloat(n.fatGrams) / CGFloat(totalGrams)))
                        }
                    }
                    .frame(height: 6)

                    HStack(spacing: 8) {
                        macroBadge(title: "Calories", value: "\(n.calories)", color: .orange)
                        macroBadge(title: "Protein", value: "\(n.proteinGrams)g", color: pistachioAccent)
                        macroBadge(title: "Carbs", value: "\(n.carbsGrams)g", color: skyAccent)
                        macroBadge(title: "Fat", value: "\(n.fatGrams)g", color: .purple)
                    }

                    if !n.vitamins.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(n.vitamins, id: \.self) { vit in
                                    Text(vit)
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(skyAccent.opacity(0.1))
                                        .foregroundStyle(skyAccent)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    if !n.aiTip.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(pistachioAccent)
                            Text(n.aiTip).font(.caption)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(pistachioAccent.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickReactions, id: \.self) { label in
                        let count = post.reactions[label] ?? 0
                        Button {
                            onReact(label)
                        } label: {
                            HStack(spacing: 4) {
                                Text(label).font(.caption2.weight(.medium))
                                if count > 0 {
                                    Text("\(count)").font(.caption2.weight(.bold)).foregroundStyle(skyAccent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(pearlBackground)
                            .foregroundStyle(.primary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private func macroBadge(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.caption.weight(.bold)).foregroundStyle(color)
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct BirthdaySpecialSheet: View {
    let person: ConnectedPerson
    @ObservedObject var family: FamilyManager
    @Environment(\.dismiss) private var dismiss

    @State private var planText = ""
    @State private var engineUsed = ""

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        let photos = family.recapPhotos(for: person)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "birthday.cake.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                            .frame(width: 54, height: 54)
                            .background(Color.orange.opacity(0.14))
                            .clipShape(Circle())

                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(person.name) (\(person.relationshipToMe.rawValue))")
                                .font(.headline)
                            Text(person.daysUntilBirthday == 0 ? "Birthday is TODAY!" : "\(person.birthdayFormatted) • \(person.daysUntilBirthday) days away")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Family Photo Recap")
                            .font(.subheadline.weight(.bold))
                        if photos.isEmpty {
                            Text("Share photos in your Family Group Chat to automatically populate \(person.name)'s Birthday Memory Collage.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(photos.prefix(4)) { post in
                                    if let b64 = post.imageThumbnailBase64 {
                                        AsyncFamilyPhotoView(base64: b64, maxHeight: 130)
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Make It Special (Vega AI)")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            if !engineUsed.isEmpty {
                                Text(engineUsed).font(.caption2.weight(.semibold)).foregroundStyle(pistachioAccent)
                            }
                        }

                        if family.isGeneratingBirthdayPlan {
                            HStack(spacing: 10) {
                                ProgressView().tint(skyAccent)
                                Text("Crafting surprise ideas for your \(person.relationshipToMe.rawValue)…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else if !planText.isEmpty {
                            Text(LocalizedStringKey(planText))
                                .font(.subheadline)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                            ShareLink(item: planText) {
                                Label("Share Birthday Plan & Wish", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(skyAccent)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(pearlBackground)
            .navigationTitle("Birthday Special")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(skyAccent)
                }
            }
            .task {
                if planText.isEmpty {
                    let result = await family.generateSpecialBirthdayPlan(for: person)
                    planText = result.plan
                    engineUsed = result.engine
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct WeeklyDigestSheet: View {
    @ObservedObject var family: FamilyManager
    @Environment(\.dismiss) private var dismiss

    @State private var digestText = ""
    @State private var engineUsed = ""

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !engineUsed.isEmpty {
                        Text("Generated via \(engineUsed)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(pistachioAccent)
                    }

                    if family.isGeneratingDigest {
                        HStack(spacing: 10) {
                            ProgressView().tint(skyAccent)
                            Text("Compiling your family's meals, protein balance & birthdays…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        Text(LocalizedStringKey(digestText))
                            .font(.body)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(pearlBackground)
            .navigationTitle("Weekly Family Digest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(skyAccent)
                }
            }
            .task {
                if digestText.isEmpty {
                    let res = await family.generateWeeklyFamilyDigest()
                    digestText = res.summary
                    engineUsed = res.engine
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct AsyncFamilyPhotoView: View {
    let base64: String
    let maxHeight: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.gray.opacity(0.14))
                    .frame(maxWidth: .infinity)
                    .frame(height: maxHeight)
            }
        }
        .task(id: base64) {
            let raw = base64
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let data = Data(base64Encoded: raw) else { return nil }
                return UIImage(data: data)
            }.value
            image = decoded
        }
    }
}
