import Foundation

extension String {
    /// Adapts words to a number, such as in `^[\(count) engine](inflect: true)`. Only an attributed string can do that.
    init(inflecting text: LocalizedStringResource) { self.init(AttributedString(localized: text).characters) }
}
