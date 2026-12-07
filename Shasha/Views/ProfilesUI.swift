import SwiftUI

// MARK: - Profiles (Phase 3, from Nuvio's free profiles)

/// The PIN gate shown instead of Settings when the current profile has
/// a PIN and asked to lock Settings. Unlocking lasts for this launch
/// only — relaunching asks for the PIN again.
struct PinGateView: View {
    @Environment(ProfileStore.self) private var profiles
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 20) {
            AZLogo(height: 60)
            Text("الإعدادات مقفلة").font(Theme.display(40))
            Text("أدخل رمز الملف «\(profiles.current?.name ?? "")» لفتح الإعدادات.")
                .foregroundStyle(.secondary)
            SecureField("الرمز (4 أرقام أو أكثر)", text: $pin)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .onSubmit { unlock() }
            if wrong {
                Text("الرمز غير صحيح — جرّب مرة أخرى.").foregroundStyle(Theme.red)
            }
            Button("فتح الإعدادات") { unlock() }
                .buttonStyle(.borderedProminent)
                .disabled(pin.count < 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
    }

    private func unlock() {
        guard let current = profiles.current, current.verifies(pin: pin) else {
            wrong = true
            pin = ""
            return
        }
        profiles.settingsUnlocked = true
    }
}

/// Manage profiles inside Settings → Accounts: switch, edit, add.
/// The PIN and the Settings lock live here; the switcher on "My Space"
/// is for everyday switching (ProfileSwitcher below).
struct ProfilesSection: View {
    @Environment(ProfileStore.self) private var profiles
    @State private var showAdd = false
    @State private var editing: AZProfile?

    var body: some View {
        Section {
            ForEach(profiles.profiles) { profile in
                HStack(spacing: 12) {
                    Circle()
                        .fill(profile.palette.background)
                        .frame(width: 36, height: 36)
                        .overlay(Text(String(profile.name.prefix(1)))
                            .foregroundStyle(profile.palette.onBackground).bold())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name)
                        if profiles.currentId == profile.id {
                            Text("الملف الحالي").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if profile.hasPIN {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    }
                    if profiles.currentId != profile.id {
                        Button("تبديل") { _ = profiles.switchTo(profile) }
                    }
                    Button("تعديل") { editing = profile }
                }
            }
            Button { showAdd = true } label: {
                Label("إضافة ملف تعريف", systemImage: "plus.circle")
            }
        } header: {
            Text("ملفات التعريف")
        } footer: {
            Text("ملف لكل شخص في البيت — مجاني، بلا أي حجب. الرمز اختياري (4 أرقام أو أكثر) ويُحفظ كتجزئة فقط، لا يُخزَّن الرمز نفسه أبداً. كل ملف له سجل مشاهدته ومتابعته ومفضلته وحساب Trakt الخاص به ومستخدم Jellyfin الخاص به؛ وتبديل الملف يبدّلها كلها فوراً. ما يبقى مشتركاً: قوائم IPTV نفسها وترتيب الصفحة الرئيسية. وإن سجّل ملفان بنفس مستخدم Jellyfin، فحالة المشاهدة المحفوظة على السيرفر مشتركة بينهما — الفصل الكامل على السيرفر يحتاج مستخدم Jellyfin مختلفاً لكل ملف.")
        }
        .sheet(isPresented: $showAdd) { AddProfileSheet() }
        .sheet(item: $editing) { profile in EditProfileSheet(profile: profile) }
    }
}

private struct AddProfileSheet: View {
    @Environment(ProfileStore.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = "red"
    @State private var pin = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("اسم الملف، مثل سارة", text: $name)
                Picker("اللون", selection: $color) {
                    Text("أحمر").tag("red")
                    Text("كوبالت").tag("cobalt")
                    Text("أصفر").tag("yellow")
                    Text("كريمي").tag("cream")
                }
                SecureField("رمز اختياري (4 أرقام أو أكثر)", text: $pin)
                Text("بلا رمز، يفتح الملف مباشرة. بالرمز، يُطلب قبل التبديل إليه.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("إضافة الملف") {
                    profiles.add(name: name, color: color, pin: pin.isEmpty ? nil : pin)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .navigationTitle("ملف جديد")
        }
    }
}

private struct EditProfileSheet: View {
    @Environment(ProfileStore.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State var profile: AZProfile
    @State private var newPin = ""
    @State private var pinMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("الاسم", text: $profile.name)
                Picker("اللون", selection: $profile.color) {
                    Text("أحمر").tag("red")
                    Text("كوبالت").tag("cobalt")
                    Text("أصفر").tag("yellow")
                    Text("كريمي").tag("cream")
                }
                Section {
                    if profile.hasPIN {
                        Toggle("قفل الإعدادات بهذا الرمز", isOn: $profile.lockSettings)
                        Button("تغيير الرمز") {
                            profiles.setPIN(newPin.isEmpty ? nil : newPin, for: profile)
                            syncProfile()
                            pinMessage = newPin.isEmpty ? "أُزيل الرمز." : "تم تغيير الرمز."
                            newPin = ""
                        }
                        .disabled(newPin.count < 4 && !newPin.isEmpty)
                        SecureField("رمز جديد (4 أرقام أو أكثر) — اتركه فارغاً لإزالة الرمز", text: $newPin)
                        if let pinMessage { Text(pinMessage).foregroundStyle(.secondary) }
                    } else {
                        SecureField("تعيين رمز (4 أرقام أو أكثر)", text: $newPin)
                        Button("حفظ الرمز") {
                            profiles.setPIN(newPin, for: profile)
                            syncProfile()
                            pinMessage = "تم تعيين الرمز."
                            newPin = ""
                        }
                        .disabled(newPin.count < 4)
                    }
                } header: {
                    Text("الرمز")
                }
                Button("حفظ التغييرات") {
                    profiles.update(profile)
                    dismiss()
                }
                .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
                if profiles.profiles.count > 1 {
                    Button("حذف هذا الملف", role: .destructive) {
                        profiles.remove(profile)
                        dismiss()
                    }
                }
            }
            .navigationTitle("تعديل الملف")
        }
    }

    /// setPIN updates the store; refresh this sheet's copy so the
    /// "has PIN" section updates without reopening the sheet.
    private func syncProfile() {
        if let fresh = profiles.profiles.first(where: { $0.id == profile.id }) {
            profile = fresh
        }
    }
}

