import Foundation
import Combine
import UIKit
import FirebaseFirestore
import FirebaseRemoteConfig
import FirebaseAILogic
#if canImport(FoundationModels)
import FoundationModels
#endif

enum RoutingMode: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case onDevice = "On-Device"
    case cloud = "Cloud"

    var id: String { rawValue }
}

struct VegaSession: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var lastMessagePreview: String
    var updatedAt: Date
}

struct VegaMessage: Identifiable, Equatable, Sendable {
    let id: String
    let role: String      // "user" or "assistant"
    var text: String
    var engine: String
    var imageThumbnailBase64: String?
    let timestamp: Date
}

@MainActor
final class VegaService: ObservableObject {
    @Published var sessions: [VegaSession] = []
    @Published var currentSessionID: String?
    @Published var messages: [VegaMessage] = []
    @Published var routingPolicy: String = "prefer_in_cloud"
    @Published var selectedMode: RoutingMode = .auto
    @Published var cloudModelName: String = "gemini-3.5-flash-lite"
    @Published var isGenerating = false
    @Published var errorMessage: String?

    private let db = Firestore.firestore()
    private let remoteConfig = RemoteConfig.remoteConfig()
    private let systemPrompt = "You are Vega, a clear, concise personal AI assistant."
    private let cloudBackupModels = [
        "gemini-3.5-flash-lite",
        "gemini-3.5-flash",
        "gemini-3.6-flash",
        "gemini-3.1-flash-lite",
        "gemini-4-hydrogen"
    ]
    private var lastAttemptedCloudModel: String = "gemini-3.5-flash-lite"
    private var onDeviceSessionStorage: Any?
    private var activeTask: Task<Void, Never>?
    private var activeGenerationID: UUID?

    init() {
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #endif
        remoteConfig.configSettings = settings
        remoteConfig.setDefaults([
            "routing_policy": "prefer_in_cloud" as NSObject,
            "cloud_model": "gemini-3.5-flash-lite" as NSObject
        ])
    }

    func bootstrap(for uid: String) async {
        await refreshRemoteConfig()
        await loadSessions(for: uid)
        if let latest = sessions.first {
            await selectSession(latest, uid: uid)
        } else {
            startNewChat()
        }
    }

    func refreshRemoteConfig() async {
        do {
            _ = try await remoteConfig.fetchAndActivate()
            let policy = remoteConfig.configValue(forKey: "routing_policy").stringValue
            if !policy.isEmpty {
                routingPolicy = policy.lowercased()
            }
            let model = remoteConfig.configValue(forKey: "cloud_model").stringValue
            if !model.isEmpty {
                cloudModelName = model
            }
        } catch {
            // Keep defaults if offline or unconfigured
        }
    }

    // MARK: - Session Management

    func cancelGeneration() {
        activeGenerationID = nil
        activeTask?.cancel()
        activeTask = nil
        isGenerating = false
    }

    func startNewChat() {
        cancelGeneration()
        currentSessionID = nil
        messages = []
        errorMessage = nil
        onDeviceSessionStorage = nil
    }

