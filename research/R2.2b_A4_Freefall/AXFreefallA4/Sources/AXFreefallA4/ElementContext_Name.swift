// Category: Observed
// Source:   app/Sources/FreefallCore/ElementContext.swift (a85dec9)
//
//   public static func name(
//       title: String, label: String,
//       placeholder: String, help: String
//   ) -> String {
//       let n = [title, label, placeholder, help].first {
//           !$0.trimmingCharacters(in: .whitespaces).isEmpty
//       } ?? ""
//       return String(n.prefix(nameLimit))
//   }

import Foundation

public enum ElementContext_Name {
    public static let nameLimit: Int = 120

    public static func name(
        title: String,
        label: String,
        placeholder: String,
        help: String
    ) -> String {
        let n = [title, label, placeholder, help].first {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        } ?? ""
        return String(n.prefix(nameLimit))
    }
}
