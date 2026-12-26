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
    var pid: Int
    var tag: String
    var isStaff: Bool { role != "user" }
    var code: String { String(format: "%06ld", pid) }
}

struct Message: Codable, Identifiable, Equatable {
    let id: Int
    let sender: String
    let recipient: String
    let body: String
    let photo: String?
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
    @Published var accounts: [Session] = UserDefaults.standard.data(forKey: "a")
        .flatMap { try? JSONDecoder().decode([Session].self, from: $0) } ?? []
    @Published var adding = false
    var session: Session? { accounts.first }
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

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(accounts), forKey: "a")
    }

    private func enter(_ s: Session) {
        messages = []
        accounts.removeAll { $0.user.id == s.user.id }
        accounts.insert(s, at: 0)
        adding = false
        persist()
    }

    func switchTo(_ s: Session) { enter(s) }

    func logout() {
        if !accounts.isEmpty { accounts.removeFirst() }
        messages = []
        persist()
    }

    func search(_ q: String) -> [Profile] {
        let s = q.replacingOccurrences(of: "#", with: "")
        if s.isEmpty { return profiles }
        return profiles.filter {
            $0.code.hasPrefix(s) || $0.name.localizedCaseInsensitiveContains(s) || $0.tag.localizedCaseInsensitiveContains(s)
        }
    }

    private func call(_ path: String, _ method: String = "GET", _ body: [String: Any]? = nil, raw: Data? = nil, retry: Bool = true) async throws -> Data {
        guard let url = URL(string: Config.url + path) else { throw APIError(errorDescription: "Проверьте Config.url") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        let used = session
        r.setValue(Config.key, forHTTPHeaderField: "apikey")
        r.setValue(raw == nil ? "application/json" : "image/jpeg", forHTTPHeaderField: "Content-Type")
        let isAuth = path.hasPrefix("/auth/")
        if !isAuth, let t = used?.access_token { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        if let raw { r.httpBody = raw }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401, retry, !isAuth, let s = used {
            do {
                let d = try await call("/auth/v1/token?grant_type=refresh_token", "POST", ["refresh_token": s.refresh_token])
                let new = try JSONDecoder().decode(Session.self, from: d)
                if let i = accounts.firstIndex(where: { $0.user.id == s.user.id }) { accounts[i] = new; persist() }
            } catch let e as APIError {
                accounts.removeAll { $0.user.id == s.user.id }
                persist()
                throw e
            }
            return try await call(path, method, body, raw: raw, retry: false)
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
        let id = myID
        if let p: [Profile] = try? await get("profiles?select=*&order=name&limit=1000"), p != profiles { profiles = p }
        if let m: [Message] = try? await get("messages?select=*&order=id.desc&limit=1000"), id == myID, m != messages { messages = m }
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

    private func signup(_ name: String, _ password: String) async throws -> Session {
        let d = try await call("/rest/v1/rpc/signup_user", "POST", ["p_name": name, "p_pass": password])
        let mail = try JSONDecoder().decode(String.self, from: d)
        let t = try await call("/auth/v1/token?grant_type=password", "POST", ["email": mail, "password": password])
        return try JSONDecoder().decode(Session.self, from: t)
    }

    func register(_ name: String, _ password: String) async {
        do {
            let s = try await signup(name, password)
            enter(s)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func login(_ pid: String, _ password: String) async {
        do {
            let d = try await call("/rest/v1/rpc/login_email", "POST", ["p": Int(pid) ?? 0])
            guard let mail = try? JSONDecoder().decode(String.self, from: d) else {
                throw APIError(errorDescription: "ID не найден")
            }
            let t = try await call("/auth/v1/token?grant_type=password", "POST", ["email": mail, "password": password])
            enter(try JSONDecoder().decode(Session.self, from: t))
        } catch {
            self.error = error.localizedDescription
        }
    }

    func createAccount(_ name: String, _ password: String, _ pid: String) async -> Bool {
        do {
            let s = try await signup(name, password)
            if !pid.isEmpty {
                _ = try await call("/rest/v1/rpc/moderate", "POST", ["target": s.user.id, "action": "setid", "val": pid])
            }
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func sendPhoto(_ data: Data, to peer: String) async {
        guard let img = UIImage(data: data) else { return }
        let k = min(1, 1280 / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        guard let jpg = img.preparingThumbnail(of: size)?.jpegData(compressionQuality: 0.7) else { return }
        let path = "\(myID)/\(UUID().uuidString).jpg"
        do {
            _ = try await call("/storage/v1/object/media/" + path, "POST", raw: jpg)
            await act("messages", "POST", ["recipient": peer, "photo": path])
        } catch {
            self.error = error.localizedDescription
        }
    }
}
