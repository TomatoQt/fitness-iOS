import GymBoyCore
import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @EnvironmentObject private var model: AppModel

    @State private var showRestoreConfirm = false
    @State private var pendingRestoreURL: URL?
    @State private var showBackupExporter = false
    @State private var showBackupImporter = false
    @State private var backupDocument: JSONBackupDocument?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    var body: some View {
        List {
            Section {
                Button("完整备份…") { prepareFullBackup() }
                Button("从完整备份恢复…") { showBackupImporter = true }
            }

            Section("备份与目录") {
                Button("打开数据文件夹说明") {
                    present("数据目录", "数据库位于：\n\(model.dataDirectory.path)\n\n可在「文件」App 的「我的 iPhone / On My iPhone」中查看应用容器（需通过分享或备份导出访问）。")
                }
                Button("打开自动备份说明") {
                    present(
                        "自动备份",
                        "每天第一次启动时自动备份到：\n\(model.backupDirectory.path)\n保留最近 \(BackupService.autoKeep) 份（gym_boy_YYYYMMDD.db）。"
                    )
                }
                if let files = try? FileManager.default.contentsOfDirectory(
                    at: model.backupDirectory,
                    includingPropertiesForKeys: [.contentModificationDateKey]
                )
                .filter({ $0.pathExtension == "db" })
                .sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
                    ForEach(files.prefix(5), id: \.path) { url in
                        Text(url.lastPathComponent)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("备份")
        .confirmationDialog(
            "恢复完整备份将替换当前全部数据，当前数据会先自动快照到备份文件夹。确定继续？",
            isPresented: $showRestoreConfirm,
            titleVisibility: .visible
        ) {
            Button("恢复", role: .destructive) { performRestore() }
            Button("取消", role: .cancel) { pendingRestoreURL = nil }
        }
        .fileExporter(
            isPresented: $showBackupExporter,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "GymBoy完整备份_\(DateISO.string(Date()))"
        ) { result in
            switch result {
            case .success(let url):
                model.statusMessage = "已完整备份到 \(url.lastPathComponent)"
                present("备份完成", "可通过「从完整备份恢复」在本机或其他设备上恢复。")
            case .failure(let error):
                present("备份失败", error.localizedDescription)
            }
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                pendingRestoreURL = url
                showRestoreConfirm = true
            case .failure(let error):
                present("恢复失败", error.localizedDescription)
            }
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: { Text(alertMessage) }
    }

    private func prepareFullBackup() {
        do {
            let url = try TempExport.makeURL(filename: "GymBoy完整备份_\(DateISO.string(Date())).json")
            _ = try BackupService.saveFull(db: model.database, path: url)
            let data = try Data(contentsOf: url)
            backupDocument = JSONBackupDocument(data: data)
            showBackupExporter = true
        } catch {
            present("备份失败", error.localizedDescription)
        }
    }

    private func performRestore() {
        guard let url = pendingRestoreURL else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
            pendingRestoreURL = nil
        }
        do {
            let safety = try BackupService.snapshot(
                db: model.database,
                backupDir: model.backupDirectory,
                reason: "before_restore"
            )
            let doc = try BackupService.loadFull(path: url)
            let count = try model.database.restore(doc)
            model.bumpRefresh("已从完整备份恢复 \(count) 条训练记录（恢复前已备份为 \(safety.lastPathComponent)）")
            present("恢复完成", "已恢复 \(count) 条训练记录。恢复前快照：\(safety.lastPathComponent)")
        } catch {
            present("恢复失败", "\(error.localizedDescription)\n\n当前数据没有被修改。")
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

struct MoreView: View {
    @EnvironmentObject private var model: AppModel

    @State private var showDemoConfirm = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    var body: some View {
        NavigationStack {
            List {
                Section("训练") {
                    NavigationLink {
                        BodyView()
                    } label: {
                        Label("身体数据", systemImage: "figure.stand")
                    }
                    NavigationLink {
                        ExerciseManagerView()
                    } label: {
                        Label("管理动作", systemImage: "list.bullet")
                    }
                }

                Section("数据") {
                    NavigationLink {
                        ExportAllView()
                    } label: {
                        Label("导出全部", systemImage: "square.and.arrow.up")
                    }
                    NavigationLink {
                        BackupView()
                    } label: {
                        Label("备份与恢复", systemImage: "externaldrive")
                    }
                    NavigationLink("从 CSV 导入") { ImportCSVView() }
                }

                Section("工具") {
                    Button("加载演示数据…", role: .destructive) { showDemoConfirm = true }
                }

                Section("帮助") {
                    NavigationLink("指标说明") { MetricsHelpView() }
                    LabeledContent("版本", value: BackupService.appVersion)
                    LabeledContent("状态") {
                        Text(model.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
            .navigationTitle("更多")
            .confirmationDialog(
                "加载演示数据会清空并覆盖当前全部数据，确定吗？",
                isPresented: $showDemoConfirm,
                titleVisibility: .visible
            ) {
                Button("加载演示数据", role: .destructive) { loadDemo() }
                Button("取消", role: .cancel) {}
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: { Text(alertMessage) }
        }
    }

    private func loadDemo() {
        do {
            _ = try BackupService.snapshot(
                db: model.database,
                backupDir: model.backupDirectory,
                reason: "before_demo"
            )
            // BackupDocument 的成员初始化器对 app target 不可见，用 JSON 对象清空后写入演示数据。
            let exercisesJSON: [[String: Any]] = defaultExercises.map {
                ["name": $0.0, "category": $0.1, "bw_ratio": $0.2]
            }
            let empty: [String: Any] = [
                "format": backupFormat,
                "version": backupVersion,
                "profile": [String: Any](),
                "exercises": exercisesJSON,
                "body_weights": [[String: Any]](),
                "records": [[String: Any]](),
                "plans": [[String: Any]](),
            ]
            _ = try model.database.restore(jsonObject: empty)
            let count = try DemoData.populate(model.database)
            model.bumpRefresh("已加载演示数据（\(count) 条记录）")
            present("完成", "已写入 \(count) 条演示训练记录。")
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
