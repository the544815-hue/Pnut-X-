import SwiftUI
import PhotosUI

struct Badge: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
}

let allBadges: [Badge] = [
    Badge(id: "creator", title: "Создатель", icon: "bolt.shield.fill", color: .orange),
    Badge(id: "verified", title: "Проверен", icon: "checkmark.seal.fill", color: .blue),
    Badge(id: "star", title: "Звезда", icon: "star.fill", color: .yellow),
    Badge(id: "premium", title: "Премиум", icon: "diamond.fill", color: .purple),
    Badge(id: "fire", title: "Топ", icon: "flame.fill", color: .red),
    Badge(id: "dev", title: "Разработчик", icon: "hammer.fill", color: .gray)
]

extension View {
    func field() -> some View {
        padding().background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
    }
}

let tgBlue = Color(red: 0.2, green: 0.56, blue: 0.93)

@main
struct MessengerApp: App {
    @StateObject var store = Store()
    var body: some Scene {
        WindowGroup {
            Group {
                if store.session == nil || store.adding { LoginView() } else { MainView().id(store.myID) }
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
    @State var isNew = true
    @State var first = ""
    @State var password = ""
    @State var busy = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "paperplane.circle.fill").font(.system(size: 96)).foregroundColor(tgBlue)
            Picker("", selection: $isNew) {
                Text("Регистрация").tag(true)
                Text("Вход по ID").tag(false)
            }
            .pickerStyle(.segmented)
            TextField(isNew ? "Ваше имя" : "ID", text: $first)
                .keyboardType(isNew ? .default : .numberPad).field()
            SecureField("Пароль (от 8 символов)", text: $password).field()
            Button { Task { await go() } } label: {
                Text(isNew ? "Создать аккаунт" : "Войти").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(busy || first.isEmpty || password.count < 8)
            if store.adding { Button("Отмена") { store.adding = false } }
        }
        .padding(28)
        .onChange(of: isNew) { _ in first = "" }
    }

    func go() async {
        busy = true
        if isNew { await store.register(first, password) } else { await store.login(first, password) }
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
            if p.role == "admin" { Image(systemName: "shield.fill").foregroundColor(.green) }
            ForEach(allBadges.filter { p.badges.contains($0.id) }) { b in
                Image(systemName: b.icon).foregroundColor(b.color)
            }
            if !p.tag.isEmpty {
                Text(p.tag).font(.caption2.bold()).foregroundColor(tgBlue)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(tgBlue.opacity(0.12), in: Capsule())
            }
        }
        .imageScale(.small)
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
                        Text(chat.last.photo == nil ? chat.last.body : "Фото").font(.subheadline).foregroundColor(.gray).lineLimit(2)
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
        List(store.search(query)) { p in
            NavigationLink { dest(p.id) } label: {
                HStack(spacing: 12) {
                    Avatar(name: p.name, size: 44)
                    VStack(alignment: .leading) {
                        NameLine(p: p)
                        Text("ID " + String(p.pid)).font(.caption).foregroundColor(.gray)
                    }
                    if p.banned { Spacer(); Text("бан").foregroundColor(.red) }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Имя, тег или ID")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ChatView: View {
    @EnvironmentObject var store: Store
    let peer: String
    @State var text = ""
    @State var photo: PhotosPickerItem?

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
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: "paperclip").font(.system(size: 22)).frame(height: 36)
                }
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
        .onChange(of: photo) { item in
            guard let item else { return }
            photo = nil
            Task {
                if let d = try? await item.loadTransferable(type: Data.self) { await store.sendPhoto(d, to: peer) }
            }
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
                if let path = m.photo {
                    AsyncImage(url: URL(string: Config.url + "/storage/v1/object/public/media/" + path)) { img in
                        img.resizable().scaledToFit()
                    } placeholder: { ProgressView() }
                    .frame(maxWidth: 220, maxHeight: 280)
                }
                if !m.body.isEmpty { Text(m.body) }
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
    @State var tag = ""
    @State var newID = ""
    @State var newPass = ""
    @State var confirmWipe = false

    var body: some View {
        if let p = store.profile(id), let me = store.me {
            let boss = me.role == "owner"
            let canEdit = me.isStaff && (boss || p.role != "owner")
            List {
                VStack(spacing: 8) {
                    Avatar(name: p.name, size: 100)
                    NameLine(p: p)
                    Text("ID " + String(p.pid)).textSelection(.enabled)
                    Text(roleName(p)).foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity)
                if p.id != me.id { NavigationLink("Написать сообщение") { ChatView(peer: p.id) } }
                if canEdit {
                    Section("Значки") {
                        ForEach(allBadges.filter { boss || $0.id != "creator" }) { b in
                            badgeRow(b, has: p.badges.contains(b.id))
                        }
                    }
                    Section("Тег") {
                        TextField("Например: tilkayo", text: $tag)
                        Button("Сохранить тег") { mod("tag", tag) }
                    }
                }
                if boss {
                    Section("ID и пароль") {
                        TextField("Новый ID", text: $newID).keyboardType(.numberPad)
                        Button("Сменить ID") { mod("setid", newID); newID = "" }.disabled(newID.isEmpty)
                        if p.id != me.id {
                            SecureField("Новый пароль", text: $newPass)
                            Button("Сменить пароль") { mod("password", newPass); newPass = "" }.disabled(newPass.count < 8)
                        }
                    }
                }
                if me.isStaff && p.id != me.id && p.role != "owner" {
                    Section("Управление") {
                        if boss {
                            Button(p.role == "admin" ? "Снять админа" : "Сделать админом") {
                                mod(p.role == "admin" ? "unadmin" : "admin")
                            }
                            Button("Удалить все его сообщения", role: .destructive) { confirmWipe = true }
                        }
                        if boss || p.role == "user" {
                            Button(p.banned ? "Разблокировать" : "Заблокировать", role: .destructive) {
                                mod(p.banned ? "unban" : "ban")
                            }
                        }
                    }
                }
            }
            .onAppear { tag = p.tag }
            .confirmationDialog("Удалить все сообщения?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { mod("wipe") }
            }
        }
    }

    func roleName(_ p: Profile) -> String {
        if p.role == "owner" { return "Владелец" }
        return p.role == "admin" ? "Администратор" : "Пользователь"
    }

    func badgeRow(_ b: Badge, has: Bool) -> some View {
        Button { mod(has ? "badge_remove" : "badge_add", b.id) } label: {
            HStack {
                Image(systemName: b.icon).foregroundColor(b.color).frame(width: 28)
                Text(b.title).foregroundColor(.primary)
                Spacer()
                if has { Image(systemName: "checkmark") }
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
    @State var newName = ""
    @State var newID = ""
    @State var newPass = ""

    var body: some View {
        List {
            if let me = store.me {
                NavigationLink { ProfileView(id: me.id) } label: {
                    HStack(spacing: 12) {
                        Avatar(name: me.name, size: 64)
                        VStack(alignment: .leading) {
                            NameLine(p: me)
                            Text("ID " + String(me.pid)).foregroundColor(.gray)
                        }
                    }
                }
                Section("Аккаунты") {
                    ForEach(store.accounts, id: \.user.id) { a in
                        Button { store.switchTo(a) } label: {
                            HStack {
                                Text(store.profile(a.user.id)?.name ?? "Аккаунт").foregroundColor(.primary)
                                Spacer()
                                if a.user.id == me.id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    if store.accounts.count < 3 || me.role == "owner" {
                        Button("Добавить аккаунт") { store.adding = true }
                    }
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
                    Section("Создать аккаунт") {
                        TextField("Имя", text: $newName)
                        TextField("ID (пусто = случайный)", text: $newID).keyboardType(.numberPad)
                        SecureField("Пароль (от 8 символов)", text: $newPass)
                        Button("Создать") {
                            Task {
                                let ok = await store.createAccount(newName, newPass, newID)
                                if ok { newName = ""; newID = ""; newPass = "" }
                            }
                        }
                        .disabled(newName.isEmpty || newPass.count < 8)
                    }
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
