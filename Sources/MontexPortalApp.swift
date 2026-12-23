import SwiftUI
import UniformTypeIdentifiers

@main struct MontexPortalApp: App {
    var body: some Scene { WindowGroup { LauncherView() } }
}

@MainActor final class Launcher: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var progress = 0.0
    @Published var busy = false
    @Published var status = "Игровые файлы не установлены"
    @Published var imported = false
    private var task: URLSessionDownloadTask?
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    private var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    override init() { super.init(); check() }
    func check() {
        let folder = root.appendingPathComponent("Game/portal")
        imported = FileManager.default.fileExists(atPath: folder.appendingPathComponent("gameinfo.txt").path) && FileManager.default.fileExists(atPath: folder.appendingPathComponent("maps/testchmb_a_00.bsp").path)
        status = imported ? "Основные ресурсы найдены. Движок не подключён." : "Игровые файлы не установлены"
    }
    func download(_ address: String) {
        guard !busy, let url = URL(string: address), url.scheme == "https", url.host != nil else { status = "Укажите действительную HTTPS-ссылку"; return }
        busy = true; progress = 0; status = "Загрузка…"
        task = session.downloadTask(with: url); task?.resume()
    }
    func cancel() { task?.cancel() }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        Task { @MainActor in self.progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, (200...299).contains(response.statusCode) else { throw URLError(.badServerResponse) }
            let root = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dir = root.appendingPathComponent("Downloads", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(UUID().uuidString + "-" + (downloadTask.response?.suggestedFilename ?? "package.zip").replacingOccurrences(of: "/", with: "_"))
            try fm.moveItem(at: location, to: dest)
            Task { @MainActor in self.busy = false; self.progress = 1; self.status = "Файл сохранён в Downloads. Распакуйте и импортируйте папку portal." }
        } catch { Task { @MainActor in self.busy = false; self.status = error.localizedDescription } }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error { Task { @MainActor in self.busy = false; self.status = error.localizedDescription } }
    }
    func importFolder(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let source = fm.fileExists(atPath: url.appendingPathComponent("gameinfo.txt").path) ? url : url.appendingPathComponent("portal")
        guard fm.fileExists(atPath: source.appendingPathComponent("gameinfo.txt").path), fm.fileExists(atPath: source.appendingPathComponent("maps/testchmb_a_00.bsp").path) else { status = "Выберите оригинальную папку portal с gameinfo.txt и картами"; return }
        do {
            let game = root.appendingPathComponent("Game", isDirectory: true)
            try fm.createDirectory(at: game, withIntermediateDirectories: true)
            let dest = game.appendingPathComponent("portal")
            let staging = game.appendingPathComponent(UUID().uuidString)
            try fm.copyItem(at: source, to: staging)
            if fm.fileExists(atPath: dest.path) { _ = try fm.replaceItemAt(dest, withItemAt: staging) } else { try fm.moveItem(at: staging, to: dest) }
            check()
        } catch { status = error.localizedDescription }
    }
}

struct LauncherView: View {
    @StateObject private var model = Launcher()
    @AppStorage("downloadURL") private var address = ""
    @State private var picker = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack { Image(systemName: "circle.hexagongrid.fill").foregroundColor(.cyan); Text("MontexPortal").font(.headline); Spacer(); Text("v0.1").foregroundColor(.secondary) }
                ZStack {
                    RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.06))
                    HStack(spacing: 65) {
                        ForEach([Color.cyan, Color.orange], id: \.self) { color in Ellipse().stroke(color, lineWidth: 8).frame(width: 65, height: 145).shadow(color: color, radius: 15) }
                    }
                }.frame(height: 210)
                Text("PORTAL").font(.system(size: 48, weight: .black, design: .monospaced))
                Text("by montex (REMAKE)").font(.caption).padding(8).background(Color.blue).clipShape(Capsule())
                Label(model.status, systemImage: model.imported ? "checkmark.circle" : "info.circle").font(.subheadline)
                TextField("HTTPS-ссылка на пакет", text: $address).textFieldStyle(.roundedBorder).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                Button { model.download(address) } label: { Label("Скачать файлы", systemImage: "arrow.down.circle").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).disabled(model.busy)
                if model.busy { ProgressView(value: model.progress); Button("Отменить") { model.cancel() } }
                Button { picker = true } label: { Label("Импортировать папку", systemImage: "folder").frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(model.busy)
                Button {} label: { Label("PLAY — движок не подключён", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(true)
                Text("iOS 15+ • ARM64 • Launcher prototype").font(.caption).foregroundColor(.secondary)
            }.padding(24)
        }.background(Color(red: 0.055, green: 0.065, blue: 0.085).ignoresSafeArea()).preferredColorScheme(.dark)
        .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { result in
            switch result { case .success(let url): model.importFolder(url); case .failure(let error): model.status = error.localizedDescription }
        }
    }
}
