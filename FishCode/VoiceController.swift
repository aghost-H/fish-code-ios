import AVFoundation
import Speech
import UIKit

/// 語音輸入畫面。手機支援時只在手機上辨識，不支援時由 Apple 的語音服務辨識。
final class VoiceController: UIViewController {
    enum Result { case said([String]), failed(String), cancelled }

    private let words: [String]
    private let done: (Result) -> Void
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-TW"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var heard: [String] = []
    private var timer: Timer?
    private var finished = false
    private let text = UILabel()

    init(words: [String], done: @escaping (Result) -> Void) {
        self.words = words
        self.done = done
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        isModalInPresentation = true
        sheetPresentationController?.detents = [.medium()]
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title = UILabel()
        title.text = "請說編號、魚名、貨主或船名"
        title.font = .preferredFont(forTextStyle: .headline)
        text.text = "準備中…"
        text.font = .preferredFont(forTextStyle: .title1)
        for l in [title, text] {
            l.textAlignment = .center
            l.numberOfLines = 0
            l.adjustsFontForContentSizeCategory = true
        }
        let ok = button("說完了", filled: true) { [weak self] in self?.stopListening() }
        let no = button("取消", filled: false) { [weak self] in self?.finish(.cancelled) }
        let s = UIStackView(arrangedSubviews: [title, text, ok, no])
        s.axis = .vertical
        s.spacing = 20
        s.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(s)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: g.topAnchor, constant: 32),
            s.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 24),
            s.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -24)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(leave), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        askPermission()
    }

    @objc private func leave() { finish(.cancelled) }

    private func button(_ t: String, filled: Bool, _ act: @escaping () -> Void) -> UIButton {
        var c = filled ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        c.title = t
        c.buttonSize = .large
        return UIButton(configuration: c, primaryAction: UIAction { _ in act() })
    }

    private func askPermission() {
        let denied = "沒有語音權限。請到「設定」找到這個 app，打開「麥克風」和「語音辨識」。"
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard status == .authorized else { self?.finish(.failed(denied)); return }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if granted { self?.listen() } else { self?.finish(.failed(denied)) }
                    }
                }
            }
        }
    }

    private func listen() {
        guard !finished else { return }
        guard let recognizer, recognizer.isAvailable else {
            finish(.failed("目前無法使用語音辨識，請稍後再試或改用打字。"))
            return
        }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        r.contextualStrings = words
        r.taskHint = .search
        request = r
        do {
            let a = AVAudioSession.sharedInstance()
            try a.setCategory(.record, mode: .measurement, options: .duckOthers)
            try a.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in r.append(buffer) }
            engine.prepare()
            try engine.start()
        } catch {
            finish(.failed("麥克風無法使用，可能正在通話中。"))
            return
        }
        text.text = "請說…"
        wait(8)
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            let said = result?.transcriptions.map(\.formattedString).filter { !$0.isEmpty } ?? []
            let final = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                guard let self, !self.finished else { return }
                if !said.isEmpty {
                    self.heard = said
                    self.text.text = said[0]
                    if self.engine.isRunning { self.wait(1.5) } // 停頓 1.5 秒就當作說完
                }
                if final || failed { self.finish(.said(self.heard)) }
            }
        }
    }

    private func wait(_ seconds: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.stopListening() }
    }

    /// 停止收音，等最後結果；3 秒內沒有回來就用目前聽到的。
    private func stopListening() {
        guard !finished else { return }
        guard engine.isRunning else { finish(heard.isEmpty ? .cancelled : .said(heard)); return }
        stopAudio()
        request?.endAudio()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.finish(.said(self.heard))
        }
    }

    private func stopAudio() {
        guard engine.isRunning else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    private func finish(_ r: Result) {
        guard !finished else { return }
        finished = true
        timer?.invalidate()
        stopAudio()
        task?.cancel()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let done = self.done
        dismiss(animated: true) { done(r) }
    }
}
