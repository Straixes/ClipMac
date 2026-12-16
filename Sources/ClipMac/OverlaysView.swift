import SwiftUI
import AppKit

// MARK: - 1. Quick Look Full Preview Overlay (Spacebar)

struct QuickLookOverlayView: View {
    @ObservedObject var store: ClipboardStore
    let item: ClipboardItem
    let onCopy: (ClipboardItem, Bool) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    store.previewingItemID = nil
                }

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tint)

                    Text(item.customTitle ?? headerTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    if item.hasRichFormatting {
                        Text("RTF / Style")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.18))
                            .foregroundStyle(.purple)
                            .clipShape(Capsule())
                    }

                    if let folder = store.folder(for: item.folderID) {
                        Text("\(folder.emoji) \(folder.name)")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16))
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Button {
                        store.previewingItemID = nil
                        store.openEditor(for: item)
                    } label: {
                        Label("Modifier", systemImage: "pencil")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        store.previewingItemID = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Fermer l'aperçu (Espace ou Échap)")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.5)

                // Body content
                previewBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.5)

                // Footer actions
                HStack(spacing: 8) {
                    quickContextButtons

                    Spacer()

                    if item.contentType == .text && item.hasRichFormatting {
                        Button {
                            onCopy(item, true)
                        } label: {
                            Text("⇧↵ Texte brut")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        onCopy(item, false)
                    } label: {
                        Text("↵ Copier")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
            .padding(14)
        }
    }

    private var headerTitle: String {
        switch item.contentType {
        case .text: return "Aperçu du texte"
        case .image: return item.displayTitle
        case .files: return "Fichiers copiés"
        }
    }

    @ViewBuilder
    private var previewBody: some View {
        switch item.contentType {
        case .text:
            let text = item.textContent ?? ""
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let colorInfo = TextTransforms.parseColor(text) {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(colorInfo.color)
                                .frame(width: 36, height: 36)
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.2)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(colorInfo.hexString).font(.system(size: 12, weight: .semibold, design: .monospaced))
                                Text(colorInfo.rgbString).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    Text(text)
                        .font(.system(size: 12.5, design: looksLikeCode(text) ? .monospaced : .default))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
            }

        case .image:
            if let fileName = item.imageFileName,
               let fullImage = StorageManager.shared.loadNSImage(fileName: fileName) {
                ScrollView([.vertical, .horizontal]) {
                    Image(nsImage: fullImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 390, maxHeight: 390)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .padding(12)
                }
            } else {
                Text("Image introuvable")
                    .foregroundStyle(.secondary)
            }

        case .files:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(item.filePaths ?? [], id: \.self) { path in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable()
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.system(size: 12.5, weight: .medium))
                                Text(path)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private var quickContextButtons: some View {
        switch item.contentType {
        case .text:
            let text = item.textContent ?? ""
            HStack(spacing: 6) {
                if let url = TextTransforms.extractFirstURL(from: text) {
                    Button {
                        NSWorkspace.shared.open(url)
                        PanelController.shared.hidePanel(restoreFocus: false)
                    } label: {
                        Label("Ouvrir", systemImage: "safari")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let colorInfo = TextTransforms.parseColor(text) {
                    Button {
                        store.copyTransformedString(colorInfo.rgbString, label: "Copié en RGB")
                        PanelController.shared.hidePanel(restoreFocus: true)
                    } label: {
                        Text("RGB")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let pretty = TextTransforms.prettyPrintJSON(text) {
                    Button {
                        store.copyTransformedString(pretty, label: "JSON formaté copié")
                        PanelController.shared.hidePanel(restoreFocus: true)
                    } label: {
                        Text("{ } JSON")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

        case .files:
            if let paths = item.filePaths, !paths.isEmpty {
                Button {
                    let urls = paths.map { URL(fileURLWithPath: $0) }
                    NSWorkspace.shared.activateFileViewerSelecting(urls)
                    PanelController.shared.hidePanel(restoreFocus: false)
                } label: {
                    Label("Afficher dans le Finder", systemImage: "folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

        case .image:
            Text(item.metadataSubtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func looksLikeCode(_ text: String) -> Bool {
        text.contains("{") || text.contains("func ") || text.contains("const ") || text.contains("import ") || text.contains("SELECT ")
    }
}

// MARK: - 2. Item / Snippet Editor Overlay

struct ItemEditorOverlayView: View {
    @ObservedObject var store: ClipboardStore
    let editingItemID: UUID?

    private var editingItem: ClipboardItem? {
        guard let id = editingItemID else { return nil }
        return store.items.first(where: { $0.id == id })
    }

    private var isTextEditable: Bool {
        guard let item = editingItem else { return true }
        return item.contentType == .text
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    store.activeModal = .none
                }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: editingItemID == nil ? "plus.bubble.fill" : "pencil")
                        .foregroundStyle(.tint)
                    Text(editingItemID == nil ? "Nouvel extrait épinglé" : "Modifier l'élément")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button {
                        store.activeModal = .none
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Titre personnalisé (optionnel)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Ex: Signature mail, Adresse, Commande SSH...", text: $store.editorTitleDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                }

                if !store.folders.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Dossier d'épinglage")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                folderChoiceChip(title: "Aucun", id: nil)
                                ForEach(store.folders) { folder in
                                    folderChoiceChip(title: "\(folder.emoji) \(folder.name)", id: folder.id)
                                }
                            }
                        }
                    }
                }

                if isTextEditable {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Contenu texte")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            // Quick in-editor text transforms
                            HStack(spacing: 4) {
                                miniTransformButton("MAJ") {
                                    store.editorTextDraft = store.editorTextDraft.uppercased()
                                }
                                miniTransformButton("min") {
                                    store.editorTextDraft = store.editorTextDraft.lowercased()
                                }
                                miniTransformButton("Espaces") {
                                    store.editorTextDraft = TextTransforms.cleanWhitespace(store.editorTextDraft)
                                }
                                if let pretty = TextTransforms.prettyPrintJSON(store.editorTextDraft) {
                                    miniTransformButton("JSON") {
                                        store.editorTextDraft = pretty
                                    }
                                }
                            }
                        }

                        TextEditor(text: $store.editorTextDraft)
                            .font(.system(size: 12.5, design: .monospaced))
                            .frame(minHeight: 160, maxHeight: 230)
                            .padding(6)
                            .background(Color.primary.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                    }
                }

                HStack {
                    Text("⌘ + ↵ pour enregistrer")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Annuler") {
                        store.activeModal = .none
                    }
                    .controlSize(.small)

                    Button("Enregistrer") {
                        store.saveEditorModal()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(16)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
            .padding(16)
        }
    }

    private func folderChoiceChip(title: String, id: UUID?) -> some View {
        let active = store.editorFolderIDDraft == id
        return Button {
            store.editorFolderIDDraft = id
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func miniTransformButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. Folder Create / Rename Overlay

struct FolderFormOverlayView: View {
    @ObservedObject var store: ClipboardStore
    let editingFolderID: UUID?

    private let suggestedEmojis = ["📁", "✉️", "💻", "🔗", "⭐️", "📝", "🚀", "🎨", "🔑", "📦"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    store.activeModal = .none
                }

            VStack(alignment: .leading, spacing: 12) {
                Text(editingFolderID == nil ? "Nouveau dossier d'épinglés" : "Renommer le dossier")
                    .font(.system(size: 14, weight: .semibold))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Icône")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(suggestedEmojis, id: \.self) { emoji in
                            Button {
                                store.folderEmojiDraft = emoji
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 15))
                                    .frame(width: 28, height: 28)
                                    .background(store.folderEmojiDraft == emoji ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Nom du dossier")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Ex: Mails, Code, Commandes, Liens...", text: $store.folderNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13))
                        .onSubmit {
                            store.saveFolderModal()
                        }
                }

                HStack {
                    Spacer()
                    Button("Annuler") {
                        store.activeModal = .none
                    }
                    .controlSize(.small)

                    Button(editingFolderID == nil ? "Créer" : "Enregistrer") {
                        store.saveFolderModal()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(store.folderNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
            .padding(24)
        }
    }
}

// MARK: - 4. Privacy & Excluded Apps Overlay

struct PrivacySettingsOverlayView: View {
    @ObservedObject var store: ClipboardStore

    var body: some View {
        let runningCandidates = store.runningAppsNotExcluded()

        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    store.activeModal = .none
                }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                    Text("Confidentialité & Applications exclues")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button {
                        store.activeModal = .none
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text("Les copies provenant de ces applications (gestionnaires de mots de passe par défaut) ne sont jamais enregistrées.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.excludedApps) { app in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { app.isEnabled },
                                    set: { _ in store.toggleExcludedApp(app) }
                                ))
                                .labelsHidden()
                                .controlSize(.small)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.name)
                                        .font(.system(size: 12, weight: .medium))
                                    Text(app.bundleID)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }

                                Spacer()

                                Button {
                                    store.removeExcludedApp(app)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }

                        if !runningCandidates.isEmpty {
                            Text("Ajouter une application ouverte en 1 clic :")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], spacing: 6) {
                                ForEach(runningCandidates, id: \.bundleID) { candidate in
                                    Button {
                                        store.addExcludedApp(bundleID: candidate.bundleID, name: candidate.name)
                                    } label: {
                                        HStack(spacing: 5) {
                                            if let icon = candidate.icon {
                                                Image(nsImage: icon)
                                                    .resizable()
                                                    .frame(width: 14, height: 14)
                                            }
                                            Text("+ \(candidate.name)")
                                                .font(.system(size: 11))
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 5)
                                        .background(Color.primary.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)

                Divider().opacity(0.5)

                HStack {
                    Button("Choisir une app…") {
                        store.pickAppFromDiskToExclude()
                    }
                    .controlSize(.small)

                    Button("Valeurs par défaut") {
                        store.resetExcludedAppsToDefaults()
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Fermer") {
                        store.activeModal = .none
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
            .padding(14)
        }
    }
}
