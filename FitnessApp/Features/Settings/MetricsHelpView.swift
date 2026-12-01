import SwiftUI

struct MetricsHelpView: View {
    var body: some View {
        ScrollView {
            Text(AppConstants.metricsHelp)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("指标说明")
        .navigationBarTitleDisplayMode(.inline)
    }
}
