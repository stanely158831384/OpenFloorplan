import SwiftUI

#if canImport(Speech) && canImport(AVFoundation)
import AVFoundation
import Speech
#endif

public struct AIInterviewView: View {
    @ObservedObject private var viewModel: LeadFlowViewModel
    @StateObject private var speechInput = ScopeSpeechInputController()

    public init(viewModel: LeadFlowViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 12) {
            header
            debugPanel
            chatTimeline
            inputBar
            actionBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(PrototypeDesignSystem.bg.ignoresSafeArea())
        .navigationTitle("AI Interview")
        .inlineNavigationBarTitleDisplayModeIfSupported()
        .onAppear {
            viewModel.startScopeAgentConversationIfNeeded()
        }
        .onDisappear {
            speechInput.stopRecording()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Scope Interview Chat")
                .font(.system(size: 26, weight: .bold))
            Text("Chat with the agent. It will clean your scope list, ask follow-up questions, then generate summary.")
                .font(.subheadline)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var debugPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Parser Debug")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
                .textCase(.uppercase)

            Text("Source: \(viewModel.scopeParseDebugSource)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !viewModel.scopeParseDebugRawInput.isEmpty {
                Text("Raw: \(viewModel.scopeParseDebugRawInput)")
                    .font(.footnote)
            }

            if !viewModel.scopeParseDebugItems.isEmpty {
                ForEach(Array(viewModel.scopeParseDebugItems.enumerated()), id: \.offset) { index, item in
                    Text("\(index + 1). \(item)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .prototypeCard()
    }

    private var chatTimeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.scopeAgentChatMessages) { message in
                        chatBubble(message)
                            .id(message.id)
                    }

                    if let waitingHint = viewModel.scopeAgentWaitingHint {
                        waitingBubble(waitingHint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
            .prototypeCard()
            .onChange(of: viewModel.scopeAgentChatMessages.count) { _, _ in
                guard let lastID = viewModel.scopeAgentChatMessages.last?.id else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    private func chatBubble(_ message: LeadFlowViewModel.ScopeAgentChatMessage) -> some View {
        HStack {
            if message.isUser { Spacer(minLength: 34) }

            Text(message.text)
                .font(.body)
                .foregroundStyle(message.isUser ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(message.isUser ? PrototypeDesignSystem.brand : PrototypeDesignSystem.field)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)

            if !message.isUser { Spacer(minLength: 34) }
        }
    }

    private func waitingBubble(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .font(.footnote)
                .foregroundStyle(PrototypeDesignSystem.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(PrototypeDesignSystem.field.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TextField("Type your reply...", text: $viewModel.scopeAgentInputText, axis: .vertical)
                    .lineLimit(1 ... 4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PrototypeDesignSystem.field)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    Task {
                        await speechInput.toggleRecording(currentText: viewModel.scopeAgentInputText) { recognized in
                            viewModel.scopeAgentInputText = recognized
                        }
                    }
                } label: {
                    Image(systemName: speechInput.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .tint(speechInput.isRecording ? .red : PrototypeDesignSystem.brand)

                Button("Send") {
                    Task {
                        await viewModel.submitScopeAgentInput()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)
                .disabled(viewModel.scopeAgentInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let message = speechInput.statusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            if let message = viewModel.manualSaveStatusMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 10) {
                Button("Restart Chat") {
                    viewModel.resetScopeAgentConversation()
                }
                .buttonStyle(.bordered)

                Button("Save Archive") {
                    Task {
                        await viewModel.saveDraftManually()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)

                NavigationLink("Review & Send") {
                    ReviewAndSendView(viewModel: viewModel)
                }
                .buttonStyle(.borderedProminent)
                .tint(PrototypeDesignSystem.brand)
            }
        }
        .prototypeCard()
    }
}

@MainActor
private final class ScopeSpeechInputController: ObservableObject {
    @Published var isRecording: Bool = false
    @Published var statusMessage: String?

    #if canImport(Speech) && canImport(AVFoundation)
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var seedText: String = ""
    private var shouldIgnoreRecognizerCallbacks: Bool = false
    #endif

    func toggleRecording(currentText: String, onText: @escaping (String) -> Void) async {
        if isRecording {
            stopRecording()
            return
        }
        await startRecording(currentText: currentText, onText: onText)
    }

    func stopRecording() {
        #if canImport(Speech) && canImport(AVFoundation)
        shouldIgnoreRecognizerCallbacks = true
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        #endif
        isRecording = false
        statusMessage = nil
    }

    private func startRecording(currentText: String, onText: @escaping (String) -> Void) async {
        #if canImport(Speech) && canImport(AVFoundation)
        guard await requestPermissions() else { return }
        guard let recognizer, recognizer.isAvailable else {
            statusMessage = "Speech recognition is currently unavailable."
            return
        }

        stopRecording()
        seedText = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        shouldIgnoreRecognizerCallbacks = false
        statusMessage = "Listening..."

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
        }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            statusMessage = "Unable to activate microphone: \(error.localizedDescription)"
            stopRecording()
            return
        }
        #endif

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            statusMessage = "Microphone failed to start: \(error.localizedDescription)"
            stopRecording()
            return
        }

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                guard !self.shouldIgnoreRecognizerCallbacks else { return }

                if let result {
                    let transcript = result.bestTranscription.formattedString
                    let merged = self.seedText.isEmpty ? transcript : "\(self.seedText) \(transcript)"
                    let normalizedMerged = merged.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !normalizedMerged.isEmpty {
                        onText(normalizedMerged)
                    }
                    if result.isFinal {
                        self.stopRecording()
                    }
                }

                if let error {
                    self.statusMessage = "Voice input stopped: \(error.localizedDescription)"
                    self.stopRecording()
                }
            }
        }

        isRecording = true
        #else
        statusMessage = "Speech input is not supported on this platform."
        #endif
    }

    private func requestPermissions() async -> Bool {
        #if canImport(Speech) && canImport(AVFoundation)
        let speechAuthorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }

        guard speechAuthorized else {
            statusMessage = "Please allow Speech Recognition access in Settings."
            return false
        }

        #if os(iOS)
        let micAuthorized = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        #else
        let micAuthorized = true
        #endif

        guard micAuthorized else {
            statusMessage = "Please allow Microphone access in Settings."
            return false
        }

        return true
        #else
        return false
        #endif
    }
}
