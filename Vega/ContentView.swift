import SwiftUI
import UIKit
import PhotosUI
import FirebaseAuth

struct ContentView: View {
    @StateObject private var auth = AuthManager()
    @State private var phoneNumber = "+91"
    @State private var otpCode = ""
    @State private var showLaunchSplash = true

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        ZStack {
            pearlBackground.ignoresSafeArea()

            if let user = auth.user {
                VegaMainTabView(user: user) {
                    auth.signOut()
                }
            } else {
                loginView
            }

            if showLaunchSplash {
                VegaLaunchSplashView {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showLaunchSplash = false
                    }
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .preferredColorScheme(.light)
    }

    private var loginView: some View {
        VStack(spacing: 22) {
            Spacer()

            VStack(spacing: 10) {
                VegaBrandEmblem(size: 132)

                Text("Vega")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text("Your quiet AI for personal focus and family care.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 16) {
                Button {
                    Task { await auth.signInWithGoogle() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "g.circle.fill")
                            .font(.title3)
                        Text("Continue with Google")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(skyAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(auth.isLoading)

                HStack {
                    Rectangle().fill(Color.gray.opacity(0.2)).frame(height: 1)
                    Text("or use phone")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Rectangle().fill(Color.gray.opacity(0.2)).frame(height: 1)
                }

                VStack(spacing: 12) {
                    TextField("+91 9876543210", text: $phoneNumber)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .padding(14)
                        .background(pearlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                        )

                    if auth.verificationID != nil {
                        TextField("Enter 6-digit OTP", text: $otpCode)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .padding(14)
                            .background(pearlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(pistachioAccent, lineWidth: 1.5)
                            )

                        Button {
                            Task { await auth.verifyOTP(otpCode) }
                        } label: {
                            Text("Verify & Sign In")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(pistachioAccent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(auth.isLoading || otpCode.count < 6)
                    } else {
                        Button {
                            Task { await auth.sendOTP(to: phoneNumber) }
                        } label: {
                            Text("Send OTP Code")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.white)
                                .foregroundStyle(skyAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(skyAccent.opacity(0.5), lineWidth: 1.2)
                                )
                        }
                        .disabled(auth.isLoading)
                    }
                }
            }
            .padding(24)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 16, y: 8)

            if auth.isLoading {
                ProgressView()
                    .tint(skyAccent)
            }

            if let error = auth.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Spacer()
        }
        .padding(24)
    }
}

// MARK: - Clean Startup Splash (Full Glasses Logo + Welcome Line)

private struct VegaLaunchSplashView: View {
    let onFinished: () -> Void

    @State private var appeared = false

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        ZStack {
            pearlBackground.ignoresSafeArea()

            HStack(spacing: -28) {
                Circle()
                    .fill(skyAccent.opacity(0.14))
                    .frame(width: 220, height: 220)
                    .blur(radius: 44)
                Circle()
                    .fill(pistachioAccent.opacity(0.16))
                    .frame(width: 220, height: 220)
                    .blur(radius: 44)
            }

            VStack(spacing: 20) {
                Spacer()

                VegaBrandEmblem(size: 250)
                    .scaleEffect(appeared ? 1.0 : 0.92)
                    .opacity(appeared ? 1.0 : 0.0)

                VStack(spacing: 8) {
                    Text("Welcome to Vega")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text("Always close to the people who matter most.")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .opacity(appeared ? 1.0 : 0.0)
                .offset(y: appeared ? 0 : 8)

                Spacer()
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onFinished()
        }
        .task {
            withAnimation(.easeOut(duration: 0.45)) {
                appeared = true
            }
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            onFinished()
        }
    }
}

private struct VegaBrandEmblem: View {
    let size: CGFloat

    var body: some View {
        if let uiImage = UIImage(named: "VegaLogo") {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "eyeglasses")
                .font(.system(size: size * 0.45, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size * 0.6)
        }
    }
}

struct VegaMainTabView: View {
    let user: User
    let onSignOut: () -> Void

    @StateObject private var care = CareManager()
    @StateObject private var family = FamilyManager()
    @State private var selectedTab = 0
    @Environment(\.openURL) private var openURL

    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)

    var body: some View {
        TabView(selection: $selectedTab) {
            VegaChatView(user: user, care: care, onOpenCareTab: { selectedTab = 1 }, onSignOut: onSignOut)
                .tabItem {
                    Label("Chat", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .tag(0)

            CareView(care: care, uid: user.uid)
                .tabItem {
                    Label("Care", systemImage: "heart.text.square.fill")
                }
                .badge(care.escalatedCount)
                .tag(1)

            FamilyView(family: family, user: user)
                .tabItem {
                    Label("Family", systemImage: "person.3.fill")
                }
                .badge(family.incomingInvites.count)
                .tag(2)
        }
        .tint(skyAccent)
        .fullScreenCover(item: $care.activeRingingAlarm) { ringing in
            PersonalAlarmRingingView(
                ringing: ringing,
                onTaken: {
                    Task { await care.handleActiveAlarmTaken(uid: user.uid) }
                },
                onDismiss: {
                    Task { await care.handleActiveAlarmDismissed(uid: user.uid) }
                }
            )
        }
        .fullScreenCover(item: $care.incomingFamilyAlarm) { incoming in
            FamilyEmergencyAlarmView(
                alarm: incoming,
                onCall: {
                    if let url = care.callFamilyURL(overridePhone: incoming.senderPhone.isEmpty ? nil : incoming.senderPhone) {
                        openURL(url)
                    }
                },
                onAcknowledge: {
                    Task { await care.acknowledgeIncomingFamilyAlarm() }
                }
            )
        }
        .onChange(of: family.myProfile.familyGroupID) { _, newGroupID in
            care.attachFamilyCircle(
                code: newGroupID.isEmpty ? nil : newGroupID,
                senderName: family.myProfile.name,
                uid: user.uid
            )
        }
        .task {
            await care.bootstrap(for: user.uid)
            await family.bootstrap(for: user)
            if !family.myProfile.familyGroupID.isEmpty {
                care.attachFamilyCircle(
                    code: family.myProfile.familyGroupID,
                    senderName: family.myProfile.name,
                    uid: user.uid
                )
            }
        }
    }
}

struct VegaChatView: View {
    let user: User
    @ObservedObject var care: CareManager
    let onOpenCareTab: () -> Void
    let onSignOut: () -> Void

    @StateObject private var vega = VegaService()
    @StateObject private var voice = VoiceInputManager()
    @State private var inputText = ""
    @State private var showingHistory = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var attachedImageData: Data?
    @State private var attachedPreviewImage: UIImage?
    @State private var lastAutoScroll = Date.distantPast
    @State private var careToastMessage: String?

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    private let quickPromptChips: [(icon: String, label: String, prompt: String, isCare: Bool)] = [
        ("pills.fill", "Vitamin D at 9 PM", "Remind me to take Vitamin D at 9 PM", true),
        ("lock.shield.fill", "On-Device Privacy", "In 2 short sentences, how does Vega protect my private chats on-device?", false),
        ("fork.knife", "High-Protein Veg Dinner", "Suggest a quick high-protein vegetarian dinner idea in 3 bullets.", false)
    ]

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachedImageData != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        showingHistory = true
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(pearlBackground)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Vega")
                                .font(.title2.bold())
                            Text("FOR YOU")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(skyAccent.opacity(0.12))
                                .foregroundStyle(skyAccent)
                                .clipShape(Capsule())
                        }
                        Text("Policy: \(vega.routingPolicy.uppercased())")
                            .font(.caption)
                            .foregroundStyle(pistachioAccent)
                    }

                    Spacer()

                    Button {
                        Task { await vega.refreshRemoteConfig() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.body.weight(.medium))
                            .foregroundStyle(skyAccent)
                            .frame(width: 34, height: 34)
                            .background(pearlBackground)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }

                    Button {
                        clearComposer()
                        vega.startNewChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.body.weight(.medium))
                            .foregroundStyle(skyAccent)
                            .frame(width: 34, height: 34)
                            .background(pearlBackground)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                }

                HStack(spacing: 4) {
                    ForEach(RoutingMode.allCases) { mode in
                        let isSelected = vega.selectedMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                vega.selectedMode = mode
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: iconName(for: mode))
                                    .font(.caption2)
                                Text(mode.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                isSelected
                                    ? (mode == .onDevice ? pistachioAccent : skyAccent)
                                    : Color.clear
                            )
                            .foregroundStyle(isSelected ? .white : .secondary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(pearlBackground)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(Color.gray.opacity(0.15), lineWidth: 1)
                )
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color.white)
            .overlay(alignment: .bottom) {
                Divider()
            }

            if let toast = careToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "pills.fill")
                        .foregroundStyle(pistachioAccent)
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button("View") {
                        careToastMessage = nil
                        onOpenCareTab()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(skyAccent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(pistachioAccent.opacity(0.14))
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if vega.messages.isEmpty && !vega.isGenerating {
                            chatEmptyHeroView
                        }

                        ForEach(vega.messages) { msg in
                            if !msg.text.isEmpty || msg.imageThumbnailBase64 != nil {
                                let isActiveStream = vega.isGenerating && msg.id == vega.messages.last?.id
                                MessageBubbleView(
                                    message: msg,
                                    isStreaming: isActiveStream,
                                    skyAccent: skyAccent,
                                    pistachioAccent: pistachioAccent
                                )
                                .id(msg.id)
                            }
                        }

                        if vega.isGenerating && (vega.messages.last?.text.isEmpty ?? true) {
                            HStack {
                                ProgressView()
                                    .tint(skyAccent)
                                    .padding(12)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Spacer()
                            }
                        }
                    }
                    .padding(16)
                }
                .background(pearlBackground)
                .onChange(of: vega.messages.count) { _, _ in
                    if let lastID = vega.messages.last?.id {
                        withAnimation { proxy.scrollTo(lastID, anchor: .bottom) }
                    }
                }
                .onChange(of: vega.messages.last?.text) { _, _ in
                    let now = Date()
                    guard now.timeIntervalSince(lastAutoScroll) > 0.2 else { return }
                    lastAutoScroll = now
                    if let lastID = vega.messages.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }

            if let error = vega.errorMessage ?? voice.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08))
            }

            if voice.isRecording {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("Listening on-device… tap mic to finish")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(pistachioAccent.opacity(0.14))
            }

            if let preview = attachedPreviewImage {
                HStack(spacing: 10) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Photo attached")
                            .font(.caption.weight(.semibold))
                        Text("Routes to Cloud Gemini Vision")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        attachedImageData = nil
                        attachedPreviewImage = nil
                        selectedPhotoItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.title3)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.white)
                .overlay(alignment: .top) { Divider() }
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(attachedImageData != nil ? pistachioAccent : skyAccent)
                        .frame(width: 36, height: 36)
                        .background(pearlBackground)
                        .clipShape(Circle())
                }
                .disabled(vega.isGenerating)

                TextField("Message Vega…", text: $inputText, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(pearlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(voice.isRecording ? pistachioAccent : Color.gray.opacity(0.2), lineWidth: voice.isRecording ? 1.5 : 1)
                    )

                Button {
                    voice.toggleRecording()
                } label: {
                    Image(systemName: voice.isRecording ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(voice.isRecording ? .white : skyAccent)
                        .frame(width: 36, height: 36)
                        .background(voice.isRecording ? Color.red.opacity(0.85) : pearlBackground)
                        .clipShape(Circle())
                }
                .disabled(vega.isGenerating)

                if vega.isGenerating {
                    Button {
                        vega.cancelGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.red.opacity(0.85))
                    }
                } else {
                    Button {
                        submitPrompt(text: inputText, image: attachedImageData)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(canSend ? skyAccent : Color.gray.opacity(0.4))
                    }
                    .disabled(!canSend)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white)
            .overlay(alignment: .top) {
                Divider()
            }
        }
        .onChange(of: voice.transcript) { _, newText in
            if !newText.isEmpty {
                inputText = newText
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                guard let rawData = try? await newItem.loadTransferable(type: Data.self) else { return }
                let prepared: (compressed: Data?, preview: UIImage?) = await Task.detached(priority: .userInitiated) {
                    let compressed = VegaService.compressJPEG(from: rawData, maxDimension: 1280, quality: 0.78)
                    let thumbData = VegaService.compressJPEG(from: rawData, maxDimension: 200, quality: 0.7)
                    let preview = thumbData.flatMap { UIImage(data: $0) }
                    return (compressed, preview)
                }.value
                attachedImageData = prepared.compressed ?? rawData
                attachedPreviewImage = prepared.preview
            }
        }
        .sheet(isPresented: $showingHistory) {
            SessionHistorySheet(
                vega: vega,
                user: user,
                onNewChat: {
                    clearComposer()
                    vega.startNewChat()
                },
                onSignOut: {
                    clearComposer()
                    showingHistory = false
                    onSignOut()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .task {
            await vega.bootstrap(for: user.uid)
        }
    }

    private var chatEmptyHeroView: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                VegaBrandEmblem(size: 130)

                Text("How can Vega help today?")
                    .font(.title3.bold())
                    .foregroundStyle(.primary)

                Text("Personal chats run privately on-device. Attach photos or schedule medicines directly from chat.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [Color.white, skyAccent.opacity(0.05), pistachioAccent.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.gray.opacity(0.1), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 8) {
                Text("QUICK PROMPTS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                ForEach(quickPromptChips, id: \.label) { chip in
                    Button {
                        submitPrompt(text: chip.prompt, image: nil)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: chip.icon)
                                .font(.subheadline)
                                .foregroundStyle(chip.isCare ? pistachioAccent : skyAccent)
                                .frame(width: 32, height: 32)
                                .background((chip.isCare ? pistachioAccent : skyAccent).opacity(0.13))
                                .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(chip.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(chip.prompt)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: "arrow.up.right")
                                .font(.caption.bold())
                                .foregroundStyle(skyAccent)
                        }
                        .padding(12)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 12)
    }

    private func submitPrompt(text rawText: String, image: Data?) {
        if voice.isRecording {
            voice.stopRecording()
        }
        let text = rawText
        inputText = ""
        attachedImageData = nil
        attachedPreviewImage = nil
        selectedPhotoItem = nil
        vega.send(prompt: text, imageData: image, uid: user.uid)

        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task {
                if let created = await care.tryCreateFromChat(text, uid: user.uid) {
                    let banner = "Added to Care: \(created.title) (\(created.formattedTime))"
                    careToastMessage = banner
                    try? await Task.sleep(nanoseconds: 4_500_000_000)
                    if careToastMessage == banner {
                        careToastMessage = nil
                    }
                }
            }
        }
    }

    private func clearComposer() {
        voice.stopRecording()
        inputText = ""
        attachedImageData = nil
        attachedPreviewImage = nil
        selectedPhotoItem = nil
    }

    private func iconName(for mode: RoutingMode) -> String {
        switch mode {
        case .auto: return "sparkles"
        case .onDevice: return "iphone"
        case .cloud: return "cloud"
        }
    }
}

