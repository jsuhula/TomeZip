import Cocoa
import CoreGraphics
import ImageIO

let fileManager = FileManager.default
let baseDir = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let resourcesDir = baseDir.appendingPathComponent("Resources")
try? fileManager.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

let targetSize = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(
    data: nil,
    width: targetSize,
    height: targetSize,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Error al crear CGContext\n", stderr)
    exit(1)
}

// 1. Squircle de fondo estilo macOS (824x824 centrado con radio 185)
let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 185.0
let squirclePath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// Sombra exterior
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
context.addPath(squirclePath)
context.setFillColor(CGColor(red: 0.10, green: 0.11, blue: 0.18, alpha: 1.0))
context.fillPath()
context.restoreGState()

// Degradado de fondo oscuro metálico
context.saveGState()
context.addPath(squirclePath)
context.clip()
let bgColors = [
    CGColor(red: 0.18, green: 0.16, blue: 0.30, alpha: 1.0),
    CGColor(red: 0.08, green: 0.09, blue: 0.16, alpha: 1.0)
] as CFArray
if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    context.drawLinearGradient(gradient, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
}

// 2. Función auxiliar para dibujar cada uno de los 3 libros apilados de WinRAR
func drawBook(rect: CGRect, mainColor: CGColor, spineColor: CGColor) {
    let bookPath = CGPath(roundedRect: rect, cornerWidth: 28, cornerHeight: 28, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 14, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
    context.addPath(bookPath)
    context.setFillColor(mainColor)
    context.fillPath()
    context.restoreGState()

    // Páginas blancas/crema a la derecha
    let pagesRect = CGRect(x: rect.maxX - 95, y: rect.minY + 14, width: 78, height: rect.height - 28)
    let pagesPath = CGPath(roundedRect: pagesRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
    context.saveGState()
    context.addPath(pagesPath)
    context.setFillColor(CGColor(red: 0.96, green: 0.95, blue: 0.91, alpha: 0.95))
    context.fillPath()
    context.restoreGState()

    // Lomo izquierdo brillante
    let spineRect = CGRect(x: rect.minX, y: rect.minY, width: 65, height: rect.height)
    let spinePath = CGPath(roundedRect: spineRect, cornerWidth: 24, cornerHeight: 24, transform: nil)
    context.saveGState()
    context.addPath(spinePath)
    context.setFillColor(spineColor)
    context.fillPath()
    context.restoreGState()
}

// Libro inferior (Verde Esmeralda)
drawBook(
    rect: CGRect(x: 210, y: 230, width: 604, height: 155),
    mainColor: CGColor(red: 0.12, green: 0.68, blue: 0.38, alpha: 1.0),
    spineColor: CGColor(red: 0.08, green: 0.52, blue: 0.28, alpha: 1.0)
)

// Libro central (Azul Real)
drawBook(
    rect: CGRect(x: 210, y: 410, width: 604, height: 155),
    mainColor: CGColor(red: 0.16, green: 0.48, blue: 0.92, alpha: 1.0),
    spineColor: CGColor(red: 0.10, green: 0.35, blue: 0.74, alpha: 1.0)
)

// Libro superior (Púrpura/Magenta WinRAR)
drawBook(
    rect: CGRect(x: 210, y: 590, width: 604, height: 155),
    mainColor: CGColor(red: 0.64, green: 0.24, blue: 0.86, alpha: 1.0),
    spineColor: CGColor(red: 0.48, green: 0.15, blue: 0.68, alpha: 1.0)
)

// 3. Correa de compresión central y hebilla dorada
let strapRect = CGRect(x: 452, y: 205, width: 120, height: 565)
let strapPath = CGPath(roundedRect: strapRect, cornerWidth: 22, cornerHeight: 22, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
context.addPath(strapPath)
context.setFillColor(CGColor(red: 0.38, green: 0.23, blue: 0.12, alpha: 1.0))
context.fillPath()
context.restoreGState()

// Hebilla metálica dorada en el centro
let buckleOuter = CGRect(x: 434, y: 425, width: 156, height: 125)
let buckleOuterPath = CGPath(roundedRect: buckleOuter, cornerWidth: 24, cornerHeight: 24, transform: nil)
context.saveGState()
context.addPath(buckleOuterPath)
context.setFillColor(CGColor(red: 0.96, green: 0.78, blue: 0.22, alpha: 1.0))
context.fillPath()

let buckleInner = CGRect(x: 458, y: 449, width: 108, height: 77)
let buckleInnerPath = CGPath(roundedRect: buckleInner, cornerWidth: 12, cornerHeight: 12, transform: nil)
context.addPath(buckleInnerPath)
context.setFillColor(CGColor(red: 0.38, green: 0.23, blue: 0.12, alpha: 1.0))
context.fillPath()
context.restoreGState()

// Borde de cristal sutil del squircle
context.addPath(squirclePath)
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
context.setLineWidth(3.0)
context.strokePath()
context.restoreGState()

guard let masterCGImage = context.makeImage() else {
    fputs("Error al generar CGImage final\n", stderr)
    exit(1)
}

// Guardar Resources/AppIcon.png
let masterPNGURL = resourcesDir.appendingPathComponent("AppIcon.png") as CFURL
if let dest = CGImageDestinationCreateWithURL(masterPNGURL, "public.png" as CFString, 1, nil) {
    CGImageDestinationAddImage(dest, masterCGImage, nil)
    CGImageDestinationFinalize(dest)
}

// Generar AppIcon.iconset
let iconsetDir = baseDir.appendingPathComponent("AppIcon.iconset")
try? fileManager.removeItem(at: iconsetDir)
try? fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    guard let resizeCtx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { continue }
    resizeCtx.interpolationQuality = .high
    resizeCtx.draw(masterCGImage, in: CGRect(x: 0, y: 0, width: px, height: px))
    if let img = resizeCtx.makeImage() {
        let url = iconsetDir.appendingPathComponent(name) as CFURL
        if let d = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(d, img, nil)
            CGImageDestinationFinalize(d)
        }
    }
}

print("Iconset y Resources/AppIcon.png generados con éxito.")
