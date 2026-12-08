import SwiftUI
import PhotosUI
import ImageIO
import LeximoryCore

/// 账号, opened from the card that leads 设定. As on the Apple Account page: the photo and name,
/// the sign-in details, sharing, and signing out or deleting the account last.
struct AccountView: View {
    let model: AccountSettingsModel
    @State private var editor: AccountEditor.Field?
    @State private var confirmsSignOut = false
    @State private var photo: PhotosPickerItem?
    private var session: AccountSession { model.session }

    var body: some View {
        Form {
            if let details = model.details { sections(details) }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationTitle("账号")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            model.perform {
                defer { photo = nil }
                guard let data = try await item.loadTransferable(type: Data.self),
                      let encoded = await Self.avatarJPEG(data), encoded.count <= 1_048_576 else {
                    throw AccountActionError(message: "请上传小于 1MB 的图片。")
                }
                // The new photo replaces the old one in place; no separate confirmation.
                try await session.updateAvatar(encoded)
            }
        }
        .sheet(item: $editor, onDismiss: { Task { await model.load() } }) { field in
            AccountEditor(field: field, session: session, username: model.details?.username ?? "")
        }
        .alert("退出登录？", isPresented: $confirmsSignOut) {
            Button("退出登录", role: .destructive) { Task { await session.signOut() } }
            Button("取消", role: .cancel) { }
        }
    }

    @ViewBuilder private func sections(_ value: AccountSettings) -> some View {
        Section { profile(value) }
        Section {
            editRow("用户名", symbol: "person.fill", color: .gray, value: value.username, field: .username)
            editRow("邮箱", symbol: "envelope.fill", color: .blue, value: value.email, field: .email)
            editRow("密码", symbol: "key.fill", color: .gray, value: nil, field: .password)
        }
        Section {
            ShareLink(item: session.client.webURL.appending(path: "profile/\(value.userId)"), subject: Text("Leximory"), message: Text("我在 Leximory 上学语言")) {
                SettingsRow("分享学习进度", symbol: "chart.line.uptrend.xyaxis", color: .green, accessory: "square.and.arrow.up")
            }
        }
        Section {
            Button("退出登录", role: .destructive) { confirmsSignOut = true }.disabled(model.busy)
            Button("删除账号", role: .destructive) {
                session.deletion.prepare(userID: value.userId)
                session.deletion.presented = true
            }
            .disabled(model.editingUnavailable)
        }
    }

    private func profile(_ value: AccountSettings) -> some View {
        let session = session, image = value.image, uploading = photo != nil && model.busy
        return VStack(spacing: 10) {
            PhotosPicker(selection: $photo, matching: .images) {
                AccountPhotoLabel(session: session, image: image, uploading: uploading)
            }
            .buttonStyle(.plain)
            .disabled(model.editingUnavailable)
            .accessibilityLabel("更换头像")
            .accessibilityIdentifier("account-avatar")
            VStack(spacing: 2) {
                Text(value.username ?? "你好 👋").interfaceFont(24, semibold: true, style: .title2)
                    .fixedSize(horizontal: false, vertical: true)
                if let date = joinedDate(value.createdAt) {
                    Text("\(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))) 加入")
                        .interfaceFont(15, style: .subheadline).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }

    private func editRow(_ title: String, symbol: String, color: Color, value: String?, field: AccountEditor.Field) -> some View {
        Button { editor = field } label: {
            SettingsRow(title, symbol: symbol, color: color) { if let value { Text(value) } }
        }
        .disabled(model.editingUnavailable)
    }

    private func joinedDate(_ value: String) -> Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private static func avatarJPEG(_ data: Data) async -> Data? {
        await Task.detached {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85)
        }.value
    }
}

/// The photo with an 编辑 band across its foot, as on the Apple Account page.
private struct AccountPhotoLabel: View {
    let session: AccountSession
    let image: String?
    let uploading: Bool

    nonisolated init(session: AccountSession, image: String?, uploading: Bool) {
        self.session = session; self.image = image; self.uploading = uploading
    }

    var body: some View {
        AccountAvatar(session: session, image: image)
            .frame(width: 88, height: 88)
            .overlay(alignment: .bottom) {
                Group {
                    if uploading { ProgressView().controlSize(.small).tint(.white) }
                    else { Text("编辑").interfaceFont(11, semibold: true, style: .caption2) }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(.black.opacity(0.45))
            }
            .clipShape(Circle())
    }
}

private struct AccountEditor: View {
    enum Field: String, Identifiable {
        case username, email, password
        var id: String { rawValue }
        var title: String { switch self { case .username: "用户名"; case .email: "邮箱"; case .password: "密码" } }
    }
    let field: Field
    let session: AccountSession
    @State private var value: String
    @State private var confirmation = ""
    @State private var saving = false
    @State private var message: String?
    @State private var emailUpdated = false
    @Environment(\.dismiss) private var dismiss
    init(field: Field, session: AccountSession, username: String) {
        self.field = field; self.session = session
        _value = State(initialValue: field == .username ? username : "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if field == .password {
                        SecureField("新密码", text: $value).tint(.blue).textContentType(.newPassword)
                        SecureField("确认密码", text: $confirmation).tint(.blue).textContentType(.newPassword)
                    } else {
                        TextField(field == .email ? "电子邮箱地址" : "你的用户名", text: $value).tint(.blue)
                            .textContentType(field == .email ? .emailAddress : .nickname)
                            .keyboardType(field == .email ? .emailAddress : .default)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                if let message { Section { Text(message).foregroundStyle(.red) } }
            }
            .interfaceFont(17).navigationTitle(field.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    LeximorySheetCloseButton("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LeximorySheetConfirmButton("保存", busy: saving, action: save)
                        .disabled(saving || session.sync?.online == false || value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (field == .password && value != confirmation))
                }.sharedBackgroundVisibility(.hidden)
            }
            .interactiveDismissDisabled(saving)
            .alert("请确认新邮箱", isPresented: $emailUpdated) { Button("好") { dismiss() } } message: { Text("请查看邮箱中的确认邮件，完成邮箱更新。") }
        }.leximorySheetStyle().presentationDetents([.medium, .large])
    }
    private func save() {
        saving = true; message = nil
        Task {
            defer { saving = false }
            do {
                switch field {
                case .username: try await session.tokens.updateUsername(value.trimmingCharacters(in: .whitespacesAndNewlines))
                case .email: try await session.tokens.updateEmail(value.trimmingCharacters(in: .whitespacesAndNewlines))
                case .password: try await session.tokens.updatePassword(value)
                }
                value = ""; confirmation = ""
                if field == .email { emailUpdated = true } else { dismiss() }
            } catch { message = "更新失败，请检查填写内容后重试。" }
        }
    }
}

struct AccountSheetLinkLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).underline()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 11)).accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
