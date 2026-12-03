import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView(selection: $model.selectedTab) {
            RecordView()
                .tabItem { Label("记录", systemImage: "square.and.pencil") }
                .tag(AppModel.Tab.record)

            PlanView()
                .tabItem { Label("计划", systemImage: "calendar") }
                .tag(AppModel.Tab.plan)

            HistoryView()
                .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
                .tag(AppModel.Tab.history)

            ChartsView()
                .tabItem { Label("图表", systemImage: "chart.xyaxis.line") }
                .tag(AppModel.Tab.charts)

            BodyView()
                .tabItem { Label("身体", systemImage: "figure.stand") }
                .tag(AppModel.Tab.body)

            NavigationStack {
                ExportAllView()
            }
            .tabItem { Label("数据导出", systemImage: "square.and.arrow.up") }
            .tag(AppModel.Tab.export)

            NavigationStack {
                ExerciseManagerView()
            }
            .tabItem { Label("管理动作", systemImage: "list.bullet") }
            .tag(AppModel.Tab.exercises)

            NavigationStack {
                BackupView()
            }
            .tabItem { Label("备份", systemImage: "externaldrive") }
            .tag(AppModel.Tab.backup)

            MoreView()
                .tabItem { Label("更多", systemImage: "ellipsis.circle") }
                .tag(AppModel.Tab.more)
        }
        .background {
            KeyboardDismissInstaller()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppModel())
}
