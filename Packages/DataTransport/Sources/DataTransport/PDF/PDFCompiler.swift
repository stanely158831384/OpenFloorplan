import AppCore
import Foundation

#if canImport(UIKit)
import UIKit
#endif

public struct PDFCompiler: PDFCompiling {
    public init() {}

    public func compile(
        draft: LeadDraft,
        schema: UnifiedLeadSchema,
        floorPlanImageURL: URL? = nil,
        roomTypePlanImageURL: URL? = nil,
        destination: URL? = nil
    ) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID).pdf")

        #if canImport(UIKit)
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(bounds: bounds, format: format)

        try renderer.writePDF(to: targetURL) { context in
            // Page 1: lead summary (text-only overview)
            drawSummaryPage(context: context, draft: draft, schema: schema)
            // Page 2: floor plan (prefer pre-rendered PNG to keep ZIP/PDF visuals identical)
            drawFloorPlanPageIfPossible(context: context, draft: draft, schema: schema, floorPlanImageURL: floorPlanImageURL)
            drawRoomTypePlanPageIfPossible(context: context, roomTypePlanImageURL: roomTypePlanImageURL)

            // Optional pages: one page per captured photo.
            if let photos = draft.scanResult?.photoAttachments, !photos.isEmpty {
                for (index, photo) in photos.enumerated() {
                    guard let image = UIImage(contentsOfFile: photo.fileURL.path) else { continue }
                    context.beginPage()

                    let pageTitle = "Photo \(index + 1): \(photo.label)"
                    (pageTitle as NSString).draw(
                        at: CGPoint(x: 32, y: 32),
                        withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)]
                    )
                    if !photo.description.isEmpty {
                        ("Description: \(photo.description)" as NSString).draw(
                            in: CGRect(x: 32, y: 58, width: 530, height: 20),
                            withAttributes: [.font: UIFont.systemFont(ofSize: 12)]
                        )
                    }

                    let insetRect = CGRect(x: 32, y: 80, width: 531, height: 700)
                    let fitted = fitRect(for: image.size, in: insetRect)
                    image.draw(in: fitted)

                    let watermark = "Name: \(photo.label)"
                    let watermarkAttributes: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: 16),
                        .foregroundColor: UIColor.white
                    ]
                    let watermarkSize = (watermark as NSString).size(withAttributes: watermarkAttributes)
                    let watermarkPadding: CGFloat = 10
                    let watermarkRect = CGRect(
                        x: fitted.minX + 12,
                        y: fitted.maxY - watermarkSize.height - (watermarkPadding * 2) - 12,
                        width: watermarkSize.width + watermarkPadding * 2,
                        height: watermarkSize.height + watermarkPadding * 2
                    )
                    UIColor.black.withAlphaComponent(0.55).setFill()
                    UIBezierPath(roundedRect: watermarkRect, cornerRadius: 8).fill()
                    (watermark as NSString).draw(
                        at: CGPoint(x: watermarkRect.minX + watermarkPadding, y: watermarkRect.minY + watermarkPadding),
                        withAttributes: watermarkAttributes
                    )
                }
            }
        }
        #else
        let data = try JSONEncoder().encode(schema)
        try data.write(to: targetURL)
        #endif

        return targetURL
    }

    #if canImport(UIKit)
    private func drawSummaryPage(context: UIGraphicsPDFRendererContext, draft: LeadDraft, schema: UnifiedLeadSchema) {
        context.beginPage()
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 24)]
        let bodyAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12)]
        let headingAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 14)]

        ("Reno-Scanner Pro Lead Brief" as NSString).draw(at: CGPoint(x: 32, y: 40), withAttributes: titleAttributes)
        UIColor(white: 0.96, alpha: 1).setFill()
        UIBezierPath(roundedRect: CGRect(x: 28, y: 78, width: 539, height: 250), cornerRadius: 10).fill()

        let lines = summaryLines(draft: draft, schema: schema)
        var y: CGFloat = 92
        for line in lines {
            (line as NSString).draw(in: CGRect(x: 40, y: y, width: 510, height: 20), withAttributes: bodyAttributes)
            y += 20
        }

        ("Scope Summary" as NSString).draw(at: CGPoint(x: 32, y: 348), withAttributes: headingAttributes)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        let summaryAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12),
            .paragraphStyle: paragraphStyle
        ]
        let normalizedSummary = schema.scopeSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Scope summary pending" : schema.scopeSummary
        (normalizedSummary as NSString).draw(in: CGRect(x: 32, y: 372, width: 530, height: 430), withAttributes: summaryAttributes)
    }

    private func summaryLines(draft: LeadDraft, schema: UnifiedLeadSchema) -> [String] {
        var lines = [
            "Project ID: \(schema.projectID)",
            "Client: \(schema.client.name)",
            "Phone: \(schema.client.phone)",
            "Address: \(schema.client.address)",
            "Category: \(schema.context.category.rawValue)",
            "Budget: \(schema.context.budgetRange.rawValue)",
            "Timeline: \(schema.context.timeline.rawValue)",
            "Measurement Source: \(schema.geometry.source.rawValue)",
            "Estimated Sq Ft: \(Int(schema.geometry.squareFeet))"
        ]
        let metadata = draft.scanResult?.metadata ?? [:]
        if let zone = metadata["zone_name"], !zone.isEmpty { lines.append("Zone: \(zone)") }
        if let floor = metadata["floor_label"], !floor.isEmpty { lines.append("Floor: \(floor)") }
        if let note = metadata["area_note"], !note.isEmpty { lines.append("Area Note: \(note)") }
        if let workflow = metadata["camera_floorplan_workflow"], !workflow.isEmpty {
            lines.append("Camera Workflow: \(workflow)")
        }
        if let quality = metadata["camera_floorplan_quality"], !quality.isEmpty {
            lines.append("Camera Quality: \(quality)")
        }
        if let downgraded = metadata["camera_floorplan_downgraded"], downgraded == "true" {
            lines.append("Camera Mode: Auto-downgraded (single 360 photo)")
        }
        if let photoCount = metadata["photo_count"], !photoCount.isEmpty {
            lines.append("Captured Photos: \(photoCount)")
        }
        return lines
    }

    private func drawFloorPlanPageIfPossible(
        context: UIGraphicsPDFRendererContext,
        draft: LeadDraft,
        schema: UnifiedLeadSchema,
        floorPlanImageURL: URL?
    ) {
        // Fast path: use floorplan PNG generated by LeadPackageBuilder.
        // This avoids drift between PDF rendering and exported assets.
        if let floorPlanImageURL,
           let floorPlanImage = UIImage(contentsOfFile: floorPlanImageURL.path) {
            context.beginPage()
            ("Floor Plan" as NSString).draw(
                at: CGPoint(x: 32, y: 32),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)]
            )
            let drawRect = CGRect(x: 32, y: 80, width: 531, height: 690)
            UIColor(white: 0.98, alpha: 1).setFill()
            UIBezierPath(roundedRect: drawRect, cornerRadius: 10).fill()
            let fitted = fitRect(for: floorPlanImage.size, in: drawRect.insetBy(dx: 6, dy: 6))
            floorPlanImage.draw(in: fitted)
            return
        }
        // Fallback path: reconstruct floorplan directly from scan metadata.
        let metadata = draft.scanResult?.metadata ?? [:]
        let wallSegments = makeWallSegments(from: metadata, schema: schema)
        let doorSegments = extractLinearSegments(from: metadata, prefixRoot: "door_segment")
        let windowSegments = extractLinearSegments(from: metadata, prefixRoot: "window_segment")
        let openingSegments = extractLinearSegments(from: metadata, prefixRoot: "opening_segment")
        let objectRects = extractObjectRects(from: metadata)

        context.beginPage()
        ("Floor Plan" as NSString).draw(
            at: CGPoint(x: 32, y: 32),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)]
        )

        let drawRect = CGRect(x: 32, y: 80, width: 531, height: 690)
        UIColor(white: 0.98, alpha: 1).setFill()
        UIBezierPath(roundedRect: drawRect, cornerRadius: 10).fill()

        let rawObjectSegments: [LinearSegment] = objectRects.flatMap { rect -> [LinearSegment] in
            let corners = rect.corners
            guard corners.count == 4 else { return [] }
            return [
                .init(x1: corners[0].x, y1: corners[0].y, x2: corners[1].x, y2: corners[1].y),
                .init(x1: corners[1].x, y1: corners[1].y, x2: corners[2].x, y2: corners[2].y),
                .init(x1: corners[2].x, y1: corners[2].y, x2: corners[3].x, y2: corners[3].y),
                .init(x1: corners[3].x, y1: corners[3].y, x2: corners[0].x, y2: corners[0].y)
            ]
        }
        let all = wallSegments + doorSegments + windowSegments + openingSegments + rawObjectSegments
        guard !all.isEmpty else { return }
        let xs = all.flatMap { [$0.x1, $0.x2] }
        let ys = all.flatMap { [$0.y1, $0.y2] }
        let minX = xs.min() ?? -1, maxX = xs.max() ?? 1
        let minY = ys.min() ?? -1, maxY = ys.max() ?? 1
        let width = max(0.1, maxX - minX)
        let height = max(0.1, maxY - minY)
        let roomArea = width * height
        let filteredObjectRects = filteredRenderableObjectRects(objectRects, roomArea: roomArea)
        let padding: CGFloat = 28
        let scale = min((drawRect.width - padding * 2) / width, (drawRect.height - padding * 2) / height)
        let mapX: (Double) -> CGFloat = { drawRect.minX + padding + CGFloat(($0 - minX)) * scale }
        let mapY: (Double) -> CGFloat = { drawRect.maxY - padding - CGFloat(($0 - minY)) * scale }

        guard let cg = UIGraphicsGetCurrentContext() else { return }
        cg.setLineCap(.round)

        cg.setStrokeColor(UIColor.black.cgColor)
        cg.setLineWidth(4)
        drawSegments(wallSegments, cg: cg, mapX: mapX, mapY: mapY)
        let lengthGreen = UIColor(red: 31 / 255, green: 94 / 255, blue: 59 / 255, alpha: 1)
        for s in wallSegments {
            let mx = (s.x1 + s.x2) * 0.5
            let my = (s.y1 + s.y2) * 0.5
            let dx = s.x2 - s.x1
            let dy = s.y2 - s.y1
            let length = sqrt(dx * dx + dy * dy)
            let label = String(format: "%.2f m", length)
            let adjusted = bestWallLabelAnchor(center: (mx, my), dx: dx, dy: dy, objectRects: filteredObjectRects)
            let point = CGPoint(x: mapX(adjusted.0), y: mapY(adjusted.1))
            let rect = CGRect(x: point.x - 26, y: point.y - 8, width: 52, height: 14)
            (label as NSString).draw(
                in: rect,
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8),
                    .foregroundColor: UIColor.white,
                    .strokeColor: UIColor.white,
                    .strokeWidth: -2.4,
                    .paragraphStyle: centeredParagraph()
                ]
            )
            (label as NSString).draw(
                in: rect,
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8),
                    .foregroundColor: lengthGreen,
                    .paragraphStyle: centeredParagraph()
                ]
            )
        }

        cg.setStrokeColor(UIColor.systemRed.cgColor)
        cg.setLineWidth(2.5)
        drawSegments(doorSegments, cg: cg, mapX: mapX, mapY: mapY)
        for s in doorSegments {
            let start = CGPoint(x: mapX(s.x1), y: mapY(s.y1))
            let end = CGPoint(x: mapX(s.x2), y: mapY(s.y2))
            let r = hypot(end.x - start.x, end.y - start.y)
            cg.addArc(tangent1End: start, tangent2End: end, radius: max(10, r))
            cg.strokePath()
        }

        cg.setStrokeColor(UIColor.systemBlue.cgColor)
        cg.setLineWidth(2.5)
        drawSegments(windowSegments, cg: cg, mapX: mapX, mapY: mapY)

        cg.setStrokeColor(UIColor.gray.cgColor)
        cg.setLineWidth(2)
        cg.setLineDash(phase: 0, lengths: [6, 4])
        drawSegments(openingSegments, cg: cg, mapX: mapX, mapY: mapY)
        cg.setLineDash(phase: 0, lengths: [])

        let objectStroke = UIColor(red: 63 / 255, green: 117 / 255, blue: 179 / 255, alpha: 1)
        let objectFill = UIColor(red: 198 / 255, green: 226 / 255, blue: 255 / 255, alpha: 0.32)
        cg.setStrokeColor(objectStroke.cgColor)
        cg.setFillColor(objectFill.cgColor)
        cg.setLineWidth(1.3)
        for rect in filteredObjectRects {
            let corners = rect.corners
            guard corners.count == 4 else { continue }
            cg.beginPath()
            cg.move(to: CGPoint(x: mapX(corners[0].x), y: mapY(corners[0].y)))
            for point in corners.dropFirst() {
                cg.addLine(to: CGPoint(x: mapX(point.x), y: mapY(point.y)))
            }
            cg.closePath()
            cg.drawPath(using: .fillStroke)

            let labelPoint = CGPoint(x: mapX(rect.cx), y: mapY(rect.cy))
            let labelRect1 = CGRect(x: labelPoint.x - 46, y: labelPoint.y - 6, width: 92, height: 12)
            (rect.label as NSString).draw(
                in: labelRect1,
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8.5),
                    .foregroundColor: UIColor.white,
                    .strokeColor: UIColor.white,
                    .strokeWidth: -2.8,
                    .paragraphStyle: centeredParagraph()
                ]
            )
            (rect.label as NSString).draw(
                in: labelRect1,
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8.5),
                    .foregroundColor: UIColor(red: 22 / 255, green: 63 / 255, blue: 116 / 255, alpha: 1),
                    .paragraphStyle: centeredParagraph()
                ]
            )
        }

        let legend = "Walls(black) Doors(red) Windows(blue) Openings(gray dash) Objects(blue fill)"
        (legend as NSString).draw(
            in: CGRect(x: 32, y: 785, width: 530, height: 20),
            withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.darkGray]
        )
        let dims = "Length \(String(format: "%.2f", width)) m | Width \(String(format: "%.2f", height)) m"
        (dims as NSString).draw(
            in: CGRect(x: 32, y: 804, width: 530, height: 18),
            withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: lengthGreen]
        )
        let zone = metadata["zone_name"] ?? "Unspecified Zone"
        let floor = metadata["floor_label"] ?? "Unspecified Floor"
        let note = metadata["area_note"] ?? ""
        let subtitle = note.isEmpty ? "\(zone) | \(floor)" : "\(zone) | \(floor) | \(note)"
        (subtitle as NSString).draw(
            in: CGRect(x: 32, y: 760, width: 530, height: 20),
            withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.darkGray]
        )
    }

    private func drawRoomTypePlanPageIfPossible(context: UIGraphicsPDFRendererContext, roomTypePlanImageURL: URL?) {
        guard let roomTypePlanImageURL,
              let image = UIImage(contentsOfFile: roomTypePlanImageURL.path) else { return }
        context.beginPage()
        ("Room Type Plan" as NSString).draw(
            at: CGPoint(x: 32, y: 32),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)]
        )
        let drawRect = CGRect(x: 32, y: 80, width: 531, height: 690)
        UIColor(white: 0.98, alpha: 1).setFill()
        UIBezierPath(roundedRect: drawRect, cornerRadius: 10).fill()
        let fitted = fitRect(for: image.size, in: drawRect.insetBy(dx: 6, dy: 6))
        image.draw(in: fitted)
    }

    private func drawSegments(_ segments: [LinearSegment], cg: CGContext, mapX: (Double) -> CGFloat, mapY: (Double) -> CGFloat) {
        for s in segments {
            cg.move(to: CGPoint(x: mapX(s.x1), y: mapY(s.y1)))
            cg.addLine(to: CGPoint(x: mapX(s.x2), y: mapY(s.y2)))
            cg.strokePath()
        }
    }

    private func extractLinearSegments(from metadata: [String: String], prefixRoot: String) -> [LinearSegment] {
        guard let countRaw = metadata["\(prefixRoot)_count"], let count = Int(countRaw), count > 0 else {
            return []
        }
        var segments: [LinearSegment] = []
        segments.reserveCapacity(count)
        for index in 0..<count {
            let prefix = "\(prefixRoot)_\(index)_"
            guard
                let x1Raw = metadata["\(prefix)x1"], let x1 = Double(x1Raw),
                let y1Raw = metadata["\(prefix)y1"], let y1 = Double(y1Raw),
                let x2Raw = metadata["\(prefix)x2"], let x2 = Double(x2Raw),
                let y2Raw = metadata["\(prefix)y2"], let y2 = Double(y2Raw)
            else { continue }
            segments.append(.init(x1: x1, y1: y1, x2: x2, y2: y2))
        }
        return segments
    }

    private func makeWallSegments(from metadata: [String: String], schema: UnifiedLeadSchema) -> [LinearSegment] {
        let source = extractLinearSegments(from: metadata, prefixRoot: "wall_segment")
        if !source.isEmpty { return source }

        // Safety fallback for demos: if no wall segments exist, render an estimated square boundary.
        let sideMeters = sqrt(max(schema.geometry.squareFeet, 25) * 0.092903)
        let h = sideMeters / 2
        return [
            .init(x1: -h, y1: -h, x2: h, y2: -h),
            .init(x1: h, y1: -h, x2: h, y2: h),
            .init(x1: h, y1: h, x2: -h, y2: h),
            .init(x1: -h, y1: h, x2: -h, y2: -h)
        ]
    }

    private func bestWallLabelAnchor(center: (Double, Double), dx: Double, dy: Double, objectRects: [ObjectRect2D]) -> (Double, Double) {
        let length = max(0.0001, sqrt(dx * dx + dy * dy))
        let nx = -dy / length
        let ny = dx / length
        // Try center first, then progressively offset to avoid covering object labels.
        let offsets: [Double] = [0, 0.18, -0.18, 0.30, -0.30, 0.45, -0.45]
        for offset in offsets {
            let x = center.0 + nx * offset
            let y = center.1 + ny * offset
            if !intersectsAnyObjectLabelPoint(x: x, y: y, objectRects: objectRects) {
                return (x, y)
            }
        }
        return center
    }

    private func intersectsAnyObjectLabelPoint(x: Double, y: Double, objectRects: [ObjectRect2D]) -> Bool {
        for rect in objectRects {
            let corners = rect.corners
            let xs = corners.map { $0.x }
            let ys = corners.map { $0.y }
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
            let padding = 0.22
            if x >= minX - padding, x <= maxX + padding, y >= minY - padding, y <= maxY + padding {
                return true
            }
        }
        return false
    }

    private func extractObjectRects(from metadata: [String: String]) -> [ObjectRect2D] {
        guard let countRaw = metadata["object_rect_count"], let count = Int(countRaw), count > 0 else {
            return []
        }
        var rects: [ObjectRect2D] = []
        rects.reserveCapacity(count)
        for index in 0..<count {
            let prefix = "object_rect_\(index)_"
            guard
                let cxRaw = metadata["\(prefix)cx"], let cx = Double(cxRaw),
                let cyRaw = metadata["\(prefix)cy"], let cy = Double(cyRaw),
                let wRaw = metadata["\(prefix)w"], let w = Double(wRaw),
                let dRaw = metadata["\(prefix)d"], let d = Double(dRaw),
                let rotRaw = metadata["\(prefix)rot"], let rot = Double(rotRaw)
            else { continue }
            let rawLabel = metadata["\(prefix)label"] ?? "Object"
            let label = normalizedFloorPlanObjectLabel(rawLabel)
            rects.append(.init(cx: cx, cy: cy, w: w, d: d, rot: rot, label: label))
        }
        return rects
    }

    private func filteredRenderableObjectRects(_ rects: [ObjectRect2D], roomArea: Double) -> [ObjectRect2D] {
        guard !rects.isEmpty else { return [] }
        let maxObjectArea = max(0.2, roomArea * 0.35)
        let minObjectArea = 0.03
        let safeRects = rects.filter { rect in
            guard
                rect.cx.isFinite, rect.cy.isFinite,
                rect.w.isFinite, rect.d.isFinite,
                rect.rot.isFinite
            else { return false }
            let area = rect.w * rect.d
            guard area >= minObjectArea, area <= maxObjectArea else { return false }
            guard rect.w > 0.05, rect.d > 0.05, rect.w < 50, rect.d < 50 else { return false }
            return true
        }

        var seen = Set<String>()
        var dedup: [ObjectRect2D] = []
        dedup.reserveCapacity(safeRects.count)
        for rect in safeRects {
            let key = "\(rect.label)|\(round(rect.cx * 1000) / 1000),\(round(rect.cy * 1000) / 1000),\(round(rect.w * 1000) / 1000),\(round(rect.d * 1000) / 1000),\(round(rect.rot * 1000) / 1000)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            dedup.append(rect)
        }

        var accepted: [ObjectRect2D] = []
        for rect in dedup {
            let bounds = rect.bounds
            let duplicate = accepted.contains { existing in
                let overlap = bounds.overlapRatio(with: existing.bounds)
                return overlap > 0.82 && rect.label == existing.label
            }
            if !duplicate { accepted.append(rect) }
            if accepted.count >= 36 { break }
        }
        return accepted
    }

    private func normalizedFloorPlanObjectLabel(_ raw: String) -> String {
        // Normalize scanner/vendor labels into stable display names.
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Object" }
        let key = trimmed
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        if key.contains("door") { return "Door" }
        if key.contains("window") { return "Window" }
        if key.contains("wall") { return "Wall" }
        if key.contains("floor") { return "Floor" }
        if key.contains("cabinet") || key.contains("vanity") { return "Cabinet" }
        if key.contains("bathtub") || key.contains("tub") { return "Bathtub" }
        if key.contains("toilet") { return "Toilet" }
        if key.contains("sink") { return "Sink" }
        if key.contains("sofa") || key.contains("couch") { return "Sofa" }
        if key.contains("table") || key.contains("desk") { return "Table" }
        if key.contains("chair") { return "Chair" }
        if key.contains("bed") { return "Bed" }
        if key.contains("storage") || key.contains("closet") || key.contains("wardrobe") { return "Storage" }
        if key.contains("tv") || key.contains("television") { return "Television" }
        if key.contains("appliance") || key.contains("fridge") || key.contains("refrigerator") { return "Appliance" }
        if key.contains("counter") || key.contains("countertop") { return "Countertop" }
        if key.contains("island") { return "Kitchen Island" }
        if key.contains("stairs") || key.contains("stair") { return "Stairs" }
        if key.contains("column") || key.contains("pillar") { return "Column" }

        return trimmed
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    private func centeredParagraph() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return style
    }

    private func fitRect(for imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let widthRatio = bounds.width / imageSize.width
        let heightRatio = bounds.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        let drawSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(
            x: bounds.minX + (bounds.width - drawSize.width) / 2,
            y: bounds.minY + (bounds.height - drawSize.height) / 2
        )
        return CGRect(origin: origin, size: drawSize)
    }
    #endif
}

