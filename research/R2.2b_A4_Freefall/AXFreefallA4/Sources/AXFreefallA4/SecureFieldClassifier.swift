// Category: Observed
// Source:   ElementContext.swift:45-47 (a85dec9)
//
//   public static func isSecure(role: String, subrole: String) -> Bool {
//       role == "AXSecureTextField" || subrole == "AXSecureTextField"
//   }

import Foundation

public enum SecureFieldClassifier {
    public static func isSecure(role: String, subrole: String) -> Bool {
        return role == "AXSecureTextField"
            || subrole == "AXSecureTextField"
    }
}
