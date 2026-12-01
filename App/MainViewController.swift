import UIKit
import ReplayKit

final class MainViewController: UIViewController {
    private let pip = PiPManager()
    private let server = FrameServer()
    private let audio = SilentAudio()
    private let defaults = UserDefaults.standard

    private let connLabel = UILabel()
    private let statusLabel = UILabel()
    private let modeControl = UISegmentedControl(items: ["Legit", "Rage"])
    private let commonSwitch = UISwitch()
    private let swipeSwitch = UISwitch()
    private let timerControl = UISegmentedControl(items: ["Off", "3 s", "5 s", "8 s"])
    private let timerValues = [0, 3, 5, 8]

    private var latest = Engine.Snapshot()
    private var refreshTimer: Timer?
    private var autoTimer: Timer?
    private var autoPaused = false
    private var shownIndex = -1
    private var shownWord = ""
    private var pulse = false

    private var rage: Bool { modeControl.selectedSegmentIndex == 1 }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = OverlayRenderer.bg
        buildUI()

        pip.setup()
        pip.onSkip = { forward in forward ? Engine.shared.next(accepted: true) : Engine.shared.previous() }
        pip.onPlayPause = { [weak self] playing in
            self?.autoPaused = !playing
            self?.applySettings()
        }

        Engine.shared.onSnapshot = { [weak self] s in self?.apply(s) }
        server.onFrame = { image in Engine.shared.handle(frame: image) }
        server.onConnectionChange = { [weak self] on in
            DispatchQueue.main.async {
                self?.connLabel.text = on ? "● Screen reading is ON" : "○ Screen reading is off"
                self?.connLabel.textColor = on ? OverlayRenderer.teal : UIColor(white: 0.7, alpha: 1)
            }
        }
        server.start()
        audio.start()
        applySettings()
        render()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.pulse.toggle()
            self.render()
        }
    }

    // MARK: UI

    private func buildUI() {
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16)
        ])

        let title = label("WH Helper", size: 30, weight: .heavy)
        stack.addArrangedSubview(title)
        connLabel.text = "○ Screen reading is off"
        connLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        connLabel.textColor = UIColor(white: 0.7, alpha: 1)
        stack.addArrangedSubview(connLabel)

        // Step 1: broadcast picker
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        if let id = Bundle.main.bundleIdentifier { picker.preferredExtension = id + ".Broadcast" }
        picker.showsMicrophoneButton = false
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.widthAnchor.constraint(equalToConstant: 56).isActive = true
        picker.heightAnchor.constraint(equalToConstant: 56).isActive = true
        picker.backgroundColor = OverlayRenderer.dim
        picker.layer.cornerRadius = 14
        let step1Text = label("1. Tap the record button, pick \"WH Helper Screen Reader\" if asked, then \"Start Broadcast\".",
                              size: 15, weight: .regular)
        let row1 = UIStackView(arrangedSubviews: [picker, step1Text])
        row1.spacing = 12
        row1.alignment = .center
        stack.addArrangedSubview(row1)

        // Step 2: floating window
        let pipButton = UIButton(type: .system)
        pipButton.setTitle("2. Start floating window", for: .normal)
        pipButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .bold)
        pipButton.backgroundColor = OverlayRenderer.teal
        pipButton.setTitleColor(OverlayRenderer.bg, for: .normal)
        pipButton.layer.cornerRadius = 14
        pipButton.heightAnchor.constraint(equalToConstant: 52).isActive = true
        pipButton.addTarget(self, action: #selector(startPiP), for: .touchUpInside)
        stack.addArrangedSubview(pipButton)
        stack.addArrangedSubview(label("3. Open the game. Drag the floating window into the empty green space right above the board (pinch it to make it bigger). Swipe the word it shows. It stays until the game's WORDS counter goes up.",
                                       size: 14, weight: .regular, color: UIColor(white: 0.75, alpha: 1)))

        // Preview (this is the view that becomes the floating window)
        pip.view.translatesAutoresizingMaskIntoConstraints = false
        pip.view.backgroundColor = .black
        pip.view.layer.cornerRadius = 12
        pip.view.clipsToBounds = true
        let holder = UIView()
        holder.addSubview(pip.view)
        NSLayoutConstraint.activate([
            pip.view.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            pip.view.topAnchor.constraint(equalTo: holder.topAnchor),
            pip.view.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            pip.view.widthAnchor.constraint(equalToConstant: 320),
            pip.view.heightAnchor.constraint(equalToConstant: 180)
        ])
        stack.addArrangedSubview(holder)

        statusLabel.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        statusLabel.textColor = UIColor(white: 0.75, alpha: 1)
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        stack.addArrangedSubview(statusLabel)

        // Settings
        modeControl.selectedSegmentIndex = defaults.integer(forKey: "mode")
        modeControl.addTarget(self, action: #selector(settingsChanged), for: .valueChanged)
        stack.addArrangedSubview(section("Mode"))
        stack.addArrangedSubview(modeControl)
        stack.addArrangedSubview(label("Legit mixes cheap and long words so it looks natural. Rage gives every word, highest points first.",
                                       size: 13, weight: .regular, color: UIColor(white: 0.65, alpha: 1)))

        commonSwitch.isOn = defaults.object(forKey: "common") as? Bool ?? true
        commonSwitch.addTarget(self, action: #selector(settingsChanged), for: .valueChanged)
        stack.addArrangedSubview(switchRow("Common words only", commonSwitch))

        swipeSwitch.isOn = defaults.object(forKey: "swipe") as? Bool ?? true
        swipeSwitch.addTarget(self, action: #selector(settingsChanged), for: .valueChanged)
        stack.addArrangedSubview(switchRow("Next word when the game accepts it", swipeSwitch))

        stack.addArrangedSubview(section("Also skip ahead on a timer"))
        timerControl.selectedSegmentIndex = defaults.integer(forKey: "timer")
        timerControl.addTarget(self, action: #selector(settingsChanged), for: .valueChanged)
        stack.addArrangedSubview(timerControl)

        let prev = smallButton("◀ Back", #selector(prevTapped))
        let skip = smallButton("Rejected", #selector(skipTapped))
        let next = smallButton("Next ▶", #selector(nextTapped))
        let rescan = smallButton("Re-read", #selector(rescanTapped))
        let buttons = UIStackView(arrangedSubviews: [prev, skip, next, rescan])
        buttons.distribution = .fillEqually
        buttons.spacing = 8
        stack.addArrangedSubview(buttons)
        let debugButton = smallButton("Save what it sees to Photos (for troubleshooting)", #selector(saveDebug))
        stack.addArrangedSubview(debugButton)
        stack.addArrangedSubview(label("In the floating window: ⏩ = next word, ⏪ = previous word, ⏸ = pause auto-next.",
                                       size: 13, weight: .regular, color: UIColor(white: 0.65, alpha: 1)))
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor = .white) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.numberOfLines = 0
        return l
    }

    private func section(_ text: String) -> UILabel {
        label(text.uppercased(), size: 12, weight: .bold, color: UIColor(white: 0.6, alpha: 1))
    }

    private func switchRow(_ text: String, _ sw: UISwitch) -> UIView {
        sw.onTintColor = OverlayRenderer.teal
        let row = UIStackView(arrangedSubviews: [label(text, size: 16, weight: .medium), sw])
        row.alignment = .center
        row.spacing = 8
        return row
    }

    private func smallButton(_ title: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        b.setTitleColor(.white, for: .normal)
        b.backgroundColor = OverlayRenderer.dim
        b.layer.cornerRadius = 10
        b.heightAnchor.constraint(equalToConstant: 42).isActive = true
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    // MARK: actions

    @objc private func startPiP() {
        render()
        if pip.controller == nil {
            statusLabel.text = "This iPhone doesn't support the floating window (Picture in Picture)."
            return
        }
        pip.start()
    }

    @objc private func settingsChanged() {
        defaults.set(modeControl.selectedSegmentIndex, forKey: "mode")
        defaults.set(commonSwitch.isOn, forKey: "common")
        defaults.set(swipeSwitch.isOn, forKey: "swipe")
        defaults.set(timerControl.selectedSegmentIndex, forKey: "timer")
        applySettings()
        render()
    }

    private func applySettings() {
        Engine.shared.configure(rage: rage, commonOnly: commonSwitch.isOn,
                                swipeAdvance: swipeSwitch.isOn && !autoPaused)
        restartAutoTimer()
    }

    @objc private func prevTapped() { Engine.shared.previous() }
    @objc private func skipTapped() { Engine.shared.next(accepted: false) }
    @objc private func nextTapped() { Engine.shared.next(accepted: true) }
    @objc private func rescanTapped() { Engine.shared.rescan() }

    @objc private func saveDebug() {
        Engine.shared.debugImage { [weak self] img in
            guard let img else {
                self?.statusLabel.text = "Nothing captured yet. Start screen reading and open the game first."
                return
            }
            UIImageWriteToSavedPhotosAlbum(UIImage(cgImage: img), nil, nil, nil)
            self?.statusLabel.text = "Saved to Photos. Red boxes = letters it read, green = the board it found."
        }
    }

    // MARK: updates

    private func apply(_ s: Engine.Snapshot) {
        latest = s
        let word = s.current?.word ?? ""
        if s.index != shownIndex || word != shownWord {
            shownIndex = s.index
            shownWord = word
            restartAutoTimer()
        }
        statusLabel.text = s.letters.isEmpty
            ? s.status
            : "\(s.status) · board max \(s.totalPossible) pts"
        render()
    }

    private func restartAutoTimer() {
        autoTimer?.invalidate()
        autoTimer = nil
        let idx = max(0, timerControl.selectedSegmentIndex)
        let seconds = timerValues[min(idx, timerValues.count - 1)]
        guard seconds > 0, !autoPaused, latest.current != nil else { return }
        autoTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { _ in
            Engine.shared.next(accepted: true)
        }
    }

    private func render() {
        pip.show(OverlayRenderer.render(latest, rage: rage, pulse: pulse))
    }
}
