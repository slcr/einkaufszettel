import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Macht aus einem Foto das Bild eines Artikels (`CustomIcon.photo`): das Motiv freigestellt wie die
/// Katalog-Icons, und wo sich nichts freistellen lässt, ein quadratischer Ausschnitt mit runden Ecken
/// in der Größe der Buchstaben-Kachel. Das Ergebnis ist klein, weil es mit jedem Artikel durch
/// iCloud wandert.
nonisolated enum PhotoIcon {
    /// Kantenlänge des fertigen Bildes in Pixeln: die größte Kachel misst 72 Punkt.
    static let side = 216
    /// So viel der Kante füllt ein freigestelltes Motiv, wie bei den Katalog-Icons.
    private static let subjectFill = 0.86
    /// Die Buchstaben-Kachel, siehe `ItemIcon`.
    private static let tileFill = 0.82
    private static let tileCornerFraction = 0.28

    /// Liefert das fertige PNG, oder `nil`, wenn sich die Daten nicht als Bild lesen lassen.
    @concurrent
    static func make(from data: Data) async -> Data? {
        render(data)
    }

    static func render(_ data: Data) -> Data? {
        // Verkleinert und nach EXIF gedreht: mehr braucht weder das Freistellen noch die Kachel.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return render(photo)
    }

    /// Dasselbe für ein schon geladenes Bild (Ausschnitte aus dem Lidl-Prospekt).
    @concurrent
    static func make(from photo: CGImage) async -> Data? {
        render(photo)
    }

    private static func render(_ photo: CGImage) -> Data? {
        let icon = subject(in: photo).flatMap(centered) ?? tile(from: photo)
        return icon.flatMap(png)
    }

    /// Ein Produktfoto, das schon freigestellt ist (Angebote der Märkte): ganz und mittig, ohne Vision.
    static func product(_ image: CGImage) -> Data? {
        centered(image).flatMap(png)
    }

    /// Das Motiv ohne Hintergrund, auf seine Ausdehnung beschnitten. `nil`, wenn es keines gibt
    /// oder das Gerät nicht freistellen kann (der Simulator etwa).
    private static func subject(in photo: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: photo)
        guard (try? handler.perform([request])) != nil,
              let observation = request.results?.first,
              !observation.allInstances.isEmpty,
              let buffer = try? observation.generateMaskedImage(
                  ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: true)
        else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        // Ein Krümel im Bild ist kein Motiv.
        guard min(image.extent.width, image.extent.height) >= Double(min(photo.width, photo.height)) * 0.12
        else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }

    /// Das freigestellte Motiv mittig und ganz sichtbar auf durchsichtigem Grund.
    private static func centered(_ subject: CGImage) -> CGImage? {
        draw { context, bounds in
            let (width, height) = (Double(subject.width), Double(subject.height))
            let scale = Double(side) * subjectFill / max(width, height)
            context.draw(subject, in: CGRect(x: bounds.midX - width * scale / 2, y: bounds.midY - height * scale / 2,
                                             width: width * scale, height: height * scale))
        }
    }

    /// Die Mitte des Fotos als Kachel mit runden Ecken.
    private static func tile(from photo: CGImage) -> CGImage? {
        draw { context, bounds in
            let edge = Double(side) * tileFill
            let frame = CGRect(x: bounds.midX - edge / 2, y: bounds.midY - edge / 2, width: edge, height: edge)
            let radius = edge * tileCornerFraction
            context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.clip()
            let (width, height) = (Double(photo.width), Double(photo.height))
            let scale = edge / min(width, height)
            context.draw(photo, in: CGRect(x: bounds.midX - width * scale / 2, y: bounds.midY - height * scale / 2,
                                           width: width * scale, height: height * scale))
        }
    }

    private static func draw(_ body: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        body(context, CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
