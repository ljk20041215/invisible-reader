import Foundation

enum ReadabilityMode: String, Codable {
    case transparentText
    case translucentBackground
}

struct WindowFrame: Codable, Hashable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

struct ReaderSettings: Codable, Hashable {
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double
    var textColorHex: String
    var readabilityMode: ReadabilityMode
    var windowFrame: WindowFrame

    static let defaultValue = ReaderSettings(
        fontName: "PingFang SC",
        fontSize: 18,
        lineSpacing: 8,
        textColorHex: "#F5F5F5",
        readabilityMode: .translucentBackground,
        windowFrame: WindowFrame(x: 1100, y: 180, width: 340, height: 640)
    )
}
