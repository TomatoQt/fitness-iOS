import GymBoyCore
import SwiftUI
import UniformTypeIdentifiers

struct ExportAllView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var sharePayload: SharePayload?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    var body: some View {
        List {
            Button("导出 CSV", action: AppHaptics.action { export(ext: "csv") })
            Button("导出 JSON", action: AppHaptics.action { export(ext: "json") })
            Button("导出 Excel (.xlsx)", action: AppHaptics.action(exportXLSX))
        }
        .navigationTitle("导出全部数据")
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: [payload.url])
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: { Text(alertMessage) }
    }

    private func export(ext: String) {
        do {
            let context = try model.exportContext()
            guard !context.records.isEmpty else {
                present("提示", "没有可导出的数据。")
                return
            }
            let url = try TempExport.makeURL(filename: "健身记录_\(DateISO.string(Date())).\(ext)")
            try Exporter.export(
                records: context.records,
                to: url,
                bodyWeights: context.weights,
                height: context.height
            )
            sharePayload = SharePayload(url: url)
        } catch {
            present("导出失败", error.localizedDescription)
        }
    }

    private func exportXLSX() {
        do {
            let context = try model.exportContext()
            guard !context.records.isEmpty else {
                present("提示", "没有可导出的数据。")
                return
            }
            let url = try TempExport.makeURL(filename: "健身记录_\(DateISO.string(Date())).xlsx")
            try ExcelExport.export(
                records: context.records,
                to: url,
                bodyWeights: context.weights,
                height: context.height
            )
            sharePayload = SharePayload(url: url)
        } catch {
            present("Excel 导出", error.localizedDescription)
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

struct ImportCSVView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showImporter = false
    @State private var skipDuplicates = true
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    var body: some View {
        List {
            Toggle("跳过重复记录", isOn: $skipDuplicates)
            Button("选择 CSV 文件…", action: AppHaptics.action { showImporter = true })
        }
        .navigationTitle("从 CSV 导入")
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText, .utf8PlainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                importCSV(url)
            case .failure(let error):
                present("导入失败", error.localizedDescription)
            }
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: { Text(alertMessage) }
    }

    private func importCSV(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let items = try Exporter.readCSV(from: url)
            let result = try model.importRecords(items, skipDuplicates: skipDuplicates)
            present("导入完成", "已导入 \(result.imported) 条，跳过 \(result.skipped) 条。")
        } catch {
            present("导入失败", error.localizedDescription)
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

enum ExcelExport {
    static func export(
        records: [GymBoyCore.Record],
        to path: URL,
        bodyWeights: [(String, Double)]? = nil,
        height: Double? = nil
    ) throws {
        try Exporter.exportExcel(
            records: records,
            to: path,
            bodyWeights: bodyWeights,
            height: height
        )
    }
}