/// Everyday switcher, shown at the top of "My Space": one tap per
/// person. Switching to a PIN-protected profile asks for the PIN
/// inline (a small field appears under the row).
struct ProfileSwitcher: View {
    @Environment(ProfileStore.self) private var profiles
    @State private var pinFor: AZProfile?
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ForEach(profiles.profiles) { profile in
                    Button {
                        if profile.hasPIN && profiles.currentId != profile.id {
                            pinFor = profile
                            pin = ""
                            wrong = false
                        } else {
                            _ = profiles.switchTo(profile)
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Circle()
                                .fill(profile.palette.background)
                                .frame(width: px(84), height: px(84))
                                .overlay(Text(String(profile.name.prefix(1)))
                                    .font(Theme.display(34))
                                    .foregroundStyle(profile.palette.onBackground))
                                .overlay(Circle().stroke(profiles.currentId == profile.id ? Theme.yellow : .clear, lineWidth: 4))
                            Text(profile.name)
                                .font(.headline)
                                .foregroundStyle(profiles.currentId == profile.id ? Theme.cream : .secondary)
                        }
                    }
                    .cardButtonStyle()
                }
            }
            if let target = pinFor {
                HStack(spacing: 12) {
                    SecureField("رمز «\(target.name)»", text: $pin)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .onSubmit { submitPIN(for: target) }
                    Button("تبديل") { submitPIN(for: target) }
                        .buttonStyle(.borderedProminent)
                        .disabled(pin.count < 4)
                    if wrong { Text("رمز غير صحيح").foregroundStyle(Theme.red) }
                }
            }
        }
    }

    private func submitPIN(for target: AZProfile) {
        if profiles.switchTo(target, pin: pin) {
            pinFor = nil
            pin = ""
        } else {
            wrong = true
            pin = ""
        }
    }
}

// MARK: - Share setup by code (Phase 3, from Strand + Nuvio QR)

/// Settings → Accounts: export this setup as a code (+ QR), or import
/// one. The code carries playlist names + server addresses + Xtream
/// usernames, the home-row layout and the appearance choices — never
/// passwords, tokens or keys.
struct ShareSection: View {
    @Environment(AppStore.self) private var store
    @State private var showShare = false
    @State private var showImport = false
    @State private var importCode = ""
    @State private var importMessage: String?

    var body: some View {
        Section {
            Button { showShare = true } label: {
                Label("مشاركة إعدادي برمز", systemImage: "qrcode")
            }
            Button { showImport = true } label: {
                Label("استيراد إعداد من رمز", systemImage: "square.and.arrow.down")
            }
            if let importMessage {
                Text(importMessage).foregroundStyle(.secondary)
            }
        } header: {
            Text("مشاركة الإعداد")
        } footer: {
            Text("الرمز يشمل أسماء القوائم وعناوين السيرفرات وأسماء مستخدمي Xtream وترتيب الصفحة الرئيسية والمظهر — ولا يشمل أبداً كلمات المرور أو مفاتيح TMDb وTrakt. الجهاز المستلم يُدخل كلمات المرور بنفسه من الإعدادات.")
        }
        .sheet(isPresented: $showShare) { ShareCodeSheet(code: ShareSetup.exportCode(store: store)) }
        .sheet(isPresented: $showImport) {
            NavigationStack {
                Form {
                    Text("الصق رمز إعداد صُدّر من جهاز آخر.")
                    TextEditor(text: $importCode)
                        .frame(minHeight: 120)
                    Button("استيراد") {
                        if let report = ShareSetup.importCode(importCode, store: store) {
                            importMessage = report
                            showImport = false
                            importCode = ""
                        } else {
                            importMessage = "الرمز غير صالح — تأكد من نسخه كاملاً."
                        }
                    }
                    .disabled(importCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .navigationTitle("استيراد إعداد")
            }
        }
    }
}

private struct ShareCodeSheet: View {
    let code: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("رمز إعدادك").font(Theme.display(36))
                if !code.isEmpty {
                    QRImage(text: code, size: 300)
                    Text(code)
                        .font(.caption)
                        .textSelection(.enabled)
                        .padding()
                        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
                    Text("انسخ النص والصقه في جهاز آخر (الإعدادات ← مشاركة الإعداد ← استيراد). الرمز صالح للنسخ محلياً فقط — لا يمر بأي سيرفر. إن كان الرمز طويلاً، انسخ النص بدل مسح الرمز.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("تعذّر إنشاء الرمز.").foregroundStyle(.secondary)
                }
                Button("إغلاق") { dismiss() }.buttonStyle(.borderedProminent)
            }
            .padding(30)
        }
    }
}
