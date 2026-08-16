//
//  NotepadEffect.swift
//  Notchmeister
//

import AppKit

// NOTE: The panel is a nonactivating panel (like Spotlight) so the text view can take keyboard
// input without bringing Notchmeister and its windows to the front.

class NotepadPanel: NSPanel {

	override var canBecomeKey: Bool {
		return true
	}

}

// NOTE: NotchEffect doesn't inherit from NSObject, so this small helper conforms to
// NSTextViewDelegate on the effect's behalf.

private class NotepadTextDelegate: NSObject, NSTextViewDelegate {

	var textDidChangeHandler: ((String) -> Void)?
	var cancelHandler: (() -> Void)?

	func textDidChange(_ notification: Notification) {
		if let textView = notification.object as? NSTextView {
			textDidChangeHandler?(textView.string)
		}
	}

	func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
		// the escape key can arrive as either cancelOperation: or complete: depending on the text view state
		if commandSelector == #selector(NSResponder.cancelOperation(_:)) || commandSelector == #selector(NSTextView.complete(_:)) {
			cancelHandler?()
			return true
		}
		return false
	}

}

class NotepadEffect: NotchEffect {

	static let panelSize = CGSize(width: 320, height: 180)
	static let panelSpacing: CGFloat = 4

	var panel: NotepadPanel?
	weak var textView: NSTextView?

	private let textDelegate = NotepadTextDelegate()

	var wasUnderNotch = false

	var globalClickMonitor: Any?
	var localClickMonitor: Any?
	var resignKeyObserver: NSObjectProtocol?

	required init(with parentLayer: CALayer, in parentView: NSView, of parentWindow: NSWindow) {
		super.init(with: parentLayer, in: parentView, of: parentWindow)
	}

	override func start() {
		createPanel()

		textDelegate.textDidChangeHandler = { text in
			Defaults.noteText = text
		}
		textDelegate.cancelHandler = { [weak self] in
			self?.hidePanel()
		}

		// NOTE: The NotchWindow ignores mouse events, so clicks on the notch are watched with
		// event monitors: the global monitor catches clicks delivered to other applications and
		// the local monitor catches clicks in Notchmeister's own windows.
		globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
			self?.handleClick(at: Self.screenLocation(for: event))
		}
		localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
			self?.handleClick(at: Self.screenLocation(for: event))
			return event
		}
	}

	override func end() {
		if let globalClickMonitor = globalClickMonitor {
			NSEvent.removeMonitor(globalClickMonitor)
			self.globalClickMonitor = nil
		}
		if let localClickMonitor = localClickMonitor {
			NSEvent.removeMonitor(localClickMonitor)
			self.localClickMonitor = nil
		}
		if let resignKeyObserver = resignKeyObserver {
			NotificationCenter.default.removeObserver(resignKeyObserver)
			self.resignKeyObserver = nil
		}

		hidePanel()
		panel?.close()
		panel = nil
	}

	override func mouseEntered(at point: CGPoint, underNotch: Bool) {
		wasUnderNotch = underNotch
		if underNotch {
			showPanel()
		}
	}

	override func mouseMoved(at point: CGPoint, underNotch: Bool) {
		if underNotch && !wasUnderNotch {
			showPanel()
		}
		wasUnderNotch = underNotch
	}

	override func mouseExited(at point: CGPoint, underNotch: Bool) {
		wasUnderNotch = false
	}

	//MARK: - Panel

	private func createPanel() {
		let contentRect = CGRect(origin: .zero, size: Self.panelSize)
		let panel = NotepadPanel(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		panel.level = .popUpMenu
		panel.isOpaque = false
		panel.backgroundColor = .clear
		panel.hasShadow = true
		panel.isMovable = false
		panel.hidesOnDeactivate = false
		panel.isReleasedWhenClosed = false
		panel.collectionBehavior = [.transient, .canJoinAllSpaces]

		let containerView = NSVisualEffectView(frame: contentRect)
		containerView.material = .hudWindow
		containerView.state = .active
		containerView.wantsLayer = true
		containerView.layer?.cornerRadius = .notchLowerRadius
		containerView.layer?.masksToBounds = true

		let scrollView = NSTextView.scrollableTextView()
		scrollView.frame = containerView.bounds.insetBy(dx: 8, dy: 8)
		scrollView.autoresizingMask = [.width, .height]
		scrollView.drawsBackground = false
		scrollView.hasVerticalScroller = true

		if let textView = scrollView.documentView as? NSTextView {
			textView.drawsBackground = false
			textView.isRichText = false
			textView.allowsUndo = true
			textView.font = NSFont.systemFont(ofSize: 13)
			textView.textColor = .labelColor
			textView.insertionPointColor = .labelColor
			textView.textContainerInset = CGSize(width: 4, height: 4)
			textView.delegate = textDelegate
			self.textView = textView
		}

		containerView.addSubview(scrollView)
		panel.contentView = containerView

		// hide the notepad when the user clicks somewhere else and the panel loses key status
		resignKeyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
			self?.hidePanel()
		}

		self.panel = panel
	}

	private var notchScreenRect: CGRect? {
		guard let parentView = parentView, let window = parentView.window else { return nil }

		let windowRect = parentView.convert(parentView.bounds, to: nil)
		return window.convertToScreen(windowRect)
	}

	private func showPanel() {
		guard let panel = panel, !panel.isVisible else { return }
		guard let notchRect = notchScreenRect else { return }

		textView?.string = Defaults.noteText

		let origin = CGPoint(x: notchRect.midX - panel.frame.width / 2, y: notchRect.minY - panel.frame.height - Self.panelSpacing)
		panel.setFrameOrigin(origin)
		panel.makeKeyAndOrderFront(nil)
		panel.makeFirstResponder(textView)
	}

	private func hidePanel() {
		guard let panel = panel, panel.isVisible else { return }

		if let textView = textView {
			Defaults.noteText = textView.string
		}
		panel.orderOut(nil)
	}

	//MARK: - Clicking

	private static func screenLocation(for event: NSEvent) -> CGPoint {
		if let eventWindow = event.window {
			return eventWindow.convertPoint(toScreen: event.locationInWindow)
		}
		else {
			// a nil window indicates screen coordinates
			return event.locationInWindow
		}
	}

	private func handleClick(at screenPoint: CGPoint) {
		guard let notchRect = notchScreenRect else { return }

		if notchRect.contains(screenPoint) {
			if let panel = panel, panel.isVisible {
				hidePanel()
			}
			else {
				showPanel()
			}
		}
	}

}
