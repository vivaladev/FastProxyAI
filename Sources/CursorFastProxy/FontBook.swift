import CoreText
import Foundation

enum FontBook {
    static func register() {
        for name in ["PressStart2P-Regular", "Silkscreen-Regular"] {
            guard let url = AppResources.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
