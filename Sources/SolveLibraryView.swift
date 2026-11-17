import AppKit

final class SolveLibraryView: RangeOverlay {
    private let cache: SolveCache
    private let onOpen: (SavedSolve) throws -> Void
    private let rows=SidebarStack()
    init(cache: SolveCache, entries: [SavedSolve], onOpen: @escaping (SavedSolve) throws -> Void) {
        self.cache=cache; self.onOpen=onOpen
        super.init(title: "Saved solves")
        let tools=NSStackView(views: [NSButton(title: "Import solve…",target: self,action: #selector(importSolve)),NSButton(title: "Show in Finder",target: self,action: #selector(showFolder))])
        tools.spacing=10; panel.addArrangedSubview(tools)
        let scroll=NSScrollView(); scroll.drawsBackground=false; scroll.hasVerticalScroller=true
        scroll.widthAnchor.constraint(equalToConstant: 412).isActive=true
        scroll.heightAnchor.constraint(equalToConstant: 370).isActive=true
        rows.orientation = .vertical; rows.alignment = .leading; rows.spacing=14
        scroll.documentView=rows; rows.translatesAutoresizingMaskIntoConstraints=false
        rows.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive=true
        panel.addArrangedSubview(scroll)
        reload(entries)
        panel.addArrangedSubview(message)
        panel.addArrangedSubview(NSButton(title: "Close",target: self,action: #selector(dismiss)))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    private var entries=[SavedSolve]()
    private func reload(_ entries: [SavedSolve]) {
        self.entries=entries
        for view in rows.arrangedSubviews { rows.removeArrangedSubview(view); view.removeFromSuperview() }
        if entries.isEmpty { rows.addArrangedSubview(NSTextField(labelWithString: "Completed solves will appear here.")) }
        let formatter=DateFormatter(); formatter.dateStyle = .short; formatter.timeStyle = .short
        for (index,entry) in entries.enumerated() {
            let input=entry.manifest.input, quality=entry.manifest.quality
            let title=NSTextField(labelWithString: "")
            title.attributedStringValue=suitColoredText(input.board.map(cardDisplay).joined(separator: " "),font: .systemFont(ofSize: 16,weight: .semibold))
            let summary=NSTextField(wrappingLabelWithString: "\(input.oopSeat) vs \(input.ipSeat) · Pot \(String(format: "%.4g",input.pot)) BB · Stack \(String(format: "%.4g",input.stack)) BB")
            summary.font = .systemFont(ofSize: 11)
            var qualityText=quality.iterations.map { "\($0) iterations" } ?? "Imported solve"
            if let exploitability=quality.exploitability { qualityText += String(format: " · %.3f%%",exploitability) }
            if quality.stoppedEarly { qualityText += " · stopped" }
            let detail=NSTextField(labelWithString: qualityText+"\n"+formatter.string(from: entry.manifest.created))
            detail.font = .systemFont(ofSize: 11); detail.textColor = .secondaryLabelColor
            let text=NSStackView(views: [title,summary,detail]); text.orientation = .vertical; text.alignment = .leading; text.spacing=3
            let open=NSButton(title: "Open",target: self,action: #selector(openSolve(_:))); open.tag=index
            let row=NSStackView(views: [text,open]); row.spacing=10; row.alignment = .centerY
            rows.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive=true
        }
    }
    @objc private func openSolve(_ sender: NSButton) {
        guard entries.indices.contains(sender.tag) else { return }
        do { try onOpen(entries[sender.tag]); dismiss() }
        catch { message.stringValue=String(describing: error); message.textColor = .systemOrange }
    }
    @objc private func showFolder() {
        if FileManager.default.fileExists(atPath: cache.directory.path) { NSWorkspace.shared.open(cache.directory) }
    }
    @objc private func importSolve() {
        guard let window=window else { return }
        let picker=NSOpenPanel(); picker.canChooseFiles=false; picker.canChooseDirectories=true
        picker.message="Choose a completed solve folder containing setup.json and result.json."
        picker.beginSheetModal(for: window) { [weak self] response in
            guard let self=self,response == .OK,let output=picker.url else { return }
            do { try self.cache.importSolve(output); self.reload(try self.cache.entries()); self.message.stringValue="" }
            catch { self.message.stringValue=String(describing: error); self.message.textColor = .systemOrange }
        }
    }
}
