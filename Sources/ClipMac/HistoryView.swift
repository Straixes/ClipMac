import SwiftUI
import AppKit

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct HistoryPanelView: View {
    @ObservedObject var store: ClipboardStore
    let onSelectItem: (ClipboardItem, Bool) -> Void
    let onClose: () -> Void

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let items = store.filteredItems
        let pinnedCount = store.items.filter(\.isPinned).count

        ZStack {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow)

            VStack(spacing: 0) {
                // 1. Top Header
                headerBar
                    .padding(.horizontal, 14)
                    .padding(.top, 13)
                    .padding(.bottom, 8)

                // 2. Folders & Filter Pills Bar
                foldersFilterBar(pinnedCount: pinnedCount)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)

                // 3. Search Bar
                searchBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                Divider().opacity(0.5)

                // 4. Items List
                if items.isEmpty {
                    emptyStateView
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    ClipboardCardView(
                                        store: store,
                                        item: item,
                                        index: index,
                                        isSelected: index == store.selectedIndex,
                                        isHovered: store.hoveredItemID == item.id,
                                        onHoverChange: { hovering in
                                            if hovering {
                                                store.hoveredItemID = item.id
                                            } else if store.hoveredItemID == item.id {
                                                store.hoveredItemID = nil
                                            }
                                        },
                                        onSelect: { plainOnly in
                                            onSelectItem(item, plainOnly)
                                        }
                                    )
                                    .id(item.id)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                        .onChange(of: store.selectedIndex) { _, newIndex in
                            if newIndex >= 0 && newIndex < items.count {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    proxy.scrollTo(items[newIndex].id, anchor: nil)
                                }
                            }
                        }
                    }
                }

                Divider().opacity(0.5)

                // 5. Footer
                footerBar
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }

            // 6. Overlays (Quick Look, Editor, Folder Form, Privacy)
            if let previewItem = store.previewingItem {
                QuickLookOverlayView(
                    store: store,
                    item: previewItem,
                    onCopy: { chosen, plainOnly in
                        onSelectItem(chosen, plainOnly)
                    }
                )
            }

            switch store.activeModal {
            case .none:
                EmptyView()
            case .editor(let editingID):
                ItemEditorOverlayView(store: store, editingItemID: editingID)
            case .folderForm(let folderID):
                FolderFormOverlayView(store: store, editingFolderID: folderID)
            case .privacySettings:
                PrivacySettingsOverlayView(store: store)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onAppear {
            store.launchAtLogin = LaunchAgentManager.shared.isEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: .clipMacPanelDidOpen)) { _ in
            store.launchAtLogin = LaunchAgentManager.shared.isEnabled
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                isSearchFocused = true
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text("Presse-papiers")
                .font(.system(size: 13, weight: .semibold))

            if store.isMonitoringPaused {
                Text("Pause")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08))
                    .foregroundStyle(.secondary)
                    .clipShape(Capsule())
            } else if let feedback = store.statusFeedbackMessage {
                Text(feedback)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                PanelController.shared.hidePanel(restoreFocus: false)
                HubPanelController.shared.showPanel(anchorStatusButton: HubPanelController.shared.lastStatusButton)
            } label: {
                Text("Hub")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Ouvrir le Hub d'outils")

            Button {
                store.openNewSnippetModal()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("Extrait")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.primary.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Créer un nouvel extrait épinglé (⌘N)")

            // Settings Menu
            Menu {
                Toggle("Lancer au démarrage du Mac", isOn: Binding(
                    get: { store.launchAtLogin },
                    set: { newVal in
                        store.launchAtLogin = newVal
                        LaunchAgentManager.shared.setEnabled(newVal)
                    }
                ))

                Toggle("Mettre en pause l'historique", isOn: $store.isMonitoringPaused)

                Button {
                    store.activeModal = .privacySettings
                } label: {
                    Label("Confidentialité & Apps exclues…", systemImage: "lock.shield")
                }

                Divider()

                Menu("Raccourci clavier (\(store.shortcutPreset.label))") {
                    ForEach(ShortcutPreset.allCases) { preset in
                        Button {
                            store.shortcutPreset = preset
                        } label: {
                            Text(store.shortcutPreset == preset ? "✓ \(preset.label)" : "   \(preset.label)")
                        }
                    }
                }

                Menu("Conservation hors épinglés (\(retentionLabel(store.retentionDays)))") {
                    ForEach([7, 14, 30, 90, 0], id: \.self) { days in
                        Button {
                            store.retentionDays = days
                        } label: {
                            let label = retentionLabel(days)
                            Text(store.retentionDays == days ? "✓ \(label)" : "   \(label)")
                        }
                    }
                }

                Menu("Limite d'éléments (\(store.maxHistoryCount))") {
                    ForEach([50, 100, 200, 500], id: \.self) { limit in
                        Button {
                            store.maxHistoryCount = limit
                        } label: {
                            Text(store.maxHistoryCount == limit ? "✓ \(limit) éléments" : "   \(limit) éléments")
                        }
                    }
                }

                Divider()

                Button("Tout effacer (sauf épinglés)", role: .destructive) {
                    store.clearUnpinned()
                }
                .disabled(store.items.filter { !$0.isPinned }.isEmpty)

                Divider()

                Button("Quitter ClipMac") {
                    NSApplication.shared.terminate(nil)
                }
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func retentionLabel(_ days: Int) -> String {
        days == 0 ? "Illimitée" : "\(days) jours"
    }

    // MARK: - Folders & Filter Pills

    private func foldersFilterBar(pinnedCount: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                FilterPillButton(
                    title: "Tout",
                    count: store.items.count,
                    isActive: store.filterSelection == .all
                ) {
                    store.filterSelection = .all
                }

                FilterPillButton(
                    title: "Épinglés",
                    count: pinnedCount,
                    isActive: store.filterSelection == .pinned
                ) {
                    store.filterSelection = .pinned
                }

                ForEach(store.folders) { folder in
                    let folderCount = store.items.filter { $0.isPinned && $0.folderID == folder.id }.count
                    FilterPillButton(
                        title: "\(folder.emoji) \(folder.name)",
                        count: folderCount,
                        isActive: store.filterSelection == .folder(folder.id)
                    ) {
                        store.filterSelection = .folder(folder.id)
                    }
                    .contextMenu {
                        Button("Renommer « \(folder.name) »…") {
                            store.openRenameFolderModal(folder)
                        }
                        Divider()
                        Button("Supprimer le dossier", role: .destructive) {
                            store.deleteFolder(folder)
                        }
                    }
                }

                Button {
                    store.openCreateFolderModal()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 10))
                        Text("Dossier")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Créer un dossier pour classer tes éléments épinglés (clic droit sur un dossier pour le modifier)")
            }
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Rechercher texte, titre, fichier, app...", text: $store.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFocused)

            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Text(store.shortcutPreset.label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Empty State & Footer

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: store.filterSelection == .all ? "clipboard" : "pin")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)

            Text(emptyTitle)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            Text(emptySubtitle)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        if !store.searchQuery.isEmpty { return "Aucun résultat" }
        switch store.filterSelection {
        case .all: return "Ton historique est vide"
        case .pinned: return "Aucun élément épinglé"
        case .folder(let id):
            let name = store.folder(for: id)?.name ?? "Dossier"
            return "« \(name) » est vide"
        }
    }

    private var emptySubtitle: String {
        if !store.searchQuery.isEmpty {
            return "Essaie avec un autre mot-clé."
        }
        switch store.filterSelection {
        case .all:
            return "Copie du texte (avec ou sans style), une image ou un fichier (⌘C) pour le retrouver ici."
        case .pinned:
            return "Épingle un élément avec 📌 (ou ⌘P) : il ne sera jamais effacé par la limite des \(store.retentionDays) jours."
        case .folder:
            return "Clique sur « ⋯ » sur n'importe quel élément ou « + Extrait » pour l'ajouter dans ce dossier."
        }
    }

    private var footerBar: some View {
        HStack {
            Text("\(store.filteredItems.count) élément\(store.filteredItems.count > 1 ? "s" : "")  ·  ↵ Copier  ·  Espace Aperçu")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer()

            let unpinnedCount = store.items.filter { !$0.isPinned }.count
            if unpinnedCount > 0 && store.filterSelection == .all {
                Button {
                    store.clearUnpinned()
                } label: {
                    Text("Effacer")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Efface tout l'historique sauf les éléments épinglés")
            }
        }
    }
}

