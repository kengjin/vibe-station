import SwiftUI

/// The Updates section of the General settings tab.
struct UpdatesSection: View {
    let model: UpdatesModel

    var body: some View {
        Section("Updates") {
            if let message = model.message {
                Caption(message)
            } else {
                Toggle("Check for updates automatically", isOn: automaticBinding)
                HStack {
                    Button(model.menuTitle) { model.checkNow() }
                        .disabled(!model.canCheck)
                    Spacer()
                    Caption(lastCheckedText)
                }
            }
        }
    }

    private var lastCheckedText: String {
        guard let date = model.lastChecked else { return "Never checked" }
        return "Last checked " + date.formatted(.relative(presentation: .named))
    }

    private var automaticBinding: Binding<Bool> {
        Binding(get: { model.checksAutomatically }, set: { model.setChecksAutomatically($0) })
    }
}
