import AppKit
import Foundation

public enum WorkspaceHelper {
    /// Revela de forma segura el archivo o carpeta en Finder sin ejecutar binarios ni bundles .app
    public static func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public static func copyPathToClipboard(_ path: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(path, forType: .string)
    }
}
