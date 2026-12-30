import SwiftUI

/// Champ à virgule automatique. UIKit met chaque touche en forme avant de l'afficher :
/// avec un TextField SwiftUI, la correction arrive après coup et une frappe rapide perd des chiffres.
struct DecimalTextField: UIViewRepresentable {
    var title: String
    var prompt: String
    var entry: DecimalEntry
    var color: Color
    @Binding var text: String

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.delegate = context.coordinator
        f.keyboardType = .decimalPad
        f.textAlignment = .right
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        f.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedDigitSystemFont(ofSize: size, weight: .medium))
        f.adjustsFontForContentSizeCategory = true
        f.placeholder = prompt
        f.accessibilityLabel = title
        f.accessibilityIdentifier = title
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.setContentHuggingPriority(.required, for: .vertical)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        f.textColor = UIColor(color)
        if f.text != text { f.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: DecimalTextField
        init(_ parent: DecimalTextField) { self.parent = parent }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let old = field.text ?? ""
            guard let r = Range(range, in: old) else { return false }
            let new = parent.entry.format(old: old, new: old.replacingCharacters(in: r, with: string))
            field.text = new
            parent.text = new
            return false
        }
    }
}