private struct MessageBubbleView: View, Equatable {
    let message: VegaMessage
    let isStreaming: Bool
    let skyAccent: Color
    let pistachioAccent: Color

    static func == (lhs: MessageBubbleView, rhs: MessageBubbleView) -> Bool {
        lhs.message == rhs.message && lhs.isStreaming == rhs.isStreaming
    }

    var body: some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 48) }

            VStack(alignment: message.role == "user" ? .trailing : .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 8) {
                    if let b64 = message.imageThumbnailBase64 {
                        AsyncThumbnailView(base64: b64)
                    }

                    if !message.text.isEmpty {
                        Group {
                            if message.role == "user" || isStreaming {
                                Text(message.text)
                            } else {
                                Text(LocalizedStringKey(message.text))
                            }
                        }
                        .font(.body)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(message.role == "user" ? skyAccent : Color.white)
                .foregroundStyle(message.role == "user" ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.04), radius: 6, y: 2)

                if !message.engine.isEmpty {
                    Text(message.engine)
                        .font(.caption2)
                        .foregroundStyle(
                            message.engine.hasPrefix("On-Device") ? pistachioAccent : .secondary
                        )
                        .padding(.horizontal, 4)
                }
            }

            if message.role != "user" { Spacer(minLength: 48) }
        }
    }
}

