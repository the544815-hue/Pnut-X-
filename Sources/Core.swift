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