private struct FilterPillButton: View {
    let title: String
    let count: Int
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .primary : .secondary)
                Text("\(count)")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(isActive ? .secondary : .tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isActive ? Color.primary.opacity(0.11) : Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Card View

struct ClipboardCardView: View {
    @ObservedObject var store: ClipboardStore
    let item: ClipboardItem
    let index: Int
    let isSelected: Bool
    let isHovered: Bool
    let onHoverChange: (Bool) -> Void
    let onSelect: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Optional custom title & badges row
            if let customTitle = item.customTitle, !customTitle.isEmpty {
                HStack(spacing: 6) {
                    Text(customTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                    Spacer()
                }
            }

            // Main preview + actions column
            HStack(alignment: .top, spacing: 10) {
                contentPreview
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Right column: Quick Look, Pin, Actions menu, Delete / Shortcut badge
                HStack(spacing: 4) {
                    if isHovered || isSelected {
                        Button {
                            store.previewingItemID = item.id
                        } label: {
                            Image(systemName: "eye")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Aperçu grand format (Espace)")
                    }

                    if item.isPinned || isHovered || isSelected {
                        Button {
                            store.togglePin(item)
                        } label: {
                            Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(item.isPinned ? Color.orange : Color.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(item.isPinned ? "Désépingler (⌘P)" : "Épingler (⌘P)")
                    }

                    if isHovered || isSelected {
                        Menu {
                            cardContextMenuItems
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Actions rapides & dossiers")

                        Button {
                            store.deleteItem(item)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Supprimer (⌘⌫)")
                    } else if index < 9 {
                        Text("⌘\(index + 1)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }

            // Metadata & Badges Footer
            HStack(spacing: 5) {
                if let appIcon = sourceAppIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 13, height: 13)
                } else {
                    Image(systemName: typeSystemIcon)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                Text(item.metadataSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if item.hasRichFormatting {
                    Text("RTF")
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07))
                        .foregroundStyle(.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5))
                        .help("Mise en forme conservée (⇧+Entrée pour copier sans style)")
                }

                if let folder = store.folder(for: item.folderID) {
                    Text("\(folder.emoji) \(folder.name)")
                        .font(.system(size: 9.5))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06))
                        .foregroundStyle(.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5))
                }

                Spacer()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            let shiftHeld = NSEvent.modifierFlags.contains(.shift)
            onSelect(shiftHeld)
        }
        .contextMenu {
            cardContextMenuItems
        }
        .onHover { hovering in
            onHoverChange(hovering)
        }
    }

    // MARK: - Context / Quick Actions Menu

    @ViewBuilder
    private var cardContextMenuItems: some View {
        Button {
            onSelect(false)
        } label: {
            Label(item.hasRichFormatting ? "Copier avec mise en forme (↵)" : "Copier dans le presse-papiers (↵)", systemImage: "doc.on.doc")
        }

        if item.contentType == .text && item.hasRichFormatting {
            Button {
                onSelect(true)
            } label: {
                Label("Copier en texte brut sans style (⇧↵)", systemImage: "doc.plaintext")
            }
        }

        Button {
            store.previewingItemID = item.id
        } label: {
            Label("Aperçu grand format (Espace)", systemImage: "eye")
        }

        Button {
            store.openEditor(for: item)
        } label: {
            Label(item.contentType == .text ? "Modifier le texte / titre… (⌘E)" : "Renommer / Dossier… (⌘E)", systemImage: "pencil")
        }

        Divider()

        // Pin & Folder submenu
        Button {
            store.togglePin(item)
        } label: {
            Label(item.isPinned ? "Désépingler" : "Épingler (protégé des 14 j)", systemImage: item.isPinned ? "pin.slash" : "pin")
        }

        Menu("Classer dans un dossier") {
            Button {
                store.assignItem(item, toFolder: nil)
            } label: {
                Text(item.folderID == nil ? "✓ Aucun dossier" : "   Aucun dossier")
            }

            ForEach(store.folders) { folder in
                Button {
                    store.assignItem(item, toFolder: folder.id)
                } label: {
                    let prefix = (item.folderID == folder.id) ? "✓ " : "   "
                    Text("\(prefix)\(folder.emoji) \(folder.name)")
                }
            }

            Divider()

            Button("+ Nouveau dossier…") {
                store.openCreateFolderModal()
            }
        }

        // Content-specific Quick Actions
        if item.contentType == .text, let text = item.textContent {
            Divider()

            if let url = TextTransforms.extractFirstURL(from: text) {
                Button {
                    NSWorkspace.shared.open(url)
                    PanelController.shared.hidePanel(restoreFocus: false)
                } label: {
                    Label("Ouvrir le lien dans le navigateur", systemImage: "safari")
                }
            }

            if let colorInfo = TextTransforms.parseColor(text) {
                Button("Copier la couleur en \(colorInfo.hexString)") {
                    store.copyTransformedString(colorInfo.hexString, label: "Copié \(colorInfo.hexString)")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
                Button("Copier la couleur en \(colorInfo.rgbString)") {
                    store.copyTransformedString(colorInfo.rgbString, label: "Copié RGB")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
            }

            Menu("Transformer et copier") {
                Button("EN MAJUSCULES") {
                    store.copyTransformedString(text.uppercased(), label: "Copié en MAJUSCULES")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
                Button("en minuscules") {
                    store.copyTransformedString(text.lowercased(), label: "Copié en minuscules")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
                Button("Première Lettre Majuscule") {
                    store.copyTransformedString(text.capitalized, label: "Copié")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
                Button("Nettoyer les espaces superflus") {
                    store.copyTransformedString(TextTransforms.cleanWhitespace(text), label: "Espaces nettoyés")
                    PanelController.shared.hidePanel(restoreFocus: true)
                }
                if let pretty = TextTransforms.prettyPrintJSON(text) {
                    Divider()
                    Button("Formater le JSON (Pretty)") {
                        store.copyTransformedString(pretty, label: "JSON formaté copié")
                        PanelController.shared.hidePanel(restoreFocus: true)
                    }
                }
                if let mini = TextTransforms.minifyJSON(text) {
                    Button("Minifier le JSON (1 ligne)") {
                        store.copyTransformedString(mini, label: "JSON minifié copié")
                        PanelController.shared.hidePanel(restoreFocus: true)
                    }
                }
            }
        }

        if item.contentType == .files, let paths = item.filePaths, !paths.isEmpty {
            Divider()
            Button {
                let urls = paths.map { URL(fileURLWithPath: $0) }
                NSWorkspace.shared.activateFileViewerSelecting(urls)
                PanelController.shared.hidePanel(restoreFocus: false)
            } label: {
                Label("Afficher dans le Finder", systemImage: "folder")
            }
        }

        Divider()

        Button(role: .destructive) {
            store.deleteItem(item)
        } label: {
            Label("Supprimer (⌘⌫)", systemImage: "trash")
        }
    }

    // MARK: - Card Preview Body

    @ViewBuilder
    private var contentPreview: some View {
        switch item.contentType {
        case .text:
            let text = item.displayTitle
            HStack(alignment: .top, spacing: 8) {
                if let colorInfo = TextTransforms.parseColor(text) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(colorInfo.color)
                        .frame(width: 16, height: 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Color.primary.opacity(0.2), lineWidth: 1)
                        )
                        .padding(.top, 2)
                } else if TextTransforms.extractFirstURL(from: text) != nil && !text.contains("\n") {
                    Image(systemName: "link")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.blue)
                        .padding(.top, 2)
                }

                Text(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }

        case .image:
            if let thumbImage = StorageManager.shared.loadThumbnailImage(item: item) {
                Image(nsImage: thumbImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    )
            } else {
                Label("Image introuvable", systemImage: "photo")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

        case .files:
            HStack(spacing: 8) {
                if let firstPath = item.filePaths?.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: firstPath))
                        .resizable()
                        .frame(width: 28, height: 28)
                } else {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if let firstPath = item.filePaths?.first {
                        Text(URL(fileURLWithPath: firstPath).deletingLastPathComponent().path)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    private var cardBackground: Color {
        if isSelected {
            return Color.primary.opacity(0.095)
        }
        if isHovered {
            return Color.primary.opacity(0.06)
        }
        return Color.primary.opacity(0.03)
    }

    private var borderColor: Color {
        if isSelected {
            return Color.primary.opacity(0.28)
        }
        if item.isPinned {
            return Color(nsColor: NSColor(calibratedRed: 0.94, green: 0.54, blue: 0.20, alpha: 0.35))
        }
        return Color.primary.opacity(0.07)
    }

    private var typeSystemIcon: String {
        switch item.contentType {
        case .text: return "text.alignleft"
        case .image: return "photo"
        case .files: return "folder"
        }
    }

    private var sourceAppIcon: NSImage? {
        guard let bundleID = item.sourceAppBundleID,
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: appURL.path)
    }
}
