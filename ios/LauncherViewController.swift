import UIKit
import Metal
import QuartzCore
import UniformTypeIdentifiers
import os

@_silgen_name("MafiaEngine_SetGameDataPath")
func MafiaEngine_SetGameDataPath(_ path: UnsafePointer<CChar>)

@_silgen_name("MafiaEngine_SetSavesPath")
func MafiaEngine_SetSavesPath(_ path: UnsafePointer<CChar>)

@_silgen_name("MafiaEngine_ConfigureGraphics")
func MafiaEngine_ConfigureGraphics(_ renderScale: Float, _ targetFPS: Int32, _ metalLayer: UnsafeMutableRawPointer)

@_silgen_name("MafiaEngine_StartGame")
func MafiaEngine_StartGame()

@_silgen_name("DXMT_PurgeUnusedResources")
func DXMT_PurgeUnusedResources() -> UInt64

@_silgen_name("MafiaLog_Init")
func MafiaLog_Init(_ path: UnsafePointer<CChar>)

@_silgen_name("MafiaLog_Write")
func MafiaLog_Write(_ tag: UnsafePointer<CChar>, _ message: UnsafePointer<CChar>)

final class LauncherViewController: UIViewController, UIDocumentPickerDelegate {
    private static let kBookmarkKey = "MafiaDE.GameDataBookmark"
    private static let kTargetFPSKey = "MafiaDE.TargetFPS"
    private static let kRenderScaleKey = "MafiaDE.RenderScale"
    private static let kRequiredSubdirs = ["sds_retail", "audio"]
    private static let kJetsamBudgetMB: Double = 3600.0

    private var selectedGameDataURL: URL?
    private var isAccessingSecurityScope = false
    private var targetFPS: Int = 30
    private var renderScale: Float = 0.75
    private var metalLayer: CAMetalLayer?
    private var virtualPad: VirtualXInputOverlay?

