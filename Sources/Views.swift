import SwiftUI

let tgBlue = Color(red: 0.2, green: 0.56, blue: 0.93)

@main
struct MessengerApp: App {
    @StateObject var store = Store()
    var body: some Scene {
        WindowGroup {
            Group {
                if store.session == nil { LoginView() } else { MainView() }
            }
            .environmentObject(store)
            .tint(tgBlue)
            .preferredColorScheme(.light)
            .alert("Ошибка", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                Button("OK") {}
            } message: { Text(store.error ?? "") }
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var store: Store
    @State var email = ""
    @State var code = ""
    @State var sent = false
    @State var busy = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "paperplane.circle.fill").font(.system(size: 96)).foregroundColor(tgBlue)
            Text(sent ? "Код отправлен на \(email)" : "Вход по почте")
                .font(.title3.bold()).multilineTextAlignment(.center)
            Group {
                if sent {
                    TextField("Код из письма", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                } else {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            .padding()
            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
            Button { Task { await next() } } label: {
                Text(sent ? "Войти" : "Получить код").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(busy || (sent ? code.count < 6 : !email.contains("@")))
            if sent { Button("Изменить почту") { sent = false; code = "" } }
        }
        .padding(28)
    }

    func next() async {
        busy = true
        let mail = email.trimmingCharacters(in: .whitespaces).lowercased()
        if sent { await store.verify(mail, code) } else { sent = await store.sendCode(mail) }
        busy = false
    }
}

struct MainView: View {
    @EnvironmentObject var store: Store
    @State var tab = 1
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { PeopleList(title: "Контакты") { ChatView(peer: $0) } }
                .tabItem { Label("Контакты", systemImage: "person.circle") }.tag(0)
            NavigationStack { ChatList() }
                .tabItem { Label("Чаты", systemImage: "bubble.left.and.bubble.right.fill") }.tag(1)
            NavigationStack { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape") }.tag(2)
        }
        .task {
            while !Task.isCancelled {
                await store.load()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }
}

struct Avatar: View {
    let name: String
    var size: CGFloat = 52
    var body: some View {
        let colors: [Color] = [.red, .orange, .purple, .green, .cyan, .blue, .pink]
        let color = colors[Int(name.unicodeScalars.first?.value ?? 0) % colors.count]
        Circle().fill(color.gradient).frame(width: size, height: size)
            .overlay(Text(name.prefix(1).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold)).foregroundColor(.white))
    }
}

struct NameLine: View {
    let p: Profile
    var body: some View {
        HStack(spacing: 4) {
            Text(p.name).font(.headline).lineLimit(1)
            if p.role == "owner" { Text("👑") }
            if p.role == "admin" { Text("🛡️") }
            ForEach(p.badges, id: \.self) { Text($0.split(separator: " ").first.map(String.init) ?? "") }
        }
    }
}

struct ChatList: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List(store.chats) { chat in
            NavigationLink { ChatView(peer: chat.peer.id) } label: {
                HStack(spacing: 12) {
                    Avatar(name: chat.peer.name)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            NameLine(p: chat.peer)
                            Spacer()
                            Text(chat.last.time).font(.caption).foregroundColor(.gray)
                        }
                        Text(chat.last.body).font(.subheadline).foregroundColor(.gray).lineLimit(2)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if store.chats.isEmpty {
                Text("Напишите кому-нибудь из вкладки «Контакты»")
                    .foregroundColor(.gray).multilineTextAlignment(.center).padding()
            }
        }
        .navigationTitle("Чаты")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PeopleList<D: View>: View {
    @EnvironmentObject var store: Store
    @State var query = ""
    let title: String
    @ViewBuilder let dest: (String) -> D

    var body: some View {
        List(store.profiles.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { p in
            NavigationLink { dest(p.id) } label: {
                HStack(spacing: 12) {
                    Avatar(name: p.name, size: 44)
                    NameLine(p: p)
                    if p.banned { Spacer(); Text("бан").foregroundColor(.red) }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Поиск")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ChatView: View {
    @EnvironmentObject var store: Store
    let peer: String
    @State var text = ""

    var body: some View {
        let list = store.thread(peer)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(list) { bubble($0) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(10)
            }
            .onAppear { proxy.scrollTo("end") }
            .onChange(of: list.last?.id) { _ in proxy.scrollTo("end") }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(alignment: .bottom) {
                TextField("Сообщение", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 18))
                Button { send() } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(8).background(.bar)
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let p = store.profile(peer) {
                    NavigationLink { ProfileView(id: peer) } label: { NameLine(p: p) }.tint(.primary)
                }
            }
        }
    }

    func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        Task {
            let ok = await store.act("messages", "POST", ["recipient": peer, "body": t])
            if !ok { text = t }
        }
    }

    func bubble(_ m: Message) -> some View {
        let mine = m.sender == store.myID
        return HStack {
            if mine { Spacer(minLength: 60) }
            VStack(alignment: .trailing, spacing: 2) {
                Text(m.body)
                Text(m.time).font(.caption2).opacity(0.6)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundColor(mine ? .white : .black)
            .background(mine ? tgBlue : Color(.systemGray6), in: RoundedRectangle(cornerRadius: 17))
            .contextMenu {
                Button("Копировать") { UIPasteboard.general.string = m.body }
                if mine {
                    Button("Удалить", role: .destructive) { Task { await store.act("messages?id=eq.\(m.id)", "DELETE") } }
                }
            }
            if !mine { Spacer(minLength: 60) }
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject var store: Store
    let id: String
    @State var custom = ""
    @State var confirmWipe = false
    let presets = ["✅ Проверен", "⭐ Звезда", "💎 Премиум", "🔥 Топ", "🛠️ Разработчик"]

    var body: some View {
        if let p = store.profile(id), let me = store.me {
            let canEdit = me.isStaff && (me.role == "owner" || p.role != "owner")
            List {
                VStack(spacing: 8) {
                    Avatar(name: p.name, size: 100)
                    NameLine(p: p)
                    Text(p.role == "owner" ? "Владелец" : p.role == "admin" ? "Администратор" : "Пользователь")
                        .foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity)

                if !p.badges.isEmpty {
                    Section("Бейджи") {
                        ForEach(p.badges, id: \.self) { b in
                            HStack {
                                Text(b)
                                Spacer()
                                if canEdit {
                                    Button("Убрать", role: .destructive) { mod("badge_remove", b) }.buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
                if canEdit {
                    Section("Выдать бейдж") {
                        ForEach(presets, id: \.self) { b in Button(b) { mod("badge_add", b) } }
                        TextField("Свой: эмодзи и название", text: $custom)
                        Button("Выдать свой") { mod("badge_add", custom); custom = "" }.disabled(custom.isEmpty)
                    }
                }
                if me.isStaff && p.id != me.id && p.role != "owner" {
                    Section("Управление") {
                        if me.role == "owner" {
                            Button(p.role == "admin" ? "Снять админа" : "Сделать админом") {
                                mod(p.role == "admin" ? "unadmin" : "admin")
                            }
                            Button("Удалить все его сообщения", role: .destructive) { confirmWipe = true }
                        }
                        if me.role == "owner" || p.role == "user" {
                            Button(p.banned ? "Разбанить" : "Забанить", role: .destructive) {
                                mod(p.banned ? "unban" : "ban")
                            }
                        }
                    }
                }
            }
            .confirmationDialog("Удалить все сообщения?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { mod("wipe") }
            }
        }
    }

    func mod(_ action: String, _ val: String = "") {
        Task { await store.act("rpc/moderate", "POST", ["target": id, "action": action, "val": val]) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State var name = ""
    @State var news = ""

    var body: some View {
        List {
            if let me = store.me {
                NavigationLink { ProfileView(id: me.id) } label: {
                    HStack(spacing: 12) { Avatar(name: me.name, size: 64); NameLine(p: me) }
                }
                Section("Имя") {
                    TextField(me.name, text: $name)
                    Button("Сохранить имя") {
                        let n = String(name.prefix(40))
                        Task { await store.act("profiles?id=eq.\(me.id)", "PATCH", ["name": n]) }
                        name = ""
                    }
                    .disabled(name.isEmpty)
                }
                if me.isStaff {
                    Section("Админка") {
                        NavigationLink("Пользователи") {
                            PeopleList(title: "Админ-панель") { ProfileView(id: $0) }
                        }
                    }
                }
                if me.role == "owner" {
                    Section("Объявление всем") {
                        TextField("Текст", text: $news, axis: .vertical)
                        Button("Отправить всем") {
                            let t = news
                            news = ""
                            Task { await store.act("rpc/moderate", "POST", ["target": me.id, "action": "broadcast", "val": t]) }
                        }
                        .disabled(news.isEmpty)
                    }
                }
            }
            Button("Выйти", role: .destructive) { store.logout() }
        }
        .navigationTitle("Настройки")
    }
}
