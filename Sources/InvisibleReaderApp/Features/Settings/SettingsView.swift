import SwiftUI

struct SettingsView: View {
    @Binding var settings: ReaderSettings

    var body: some View {
        Form {
            TextField("字体", text: $settings.fontName)
            Stepper("字号：\(Int(settings.fontSize))", value: $settings.fontSize, in: 12...36, step: 1)
            Stepper("行距：\(Int(settings.lineSpacing))", value: $settings.lineSpacing, in: 2...20, step: 1)
            TextField("文字颜色 HEX", text: $settings.textColorHex)

            Picker("可读性模式", selection: $settings.readabilityMode) {
                Text("透明文字").tag(ReadabilityMode.transparentText)
                Text("半透明底").tag(ReadabilityMode.translucentBackground)
            }
        }
        .padding()
        .frame(width: 360, height: 240)
    }
}