    func loadSessions(for uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .collection("sessions")
                .order(by: "updatedAt", descending: true)
                .limit(to: 30)
                .getDocuments()

            sessions = snapshot.documents.map { doc in
                let data = doc.data()
                let title = data["title"] as? String ?? "Untitled Chat"
                let preview = data["lastMessagePreview"] as? String ?? ""
                let updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue() ?? Date()
                return VegaSession(
                    id: doc.documentID,
                    title: title,
                    lastMessagePreview: preview,
                    updatedAt: updatedAt
                )
            }
        } catch {
            errorMessage = "Could not load chat history: \(error.localizedDescription)"
        }
    }

    func selectSession(_ session: VegaSession, uid: String) async {
        cancelGeneration()
        currentSessionID = session.id
        errorMessage = nil
        onDeviceSessionStorage = nil
        await loadMessages(for: session.id, uid: uid)
    }

    func deleteSession(_ session: VegaSession, uid: String) async {
        if currentSessionID == session.id {
            cancelGeneration()
        }

        let sessionRef = db
            .collection("users")
            .document(uid)
            .collection("sessions")
            .document(session.id)

        do {
            let msgSnapshot = try await sessionRef.collection("messages").getDocuments()
            let batch = db.batch()
            for doc in msgSnapshot.documents {
                batch.deleteDocument(doc.reference)
            }
            batch.deleteDocument(sessionRef)
            try await batch.commit()

            sessions.removeAll { $0.id == session.id }
            if currentSessionID == session.id {
                if let nextSession = sessions.first {
                    await selectSession(nextSession, uid: uid)
                } else {
                    startNewChat()
                }
            }
        } catch {
            errorMessage = "Delete failed: \(error.localizedDescription)"
        }
    }

    private func loadMessages(for sessionID: String, uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .collection("sessions")
                .document(sessionID)
                .collection("messages")
                .order(by: "timestamp", descending: false)
                .limit(toLast: 50)
                .getDocuments()

            guard currentSessionID == sessionID else { return }

            messages = snapshot.documents.compactMap { doc in
                let data = doc.data()
                guard let role = data["role"] as? String,
                      let text = data["text"] as? String else { return nil }
                let engine = data["engine"] as? String ?? ""
                let thumb = data["imageThumbnailBase64"] as? String
                let ts = (data["timestamp"] as? Timestamp)?.dateValue() ?? Date()
                return VegaMessage(
                    id: doc.documentID,
                    role: role,
                    text: text,
                    engine: engine,
                    imageThumbnailBase64: thumb,
                    timestamp: ts
                )
            }
        } catch {
            errorMessage = "Firestore load failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Messaging & Hybrid Multimodal Streaming

    func send(prompt: String, imageData: Data? = nil, uid: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || imageData != nil), !isGenerating else { return }

        let effectivePrompt = trimmed.isEmpty
            ? "Analyze this image and summarize what you see."
            : trimmed

        let generationID = UUID()
        activeGenerationID = generationID
        isGenerating = true
        errorMessage = nil

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performSend(
                prompt: effectivePrompt,
                displayText: trimmed.isEmpty ? "Analyze this photo" : trimmed,
                rawImageData: imageData,
                uid: uid,
                generationID: generationID
            )
        }
    }

    private func performSend(
        prompt: String,
        displayText: String,
        rawImageData: Data?,
        uid: String,
        generationID: UUID
    ) async {
        defer {
            if activeGenerationID == generationID {
                isGenerating = false
                activeTask = nil
                activeGenerationID = nil
            }
        }

        // Process and compress image off the main thread
        let processed: (visionJPEG: Data?, thumbBase64: String?) = await Task.detached(priority: .userInitiated) {
            guard let rawImageData else { return (nil, nil) }
            let vision = VegaService.compressJPEG(from: rawImageData, maxDimension: 1280, quality: 0.78)
            let thumb = VegaService.compressJPEG(from: rawImageData, maxDimension: 360, quality: 0.55)?.base64EncodedString()
            return (vision, thumb)
        }.value

        guard isStillActive(generationID) else { return }

        let sessionID = await ensureActiveSession(firstPrompt: displayText, uid: uid)
        guard isStillActive(generationID) else { return }

        let priorMessages = Array(messages.suffix(20))

        let userMsg = VegaMessage(
            id: UUID().uuidString,
            role: "user",
            text: displayText,
            engine: "",
            imageThumbnailBase64: processed.thumbBase64,
            timestamp: Date()
        )
        messages.append(userMsg)
        await saveMessage(userMsg, sessionID: sessionID, uid: uid)
        await updateSessionMetadata(
            sessionID: sessionID,
            preview: processed.thumbBase64 != nil ? "📷 \(displayText)" : displayText,
            uid: uid
        )

        guard isStillActive(generationID) else { return }

        let botID = UUID().uuidString
        let botMsg = VegaMessage(
            id: botID,
            role: "assistant",
            text: "",
            engine: "",
            imageThumbnailBase64: nil,
            timestamp: Date()
        )
        messages.append(botMsg)

        do {
            try await routeAndStream(
                prompt: prompt,
                visionImageData: processed.visionJPEG,
                history: priorMessages,
                messageID: botID,
                generationID: generationID
            )

            guard isStillActive(generationID),
                  let idx = messages.firstIndex(where: { $0.id == botID }) else {
                return
            }

            if messages[idx].text.isEmpty {
                messages[idx].text = "No response returned."
            }
            await saveMessage(messages[idx], sessionID: sessionID, uid: uid)
            await updateSessionMetadata(
                sessionID: sessionID,
                preview: messages[idx].text,
                uid: uid
            )
        } catch is CancellationError {
            if currentSessionID == sessionID,
               let idx = messages.firstIndex(where: { $0.id == botID }) {
                if messages[idx].text.isEmpty {
                    messages.remove(at: idx)
                } else {
                    await saveMessage(messages[idx], sessionID: sessionID, uid: uid)
                }
            }
        } catch {
            guard isStillActive(generationID) else { return }

            if let idx = messages.firstIndex(where: { $0.id == botID }),
               messages[idx].text.isEmpty {
                messages.remove(at: idx)
            }
            let detailed = describeError(error)
            print("[Vega] AI error:", detailed)
            errorMessage = "AI error: \(detailed)"
        }
    }

    private func isStillActive(_ generationID: UUID) -> Bool {
        activeGenerationID == generationID && !Task.isCancelled
    }

    private func updateBotMessage(
        id: String,
        generationID: UUID,
        text: String? = nil,
        appendText: String? = nil,
        engine: String? = nil
    ) {
        guard isStillActive(generationID),
              let idx = messages.firstIndex(where: { $0.id == id }) else {
            return
        }
        if let engine { messages[idx].engine = engine }
        if let text { messages[idx].text = text }
        if let appendText { messages[idx].text += appendText }
    }

    private func botMessageIsEmpty(id: String) -> Bool {
        messages.first(where: { $0.id == id })?.text.isEmpty ?? true
    }

    private func ensureActiveSession(firstPrompt: String, uid: String) async -> String {
        if let existingID = currentSessionID {
            return existingID
        }

        let newID = UUID().uuidString
        let cleanTitle = makeSessionTitle(from: firstPrompt)
        let now = Date()
        let newSession = VegaSession(
            id: newID,
            title: cleanTitle,
            lastMessagePreview: firstPrompt,
            updatedAt: now
        )

        currentSessionID = newID
        sessions.insert(newSession, at: 0)

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("sessions")
                .document(newID)
                .setData([
                    "title": cleanTitle,
                    "lastMessagePreview": firstPrompt,
                    "createdAt": Timestamp(date: now),
                    "updatedAt": Timestamp(date: now)
                ])
        } catch {
            errorMessage = "Session create failed: \(error.localizedDescription)"
        }

        return newID
    }

    private func updateSessionMetadata(sessionID: String, preview: String, uid: String) async {
        let now = Date()
        let compactPreview = preview
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let idx = sessions.firstIndex(where: { $0.id == sessionID }) {
            var updated = sessions.remove(at: idx)
            updated.lastMessagePreview = compactPreview
            updated.updatedAt = now
            sessions.insert(updated, at: 0)
        }

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("sessions")
                .document(sessionID)
                .setData([
                    "lastMessagePreview": compactPreview,
                    "updatedAt": Timestamp(date: now)
                ], merge: true)
        } catch {
            // Non-blocking metadata update
        }
    }

    private func makeSessionTitle(from prompt: String) -> String {
        let singleLine = prompt
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count <= 38 {
            return singleLine
        }
        return String(singleLine.prefix(38)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func routeAndStream(
        prompt: String,
        visionImageData: Data?,
        history: [VegaMessage],
        messageID: String,
        generationID: UUID
    ) async throws {
        try Task.checkCancellation()

        if let visionImageData {
            try await streamCloudWithFallback(
                prompt: prompt,
                visionImageData: visionImageData,
                history: history,
                messageID: messageID,
                generationID: generationID,
                reasonLabel: "Vision"
            )
            return
        }

        switch selectedMode {
        case .onDevice:
            let handled = try await streamOnDevice(
                prompt: prompt,
                messageID: messageID,
                generationID: generationID,
                engineLabel: "On-Device • Manual"
            )
            if !handled {
                throw NSError(
                    domain: "VegaRouting",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "On-device Apple Intelligence is currently unavailable. Switch to Auto or Cloud."]
                )
            }

        case .cloud:
            try await streamCloudWithFallback(
                prompt: prompt,
                visionImageData: nil,
                history: history,
                messageID: messageID,
                generationID: generationID,
                reasonLabel: "Manual"
            )

        case .auto:
            let decision = evaluateAutoRoute(for: prompt)
            if decision.useCloud {
                do {
                    try await streamCloudWithFallback(
                        prompt: prompt,
                        visionImageData: nil,
                        history: history,
                        messageID: messageID,
                        generationID: generationID,
                        reasonLabel: decision.reason
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if routingPolicy == "only_in_cloud" || routingPolicy == "cloud_only" {
                        throw error
                    }
                    print("[Vega] Cloud route failed, falling back to On-Device:", describeError(error))
                    updateBotMessage(id: messageID, generationID: generationID, text: "")
                    let fallbackWorked = (try? await streamOnDevice(
                        prompt: prompt,
                        messageID: messageID,
                        generationID: generationID,
                        engineLabel: "On-Device • Fallback"
                    )) ?? false
                    if !fallbackWorked {
                        throw error
                    }
                }
            } else {
                do {
                    let handled = try await streamOnDevice(
                        prompt: prompt,
                        messageID: messageID,
                        generationID: generationID,
                        engineLabel: "On-Device • \(decision.reason)"
                    )
                    if handled { return }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    print("[Vega] On-Device failed, falling back to Cloud:", describeError(error))
                    if routingPolicy == "on_device" || routingPolicy == "only_on_device" {
                        throw error
                    }
                    updateBotMessage(id: messageID, generationID: generationID, text: "")
                }

                try await streamCloudWithFallback(
                    prompt: prompt,
                    visionImageData: nil,
                    history: history,
                    messageID: messageID,
                    generationID: generationID,
                    reasonLabel: "Fallback"
                )
            }
        }
    }

    private func evaluateAutoRoute(for prompt: String) -> (useCloud: Bool, reason: String) {
        switch routingPolicy {
        case "prefer_in_cloud", "prefer_cloud":
            return (true, "Prefer Cloud")
        case "cloud", "cloud_only", "only_in_cloud":
            return (true, "Cloud Only")
        case "on_device", "only_on_device":
            return (false, "On-Device Only")
        case "prefer_on_device":
            return (false, "Prefer Local")
        default:
            break
        }

        let wordCount = prompt.split { $0.isWhitespace || $0.isNewline }.count
        if prompt.count > 220 || wordCount > 40 {
            return (true, "Long Prompt")
        }

        let lower = prompt.lowercased()
        let complexTriggers = [
            "write code", "code", "debug", "algorithm", "architecture",
            "explain in detail", "deep dive", "compare", "analyze",
            "step by step", "step-by-step", "research", "pros and cons",
            "essay", "sql", "regex", "cybersecurity", "vulnerability"
        ]
        if complexTriggers.contains(where: { lower.contains($0) }) {
            return (true, "Complex Query")
        }

        return (false, "Fast Local")
    }

    private func streamOnDevice(
        prompt: String,
        messageID: String,
        generationID: UUID,
        engineLabel: String
    ) async throws -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                let session: LanguageModelSession
                if let existing = onDeviceSessionStorage as? LanguageModelSession {
                    session = existing
                } else {
                    session = LanguageModelSession(instructions: systemPrompt)
                    onDeviceSessionStorage = session
                }

                updateBotMessage(id: messageID, generationID: generationID, engine: engineLabel)
                let stream = session.streamResponse(to: prompt)
                for try await snapshot in stream {
                    try Task.checkCancellation()
                    updateBotMessage(id: messageID, generationID: generationID, text: snapshot.content)
                }
                return true
            }
        }
        #endif
        return false
    }

    private func streamCloudWithFallback(
        prompt: String,
        visionImageData: Data?,
        history: [VegaMessage],
        messageID: String,
        generationID: UUID,
        reasonLabel: String
    ) async throws {
        var candidates = [cloudModelName]
        for backup in cloudBackupModels where !candidates.contains(backup) {
            candidates.append(backup)
        }

        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        let chatHistory = buildValidChatHistory(from: history)
        var lastError: Error?

        for (offset, modelName) in candidates.enumerated() {
            try Task.checkCancellation()

            lastAttemptedCloudModel = modelName
            let suffix = offset == 0 ? reasonLabel : "Backup • \(reasonLabel)"
            updateBotMessage(
                id: messageID,
                generationID: generationID,
                text: "",
                engine: "Cloud • \(modelName) (\(suffix))"
            )

            do {
                let model = ai.generativeModel(
                    modelName: modelName,
                    systemInstruction: ModelContent(role: "system", parts: systemPrompt)
                )
                let chat = model.startChat(history: chatHistory)

                let contentStream: AsyncThrowingStream<GenerateContentResponse, Error>
                if let visionImageData {
                    let imagePart = InlineDataPart(data: visionImageData, mimeType: "image/jpeg")
                    contentStream = try chat.sendMessageStream(prompt, imagePart)
                } else {
                    contentStream = try chat.sendMessageStream(prompt)
                }

                for try await chunk in contentStream {
                    try Task.checkCancellation()
                    if let chunkText = chunk.text {
                        updateBotMessage(id: messageID, generationID: generationID, appendText: chunkText)
                    }
                }
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                print("[Vega] Cloud model \(modelName) failed:", describeError(error))

                guard botMessageIsEmpty(id: messageID), offset < candidates.count - 1 else {
                    throw error
                }
                try await Task.sleep(nanoseconds: 300_000_000)
            }
        }

        if let lastError {
            throw lastError
        }
    }

    private func buildValidChatHistory(from history: [VegaMessage]) -> [ModelContent] {
        var normalized: [(role: String, text: String)] = []

        for msg in history where !msg.text.isEmpty {
            let geminiRole = msg.role == "user" ? "user" : "model"

            if normalized.isEmpty && geminiRole != "user" {
                continue
            }

            if let last = normalized.last, last.role == geminiRole {
                normalized[normalized.count - 1].text += "\n" + msg.text
            } else {
                normalized.append((geminiRole, msg.text))
            }
        }

        if normalized.last?.role == "user" {
            normalized.removeLast()
        }

        return normalized.map { ModelContent(role: $0.role, parts: $0.text) }
    }

    private func describeError(_ error: Error) -> String {
        if case let GenerateContentError.internalError(underlying) = error {
            return "[\(lastAttemptedCloudModel)] \(underlying.localizedDescription) (\(underlying))"
        }
        return "[\(lastAttemptedCloudModel)] \(error.localizedDescription)"
    }

    private func saveMessage(_ message: VegaMessage, sessionID: String, uid: String) async {
        var payload: [String: Any] = [
            "role": message.role,
            "text": message.text,
            "engine": message.engine,
            "timestamp": Timestamp(date: message.timestamp)
        ]
        if let thumb = message.imageThumbnailBase64 {
            payload["imageThumbnailBase64"] = thumb
        }

        do {
            try await db
                .collection("users")
                .document(uid)
                .collection("sessions")
                .document(sessionID)
                .collection("messages")
                .document(message.id)
                .setData(payload)
        } catch {
            errorMessage = "Firestore save failed: \(error.localizedDescription)"
        }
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
