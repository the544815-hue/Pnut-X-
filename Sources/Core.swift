import SwiftUI

enum Config {
    // ВСТАВЬТЕ СВОИ ДАННЫЕ ИЗ SUPABASE
    static let url = "https://gqyixbrxolfdmogmlmyu.supabase.co"
    static let key = "sb_publishable_5C5MMkBtGLoAsOPTesinqw_2VubDhKt"
}

struct Profile: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var role: String
    var banned: Bool
    var badges: [String]
    var isStaff: Bool { role != "user" }
}

struct Message: Codable, Identifiable, Equatable {
    let id: Int
    let sender: String
    let recipient: String
    let body: String
    let ts: Double
    var time: String { Date(timeIntervalSince1970: ts).formatted(date: .omitted, time: .shortened) }
}

struct Chat: Identifiable {
    let peer: Profile
    let last: Message
    var id: String { peer.id }
}

struct Session: Codable {
    struct User: Codable { let id: String }
    let access_token: String
    let refresh_token: String
    let user: User
}

struct APIError: LocalizedError { let errorDescription: String? }

@MainActor
final class Store: ObservableObject {
    @Published var session: Session? = UserDefaults.standard.data(forKey: "s")
        .flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    @Published var profiles: [Profile] = []
    @Published var messages: [Message] = []
    @Published var error: String?

    var myID: String { session?.user.id ?? "" }
    var me: Profile? { profile(myID) }
    func profile(_ id: String) -> Profile? { profiles.first { $0.id == id } }

    var chats: [Chat] {
        var seen = Set<String>()
        return messages.compactMap { m -> Chat? in
            let other = m.sender == myID ? m.recipient : m.sender
            guard seen.insert(other).inserted, let p = profile(other) else { return nil }
            return Chat(peer: p, last: m)
        }
    }

    func thread(_ peer: String) -> [Message] {
        messages.filter {
            ($0.sender == myID && $0.recipient == peer) || ($0.sender == peer && $0.recipient == myID)
        }.reversed()
    }

    private func save(_ s: Session?) {
        session = s
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: "s")
    }

    func logout() {
        save(nil)
        profiles = []
        messages = []
    }

    private func call(_ path: String, _ method: String = "GET", _ body: [String: Any]? = nil, retry: Bool = true) async throws -> Data {
        guard let url = URL(string: Config.url + path) else { throw APIError(errorDescription: "Проверьте Config.url") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue(Config.key, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let isAuth = path.hasPrefix("/auth/")
        if !isAuth, let t = session?.access_token { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401, retry, !isAuth, let s = session {
            do {
                let d = try await call("/auth/v1/token?grant_type=refresh_token", "POST", ["refresh_token": s.refresh_token])
                save(try JSONDecoder().decode(Session.self, from: d))
            } catch let e as APIError {
                logout()
                throw e
            }
            return try await call(path, method, body, retry: false)
        }
        guard (200..<300).contains(code) else {
            let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let text = (j?["msg"] ?? j?["message"]) as? String
            throw APIError(errorDescription: text ?? "Ошибка \(code)")
        }
        return data
    }

    private func get<T: Decodable>(_ q: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await call("/rest/v1/" + q))
    }

    func load() async {
        if let p: [Profile] = try? await get("profiles?select=*&order=name&limit=1000"), p != profiles { profiles = p }
        if let m: [Message] = try? await get("messages?select=*&order=id.desc&limit=1000"), m != messages { messages = m }
    }

    @discardableResult
    func act(_ q: String, _ method: String, _ body: [String: Any]? = nil) async -> Bool {
        do {
            _ = try await call("/rest/v1/" + q, method, body)
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private let ownerEmail = "the544815@gmail.com"

    func sendCode(_ email: String) async -> Bool {
        if email == ownerEmail { return true }
        do {
            _ = try await call("/auth/v1/otp", "POST", ["email": email, "create_user": true])
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func verify(_ email: String, _ code: String) async {
        let owner = email == ownerEmail
        let path = owner ? "/auth/v1/token?grant_type=password" : "/auth/v1/verify"
        let body: [String: Any] = owner
            ? ["email": email, "password": code]
            : ["type": "email", "email": email, "token": code]
        do {
            let d = try await call(path, "POST", body)
            save(try JSONDecoder().decode(Session.self, from: d))
        } catch {
            self.error = error.localizedDescription
        }
    }
}