    private let statusTextView = UITextView()
    private let ramLabel = UILabel()
    private let launchButton = UIButton(type: .system)
    private let fpsSegmentedControl = UISegmentedControl(items: ["30 FPS", "40 FPS"])
    private let scaleSegmentedControl = UISegmentedControl(items: ["75% (900p)", "65% (780p)"])

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1.0)
        setupUI()
        updateMemoryStatus()

        // Jetsam protection: purge unused Metal textures/buffers on MemoryWarning
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
        // A16 thermal throttling guard: drop render scale to 60% when serious/critical
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onThermalStateChanged),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil
        )

        if !restoreBookmarkIfAvailable() {
            autoDetectDocumentsGameData()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if isAccessingSecurityScope, let url = selectedGameDataURL {
            url.stopAccessingSecurityScopedResource()
        }
    }

    @objc private func onMemoryWarning() {
        let freedBytes = DXMT_PurgeUnusedResources()
        let freedMB = Double(freedBytes) / (1024.0 * 1024.0)
        updateMemoryStatus()
        statusTextView.text += String(format: "\n[Jetsam] Очищено кэша DXMT: %.1f МБ", freedMB)
    }

    @objc private func onThermalStateChanged() {
        let state = ProcessInfo.processInfo.thermalState
        if state == .serious || state == .critical {
            renderScale = 0.60
            if let layer = metalLayer {
                let s = UIScreen.main.nativeScale
                layer.drawableSize = CGSize(
                    width: view.bounds.width * s * CGFloat(renderScale),
                    height: view.bounds.height * s * CGFloat(renderScale)
                )
                MafiaEngine_ConfigureGraphics(renderScale, Int32(targetFPS), Unmanaged.passUnretained(layer).toOpaque())
            }
            statusTextView.text += "\n[Thermal] Снижен рендер-скейл до 60% для защиты A16."
        }
    }

    private func setupUI() {
        let title = UILabel()
        title.text = "MAFIA: DEFINITIVE EDITION"
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = .white
        title.textAlignment = .center

        ramLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        ramLabel.textColor = .systemYellow
        ramLabel.textAlignment = .center

        statusTextView.backgroundColor = UIColor(white: 0.1, alpha: 1.0)
        statusTextView.textColor = .white
        statusTextView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusTextView.isEditable = false
        statusTextView.layer.cornerRadius = 10

        let pickBtn = UIButton(type: .system)
        pickBtn.setTitle("Выбрать папку GameData", for: .normal)
        pickBtn.setTitleColor(.white, for: .normal)
        pickBtn.backgroundColor = UIColor(white: 0.2, alpha: 1.0)
        pickBtn.layer.cornerRadius = 10
        pickBtn.addTarget(self, action: #selector(onSelectFolder), for: .touchUpInside)

        fpsSegmentedControl.selectedSegmentIndex = 0
        fpsSegmentedControl.addTarget(self, action: #selector(onFPSChanged), for: .valueChanged)

        scaleSegmentedControl.selectedSegmentIndex = 0
        scaleSegmentedControl.addTarget(self, action: #selector(onScaleChanged), for: .valueChanged)

        launchButton.setTitle("Запустить игру", for: .normal)
        launchButton.setTitleColor(.white, for: .normal)
        launchButton.backgroundColor = UIColor(red: 0.72, green: 0.14, blue: 0.14, alpha: 1.0)
        launchButton.layer.cornerRadius = 12
        launchButton.isEnabled = false
        launchButton.alpha = 0.5
        launchButton.addTarget(self, action: #selector(onLaunch), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, ramLabel, statusTextView, pickBtn, fpsSegmentedControl, scaleSegmentedControl, launchButton])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            statusTextView.heightAnchor.constraint(equalToConstant: 180),
            pickBtn.heightAnchor.constraint(equalToConstant: 44),
            launchButton.heightAnchor.constraint(equalToConstant: 50)
        ])
    }

    @objc private func onFPSChanged() {
        targetFPS = fpsSegmentedControl.selectedSegmentIndex == 1 ? 40 : 30
        UserDefaults.standard.set(targetFPS, forKey: Self.kTargetFPSKey)
    }

    @objc private func onScaleChanged() {
        renderScale = scaleSegmentedControl.selectedSegmentIndex == 1 ? 0.65 : 0.75
        UserDefaults.standard.set(renderScale, forKey: Self.kRenderScaleKey)
    }

    private func updateMemoryStatus() {
        let availMB = Double(os_proc_available_memory()) / (1024.0 * 1024.0)
        ramLabel.text = String(format: "ОЗУ: %.0f МБ / Jetsam ~%.0f МБ", availMB, Self.kJetsamBudgetMB)
    }

    private func autoDetectDocumentsGameData() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let candidate = docs.appendingPathComponent("GameData", isDirectory: true)
        if FileManager.default.fileExists(atPath: candidate.path) {
            selectedGameDataURL = candidate
            validateGameData(at: candidate)
        } else {
            statusTextView.text = "Папка Documents/GameData не найдена."
        }
    }

    private func restoreBookmarkIfAvailable() -> Bool {
        guard let data = UserDefaults.standard.data(forKey: Self.kBookmarkKey) else { return false }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return false
        }
        isAccessingSecurityScope = url.startAccessingSecurityScopedResource()
        selectedGameDataURL = url
        validateGameData(at: url)
        return true
    }

    @objc private func onSelectFolder() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if isAccessingSecurityScope, let old = selectedGameDataURL {
            old.stopAccessingSecurityScopedResource()
        }
        isAccessingSecurityScope = url.startAccessingSecurityScopedResource()
        selectedGameDataURL = url
        if let bm = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(bm, forKey: Self.kBookmarkKey)
        }
        validateGameData(at: url)
    }

    private func validateGameData(at url: URL) {
        let fm = FileManager.default
        var lines = ["Путь: \(url.lastPathComponent)"]
        var ok = true
        for dir in Self.kRequiredSubdirs {
            let exists = fm.fileExists(atPath: url.appendingPathComponent(dir).path)
            lines.append(exists ? "[OK] \(dir)/" : "[MISSING] \(dir)/")
            if !exists { ok = false }
        }
        statusTextView.text = lines.joined(separator: "\n")
        launchButton.isEnabled = ok
        launchButton.alpha = ok ? 1.0 : 0.5
    }

    @objc private func onLaunch() {
        guard let url = selectedGameDataURL, let device = MTLCreateSystemDefaultDevice() else { return }
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.frame = view.bounds
        let scale = UIScreen.main.nativeScale
        layer.drawableSize = CGSize(width: view.bounds.width * scale * CGFloat(renderScale),
                                    height: view.bounds.height * scale * CGFloat(renderScale))
        view.layer.addSublayer(layer)
        metalLayer = layer

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let saves = docs.appendingPathComponent("Saves", isDirectory: true)
        try? FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true)

        url.path.withCString { MafiaEngine_SetGameDataPath($0) }
        saves.path.withCString { MafiaEngine_SetSavesPath($0) }
        MafiaEngine_ConfigureGraphics(renderScale, Int32(targetFPS), Unmanaged.passUnretained(layer).toOpaque())
        DispatchQueue.global(qos: .userInteractive).async { MafiaEngine_StartGame() }
    }
}