private struct AsyncThumbnailView: View {
    let base64: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: 210, maxHeight: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.gray.opacity(0.15))
                    .frame(width: 160, height: 110)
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

struct SessionHistorySheet: View {
    @ObservedObject var vega: VegaService
    let user: User
    let onNewChat: () -> Void
    let onSignOut: () -> Void
    @Environment(\.dismiss) private var dismiss

    private let pearlBackground = Color(red: 0.98, green: 0.985, blue: 0.99)
    private let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.92)
    private let pistachioAccent = Color(red: 0.52, green: 0.76, blue: 0.58)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Button {
                    onNewChat()
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                        Text("New Chat")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(skyAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)

                if vega.sessions.isEmpty {
                    Spacer()
                    Text("No saved chats yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    List {
                        ForEach(vega.sessions) { session in
                            let isCurrent = session.id == vega.currentSessionID
                            Button {
                                Task {
                                    await vega.selectSession(session, uid: user.uid)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(session.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        if !session.lastMessagePreview.isEmpty {
                                            Text(session.lastMessagePreview)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if isCurrent {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(pistachioAccent)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(isCurrent ? skyAccent.opacity(0.08) : Color.white)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task { await vega.deleteSession(session, uid: user.uid) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(pearlBackground)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.displayName ?? "Vega Account")
                            .font(.subheadline.weight(.medium))
                        Text(user.email ?? user.phoneNumber ?? user.uid)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Sign Out", role: .destructive, action: onSignOut)
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.white)
            }
            .background(pearlBackground)
            .navigationTitle("Chat History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(skyAccent)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}
