// Tradoor Terminal — Clover Terminal changes.
// Copyright © 2026 Clover Terminal contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

import Foundation
import Security

/// User-entered server secrets, kept in the login Keychain (feature 3).
///
/// What the app handles today, and where it lived before this file:
/// - Telegram bot token, Discord bot token / client id / client secret /
///   guild id (guild id is an identifier, stored here with the set anyway),
///   admin key, local password, history key: all arrived as environment
///   variables only. The Supervisor set none of them; a value could only
///   ride in the launching shell's environment or a `.env` file of a
///   standalone server. Now the Supervisor reads them here and passes them
///   to `tradoor-server` as environment variables at launch. They are never
///   written to disk, the log, the database or the web bundle.
/// - Trading / exchange keys: entered in the web page and kept by its own
///   encrypted vault in IndexedDB (`tradoor-trade`). Untouched here: the
///   server never sees them, and moving them would break that vault.
/// - Session cookie and owner id: the server's cookie and a browser
///   preference. Untouched here.
///
/// One generic-password item per secret: service `com.cloverterminal.app`,
/// account = the environment variable name. No secret is ever logged.
enum KeychainStore {
    /// Environment variable names the server reads, in display order.
    static let secretEnvNames: [String] = [
        "TRADOOR_TELEGRAM_TOKEN",
        "TRADOOR_DISCORD_TOKEN",
        "TRADOOR_DISCORD_CLIENT_ID",
        "TRADOOR_DISCORD_CLIENT_SECRET",
        "TRADOOR_DISCORD_GUILD_ID",
        "TRADOOR_ADMIN_KEY",
        "TRADOOR_LOCAL_PASSWORD",
        "TRADOOR_HISTORY_KEY",
    ]

    /// Plain-language names for Preferences.
    static let titles: [String: String] = [
        "TRADOOR_TELEGRAM_TOKEN": "Telegram bot token",
        "TRADOOR_DISCORD_TOKEN": "Discord bot token",
        "TRADOOR_DISCORD_CLIENT_ID": "Discord client ID",
        "TRADOOR_DISCORD_CLIENT_SECRET": "Discord client secret",
        "TRADOOR_DISCORD_GUILD_ID": "Discord server (guild) ID",
        "TRADOOR_ADMIN_KEY": "Admin key (status page)",
        "TRADOOR_LOCAL_PASSWORD": "Local password (other devices)",
        "TRADOOR_HISTORY_KEY": "History API key",
    ]

    static let service = "com.cloverterminal.app"

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Whether a secret is stored. Never returns the value.
    static func isSet(_ envName: String) -> Bool {
        var query = baseQuery(account: envName)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    /// Read a secret for the Supervisor only. Never log the result.
    static func value(_ envName: String) -> String? {
        var query = baseQuery(account: envName)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty
        else { return nil }
        return text
    }

    /// Add or replace a secret. An empty value deletes it.
    @discardableResult
    static func set(_ envName: String, value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return delete(envName) }
        guard let data = trimmed.data(using: .utf8) else { return false }
        // Update first (the query keeps the class: without it Security
        // answers paramErr); add if there is nothing to update.
        let update = baseQuery(account: envName)
        let attrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(update as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = baseQuery(account: envName)
        add[kSecValueData as String] = data
        // This-machine-only: no iCloud sync of server secrets.
        add[kSecAttrSynchronizable as String] = false
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(_ envName: String) -> Bool {
        let status = SecItemDelete(baseQuery(account: envName) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Every stored secret as environment variables, for the Supervisor.
    /// Local password stays empty unless the user set one: the app is one
    /// machine, and an empty password keeps other devices out.
    static func serverEnvironment() -> [String: String] {
        var env: [String: String] = [:]
        for name in secretEnvNames {
            if let value = value(name) {
                env[name] = value
            }
        }
        return env
    }

    /// One-time migration: a secret that arrives in the launching
    /// environment (or, when the app was started by a shell with one, a
    /// `.env` beside the working directory) is copied into the Keychain
    /// once. Plain copies are never deleted by the app: the environment
    /// belongs to the shell that launched it. Returns the names migrated
    /// this launch (for the log line that names them, never their values).
    static func migrateFromEnvironmentIfNeeded() -> [String] {
        var migrated: [String] = []
        let processEnv = ProcessInfo.processInfo.environment
        for name in secretEnvNames where !isSet(name) {
            if let plain = processEnv[name], !plain.isEmpty, set(name, value: plain) {
                migrated.append(name)
            }
        }
        return migrated
    }
}
