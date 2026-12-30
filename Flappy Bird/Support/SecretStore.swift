//
//  SecretStore.swift
//  Flappy Bird
//

import Foundation
import Security

/// Keeps a small secret on this device, in the keychain.
///
/// Apps that were installed in unusual ways don't always have one. Then it goes
/// in the settings of the app, which other apps can't read either. On a Mac it
/// always does, because the system would ask for a password after each update.
struct SecretStore {
    let name: String

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Bundle.main.bundleIdentifier ?? "FlappyBird",
            kSecAttrAccount: name
        ]
    }

    func load() -> Data? {
        #if !os(macOS)
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData: true]) { $1 }

        if SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess {
            return result as? Data
        }
        #endif

        return UserDefaults.standard.data(forKey: name)
    }

    func save(_ data: Data) {
        delete()

        #if !os(macOS)
        let item = query.merging([
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]) { $1 }

        if SecItemAdd(item as CFDictionary, nil) == errSecSuccess {
            return
        }
        #endif

        UserDefaults.standard.set(data, forKey: name)
    }

    func delete() {
        #if !os(macOS)
        SecItemDelete(query as CFDictionary)
        #endif

        UserDefaults.standard.removeObject(forKey: name)
    }
}
