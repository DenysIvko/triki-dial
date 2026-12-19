import AVFoundation
import AppKit
import Speech

// One explicit recording at a time. Audio is never written to disk or sent to a cloud recognizer.
final class Dictation {
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognizer: SFSpeechRecognizer?
    private var timer: Timer?
    private var generation = UUID()
    private var field: AXUIElement?
    private var process: pid_t = 0
    private var result = ""
    var message: (String, Bool) -> Void = { _, _ in }
    var active: Bool { task != nil }

    private func editableField(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var object: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &object) == .success,
            let object, CFGetTypeID(object) == AXUIElementGetTypeID()
        else { return nil }
        let field = object as! AXUIElement
        var sub: CFTypeRef?
        AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &sub)
        guard sub as? String != kAXSecureTextFieldSubrole else { return nil }
        var canSet = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &canSet) == .success,
            canSet.boolValue
        else { return nil }
        return field
    }
    func start(language: String, pid: pid_t) {
        guard !active else { return }
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            return message("Allow Accessibility, then retry", false)
        }
        guard let field = editableField(pid) else { return message("Select an editable text field first", false) }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
            recognizer.supportsOnDeviceRecognition
        else { return message("Offline speech unavailable. Choose another language in App.", false) }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            SFSpeechRecognizer.requestAuthorization { _ in }
            return message("Allow speech recognition, then try again", false)
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return message("Allow Speech Recognition in Privacy", false)
        }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return message("Allow microphone access, then try again", false)
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return message("Allow Microphone in Privacy", false)
        }
        let audio = AVAudioEngine()
        let node = audio.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            return message("Microphone unavailable", false)
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.request = request
        self.recognizer = recognizer
        self.engine = audio
        self.field = field
        process = pid
        let token = generation
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        do { try audio.start() } catch {
            cancel()
            return message("Cannot start microphone", false)
        }
        task = recognizer.recognitionTask(with: request) { [weak self] value, error in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                if let value { self.result = value.bestTranscription.formattedString }
                if value?.isFinal == true {
                    self.finish()
                } else if error != nil {
                    self.cancel()
                    self.message("Speech recognition stopped", false)
                }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { [weak self] _ in self?.stop() }
        message("Listening on this Mac", true)
    }
    private func stopAudio() {
        timer?.invalidate()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
    }
    func stop() {
        guard active, engine != nil else { return }
        stopAudio()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.finish() }
    }
    private func finish() {
        let text = result
        let pid = process
        let origin = field
        cancel()
        guard !text.isEmpty else { return message("No words heard", false) }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, let origin,
            let current = editableField(pid), CFEqual(origin, current),
            AXUIElementSetAttributeValue(current, kAXSelectedTextAttribute as CFString, text as CFString)
                == .success
        else {
            return message("Text field changed. Dictation discarded.", false)
        }
        message("Text inserted", false)
    }
    func cancel() {
        generation = UUID()
        stopAudio()
        task?.cancel()
        task = nil
        recognizer = nil
        field = nil
        result = ""
    }
}
