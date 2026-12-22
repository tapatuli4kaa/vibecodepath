import Foundation
import UIKit

// telepath: a name made only of invisible characters is replaced with the @username or "unknown name". the replacement
// is drawn in italic and paler than real names, so that it is not taken for one.

public func telepathFallbackNameFont(_ font: UIFont) -> UIFont {
    let descriptor = font.fontDescriptor
    guard let italic = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) else {
        return font
    }
    return UIFont(descriptor: italic, size: font.pointSize)
}

public func telepathFallbackNameColor(_ color: UIColor) -> UIColor {
    return color.withMultipliedAlpha(0.6)
}

/// `string` in the look of a replaced name; unchanged when `isFallback` is false.
public func telepathFallbackNameStyled(_ string: NSAttributedString, isFallback: Bool) -> NSAttributedString {
    if !isFallback || string.length == 0 {
        return string
    }
    let result = NSMutableAttributedString(attributedString: string)
    string.enumerateAttributes(in: NSRange(location: 0, length: string.length), options: []) { attributes, range, _ in
        if let font = attributes[.font] as? UIFont {
            result.addAttribute(.font, value: telepathFallbackNameFont(font), range: range)
        }
        if let color = attributes[.foregroundColor] as? UIColor {
            result.addAttribute(.foregroundColor, value: telepathFallbackNameColor(color), range: range)
        }
    }
    return result
}
