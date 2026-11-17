import AppKit

@main struct HistoryLayoutChecks {
    static func main() {
        _ = NSApplication.shared
        let content=NSView(frame: NSRect(x: 0,y: 0,width: 1032,height: 130))
        let options=NSStackView(views: [NSButton(title: "Cancel",target: nil,action: nil),NSButton(title: "Stop now",target: nil,action: nil)])
        options.spacing=10; options.isHidden=true
        let scroll=ActionHistoryScrollView()
        let panel=NSStackView(); panel.orientation = .vertical; panel.alignment = .leading
        panel.edgeInsets=NSEdgeInsets(top: 7,left: 10,bottom: 7,right: 10)
        let navigation=NSStackView(views: [NSButton(title: "Preflop",target: nil,action: nil),NSButton(title: "Flop",target: nil,action: nil)])
        panel.addArrangedSubview(navigation); panel.addArrangedSubview(scroll)
        scroll.heightAnchor.constraint(equalToConstant: 74).isActive=true
        scroll.widthAnchor.constraint(equalTo: panel.widthAnchor,constant: -20).isActive=true
        panel.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive=true
        let spacer=NSView(); spacer.isHidden=true
        let toolbar=HistoryToolbar(views: [options,panel,spacer],history: panel,spacer: spacer)
        toolbar.translatesAutoresizingMaskIntoConstraints=false; content.addSubview(toolbar)
        NSLayoutConstraint.activate([toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),toolbar.topAnchor.constraint(equalTo: content.topAnchor),toolbar.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        let actions=(0..<10).map { HandHistoryAction(street: "Preflop",board: [],seat: "UTG",action: $0==0 ? "Raise to 2.5bb" : "Fold",amountBB: nil) }
        func layout(_ history: [HandHistoryAction]) {
            scroll.show(history); content.layoutSubtreeIfNeeded(); scroll.layoutSubtreeIfNeeded()
        }
        layout(actions)
        let width=scroll.contentSize.width
        assert(width>=1000,"History did not fill the empty toolbar: \(width)")
        for _ in 0..<40 {
            for view in navigation.arrangedSubviews { navigation.removeArrangedSubview(view); view.removeFromSuperview() }
            navigation.addArrangedSubview(NSButton(title: "Preflop",target: nil,action: nil))
            navigation.addArrangedSubview(NSButton(title: "Flop",target: nil,action: nil))
            layout(actions)
            assert(abs(scroll.contentSize.width-width)<0.1)
            assert(scroll.contentView.bounds.minX==0)
            assert(scroll.horizontalScroller?.isHidden != false,"Scroller visible despite fitting content")
        }
        content.setFrameSize(NSSize(width: 400,height: 130)); layout(actions)
        assert(scroll.strip.frame.width>scroll.contentSize.width)
        assert(scroll.horizontalScroller?.isHidden==false)
        scroll.contentView.scroll(to: NSPoint(x: 90,y: 0)); scroll.reflectScrolledClipView(scroll.contentView)
        layout(actions)
        assert(abs(scroll.contentView.bounds.minX-90)<0.1,"Unchanged rewind jumped to the end")
        layout(actions+[HandHistoryAction(street: "Flop",board: ["Js","Th","8c"],seat: "SB",action: "Check",amountBB: nil)])
        assert(abs(scroll.contentView.bounds.minX-(scroll.strip.frame.width-scroll.contentSize.width))<0.1)
        layout(actions)
        assert(scroll.contentView.bounds.minX==0,"Rewinding retained a stale offset")
        content.setFrameSize(NSSize(width: 1032,height: 130)); layout(actions)
        assert(scroll.contentView.bounds.minX==0 && scroll.horizontalScroller?.isHidden != false)
        options.isHidden=false; layout(actions)
        let remaining=scroll.contentSize.width
        assert(remaining>700 && remaining<1000,"Remaining \(remaining), controls \(options.frame.width), panel \(panel.frame.width), hidden \(options.isHidden)")
        options.isHidden=true; layout(actions)
        assert(abs(scroll.contentSize.width-width)<0.1)
        print("History layout passed: 40 repeated rewinds, flexible width, real overflow only, preserved offsets, rewind reset and window/control resizing.")
    }
}
