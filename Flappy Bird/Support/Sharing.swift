//
//  Sharing.swift
//  Flappy Bird
//
//  The system's share sheet and file picker. Apple TV and Apple Watch don't have
//  them.
//

#if os(iOS) || os(macOS)
import SpriteKit
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#else
import AppKit
#endif

extension UTType {
    /// Declared in the Info.plist files.
    static let flappyReplay = UTType(exportedAs: "org.brandonplank.flappybird.replay")
}

enum Sharing {

    /// - Parameter source: What the sheet points at on large screens, in the
    ///   coordinates of the view.
    static func share(image: CGImage, text: String, from view: SKView, source: CGRect) {
        #if os(iOS)
        show([UIImage(cgImage: image), text], from: view, source: source)
        #else
        show([NSImage(cgImage: image, size: .zero), text], from: view, source: source)
        #endif
    }

    static func share(text: String, from view: SKView, source: CGRect) {
        show([text], from: view, source: source)
    }

    static func share(file: URL, from view: SKView, source: CGRect) {
        show([file], from: view, source: source)
    }

    #if os(iOS)
    private static func show(_ items: [Any], from view: SKView, source: CGRect) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = source
        present(sheet, from: view)
    }

    private static func present(_ controller: UIViewController, from view: SKView) {
        var top = view.window?.rootViewController

        while let next = top?.presentedViewController {
            top = next
        }

        top?.present(controller, animated: true)
    }

    // MARK: Choosing a File

    /// The picker doesn't keep its delegate.
    private static var pickerDelegate: PickerDelegate?

    static func chooseReplay(from view: SKView, then open: @escaping (URL) -> Void) {
        let delegate = PickerDelegate(open: open)
        pickerDelegate = delegate

        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.flappyReplay],
            asCopy: true
        )
        picker.delegate = delegate
        present(picker, from: view)
    }

    private final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
        private let open: (URL) -> Void

        init(open: @escaping (URL) -> Void) {
            self.open = open
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            urls.first.map(open)
        }
    }
    #else
    private static let menuDelegate = MenuDelegate()

    private static func show(_ items: [Any], from view: SKView, source: CGRect) {
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = menuDelegate
        picker.show(relativeTo: source, of: view, preferredEdge: .minY)
    }

    /// Adds ways to copy text and save files, which the share menu doesn't have.
    private final class MenuDelegate: NSObject, NSSharingServicePickerDelegate {
        func sharingServicePicker(
            _ picker: NSSharingServicePicker,
            sharingServicesForItems items: [Any],
            proposedSharingServices proposed: [NSSharingService]
        ) -> [NSSharingService] {
            if items.count == 1, let text = items.first as? String {
                let copy = NSSharingService(
                    title: localized("Copy"),
                    image: NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil) ?? NSImage(),
                    alternateImage: nil
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }

                return [copy] + proposed
            }

            guard let file = items.first as? URL else {
                return proposed
            }

            let save = NSSharingService(
                title: localized("Save…"),
                image: NSImage(systemSymbolName: "folder", accessibilityDescription: nil) ?? NSImage(),
                alternateImage: nil
            ) {
                Sharing.save(file)
            }

            return [save] + proposed
        }
    }

    private static func save(_ file: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.lastPathComponent
        panel.allowedContentTypes = [.flappyReplay]

        panel.begin { response in
            guard response == .OK, let destination = panel.url else {
                return
            }

            do {
                try Data(contentsOf: file).write(to: destination, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    // MARK: Choosing a File

    static func chooseReplay(from view: SKView, then open: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.flappyReplay]

        panel.begin { response in
            if response == .OK {
                panel.url.map(open)
            }
        }
    }
    #endif
}

/// Holds on to a file that the app was opened with until the game is ready.
enum ReplayInbox {
    private static var waiting: URL?

    static var open: ((URL) -> Void)? {
        didSet {
            if let open, let url = waiting {
                waiting = nil
                open(url)
            }
        }
    }

    static func receive(_ url: URL) {
        guard url.isFileURL else {
            return
        }

        if let open {
            open(url)
        } else {
            waiting = url
        }
    }
}
#endif