#if canImport(UIKit)
private struct LinearSegment {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double
}

private struct ObjectRect2D {
    let cx: Double
    let cy: Double
    let w: Double
    let d: Double
    let rot: Double
    let label: String

    var corners: [(x: Double, y: Double)] {
        let hw = w / 2
        let hd = d / 2
        let local = [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
        let c = cos(rot)
        let s = sin(rot)
        return local.map { point in
            let x = point.0 * c - point.1 * s + cx
            let y = point.0 * s + point.1 * c + cy
            return (x, y)
        }
    }

    var bounds: RectBounds {
        let xs = corners.map { $0.x }
        let ys = corners.map { $0.y }
        return .init(minX: xs.min() ?? cx, minY: ys.min() ?? cy, maxX: xs.max() ?? cx, maxY: ys.max() ?? cy)
    }
}

private struct RectBounds {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    func overlapRatio(with other: RectBounds) -> Double {
        let xOverlap = max(0, min(maxX, other.maxX) - max(minX, other.minX))
        let yOverlap = max(0, min(maxY, other.maxY) - max(minY, other.minY))
        let intersection = xOverlap * yOverlap
        let areaA = max(0.0001, (maxX - minX) * (maxY - minY))
        let areaB = max(0.0001, (other.maxX - other.minX) * (other.maxY - other.minY))
        return intersection / min(areaA, areaB)
    }
}
#endif
