import AppCore
import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#endif

public struct LeadPackageBuilder: Sendable {
    private let compiler: PDFCompiling

    public init(compiler: PDFCompiling) {
        self.compiler = compiler
    }

    public func buildPackage(from draft: LeadDraft) throws -> LeadPackage {
        let schema = UnifiedLeadSchema(from: draft)
        let scanResult = draft.scanResult
        let isPhotoMode = scanResult?.source == .photoCapture
        let hasCameraFloorplanGeometry = hasFloorplanGeometryMetadata(scanResult?.metadata ?? [:])
        let canGenerateFloorplanArtifacts = !isPhotoMode || hasCameraFloorplanGeometry

        let floorPlanImageURL = canGenerateFloorplanArtifacts
            ? try compileFloorPlanPNG(from: draft, schema: schema, destination: nil)
            : nil
        let roomTypePlanImageURL = canGenerateFloorplanArtifacts
            ? try compileRoomTypePlanPNG(from: draft, schema: schema, destination: nil)
            : nil
        let pdfURL = try compiler.compile(
            draft: draft,
            schema: schema,
            floorPlanImageURL: floorPlanImageURL,
            roomTypePlanImageURL: roomTypePlanImageURL,
            destination: nil
        )
        let dxfURL = canGenerateFloorplanArtifacts ? try compileDXF(from: draft, schema: schema, destination: nil) : nil
        let objURL = isPhotoMode ? nil : try compileOBJ(schema: schema, destination: nil)
        let ifcURL = isPhotoMode ? nil : try compileIFC(schema: schema, destination: nil)
        let floorPlanSummaryURL = canGenerateFloorplanArtifacts
            ? try compileFloorPlanSummaryJSON(from: draft, schema: schema, destination: nil)
            : nil
        let sourceModelURL = isPhotoMode ? nil : try stagedSourceModelIfAvailable(from: draft.scanResult, projectID: schema.projectID)
        let e57URL = isPhotoMode ? nil : try stagedE57IfAvailable(from: draft.scanResult, projectID: schema.projectID)
        let photoAttachmentURLs = try stagedPhotoAttachmentsIfAvailable(from: draft.scanResult, projectID: schema.projectID)
        return LeadPackage(
            schema: schema,
            pdfURL: pdfURL,
            dxfURL: dxfURL,
            objURL: objURL,
            ifcURL: ifcURL,
            e57URL: e57URL,
            sourceModelURL: sourceModelURL,
            videoAttachmentURL: draft.scanResult?.videoFileURL,
            photoAttachmentURLs: photoAttachmentURLs,
            floorPlanImageURL: floorPlanImageURL,
            roomTypePlanImageURL: roomTypePlanImageURL,
            floorPlanSummaryURL: floorPlanSummaryURL
        )
    }

    private func compileRoomTypePlanPNG(from draft: LeadDraft, schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID)-roomtype-plan.png")
        #if canImport(UIKit)
        let geometry = makeFloorPlanGeometry(from: draft, schema: schema)
        let wallSegments = sanitizeAndDeduplicateSegments(geometry.segments)
        let doorSegments = sanitizeAndDeduplicateSegments(extractDoorSegments(from: draft.scanResult?.metadata ?? [:]))
        let windowSegments = sanitizeAndDeduplicateSegments(extractWindowSegments(from: draft.scanResult?.metadata ?? [:]))
        guard !wallSegments.isEmpty else {
            try Data().write(to: targetURL, options: .atomic)
            return targetURL
        }
        let size = CGSize(width: 2200, height: 2200)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor(red: 0.984, green: 0.98, blue: 0.969, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            let minX = geometry.minX, maxX = geometry.maxX
            let minY = geometry.minY, maxY = geometry.maxY
            let width = max(0.1, maxX - minX), height = max(0.1, maxY - minY)
            let padding: CGFloat = 180
            let scale = min((size.width - padding * 2) / width, (size.height - padding * 2) / height)
            let mapX: (Double) -> CGFloat = { padding + CGFloat(($0 - minX)) * scale }
            let mapY: (Double) -> CGFloat = { size.height - (padding + CGFloat(($0 - minY)) * scale) }
            guard let cg = UIGraphicsGetCurrentContext() else { return }
            cg.setLineCap(.round)
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineWidth(10)
            drawSegments(wallSegments, cg: cg, mapX: mapX, mapY: mapY)

            // Draw door geometry in the room-type plan so installers can see entry positions.
            cg.setStrokeColor(UIColor.systemRed.cgColor)
            cg.setLineWidth(7)
            drawSegments(doorSegments, cg: cg, mapX: mapX, mapY: mapY)
            for segment in doorSegments {
                let start = CGPoint(x: mapX(segment.x1), y: mapY(segment.y1))
                let end = CGPoint(x: mapX(segment.x2), y: mapY(segment.y2))
                let radius = hypot(end.x - start.x, end.y - start.y)
                cg.addArc(tangent1End: start, tangent2End: end, radius: max(24, radius))
                cg.strokePath()
            }

            cg.setStrokeColor(UIColor.systemBlue.cgColor)
            cg.setLineWidth(7)
            drawSegments(windowSegments, cg: cg, mapX: mapX, mapY: mapY)

            let lengthGreen = UIColor(red: 31 / 255, green: 94 / 255, blue: 59 / 255, alpha: 1)
            for s in wallSegments {
                let mx = (s.x1 + s.x2) * 0.5
                let my = (s.y1 + s.y2) * 0.5
                let dx = s.x2 - s.x1
                let dy = s.y2 - s.y1
                let length = sqrt(dx * dx + dy * dy)
                let label = String(format: "%.2f m", length)
                let point = CGPoint(x: mapX(mx), y: mapY(my))
                let rect = CGRect(x: point.x - 90, y: point.y - 18, width: 180, height: 36)
                (label as NSString).draw(
                    in: rect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: UIColor.white,
                        .strokeColor: UIColor.white,
                        .strokeWidth: -3.2,
                        .paragraphStyle: centeredParagraph()
                    ]
                )
                (label as NSString).draw(
                    in: rect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: lengthGreen,
                        .paragraphStyle: centeredParagraph()
                    ]
                )
            }

            let roomType = inferRoomType(from: draft.scanResult?.metadata ?? [:])
            let roomCenterWorldX = (minX + maxX) / 2
            let roomCenterWorldY = (minY + maxY) / 2
            let center = CGPoint(x: mapX(roomCenterWorldX), y: mapY(roomCenterWorldY))
            let labelRect = CGRect(x: center.x - 520, y: center.y - 80, width: 1040, height: 160)
            (roomType as NSString).draw(
                in: labelRect,
                withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 110),
                    .foregroundColor: UIColor.white,
                    .strokeColor: UIColor.white,
                    .strokeWidth: -6,
                    .paragraphStyle: centeredParagraph()
                ]
            )
            (roomType as NSString).draw(
                in: labelRect,
                withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 110),
                    .foregroundColor: UIColor(red: 25 / 255, green: 74 / 255, blue: 46 / 255, alpha: 1),
                    .paragraphStyle: centeredParagraph()
                ]
            )
        }
        guard let data = image.pngData() else {
            throw NSError(domain: "LeadPackageBuilder", code: 8, userInfo: [NSLocalizedDescriptionKey: "Failed to encode room-type PNG"])
        }
        try data.write(to: targetURL, options: .atomic)
        return targetURL
        #else
        try Data().write(to: targetURL, options: Data.WritingOptions.atomic)
        return targetURL
        #endif
    }

    private func compileFloorPlanPNG(from draft: LeadDraft, schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID)-floorplan.png")
        #if canImport(UIKit)
        let geometry = makeFloorPlanGeometry(from: draft, schema: schema)
        let wallSegments = sanitizeAndDeduplicateSegments(geometry.segments)
        let doorSegments = sanitizeAndDeduplicateSegments(extractDoorSegments(from: draft.scanResult?.metadata ?? [:]))
        let windowSegments = sanitizeAndDeduplicateSegments(extractWindowSegments(from: draft.scanResult?.metadata ?? [:]))
        let openingSegments = sanitizeAndDeduplicateSegments(extractOpeningSegments(from: draft.scanResult?.metadata ?? [:]))
        let rawObjectRects = sanitizeObjectRects(extractObjectRects(from: draft.scanResult?.metadata ?? [:]))
        let objectRects = filteredRenderableObjectRects(rawObjectRects, geometry: geometry)
        let all = wallSegments + doorSegments + windowSegments + openingSegments
        guard !all.isEmpty else {
            try Data().write(to: targetURL, options: .atomic)
            return targetURL
        }
        let size = CGSize(width: 2200, height: 2200)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor(red: 0.984, green: 0.98, blue: 0.969, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            let minX = geometry.minX, maxX = geometry.maxX
            let minY = geometry.minY, maxY = geometry.maxY
            let width = max(0.1, maxX - minX), height = max(0.1, maxY - minY)
            let padding: CGFloat = 180
            let scale = min((size.width - padding * 2) / width, (size.height - padding * 2) / height)
            let mapX: (Double) -> CGFloat = { padding + CGFloat(($0 - minX)) * scale }
            let mapY: (Double) -> CGFloat = { size.height - (padding + CGFloat(($0 - minY)) * scale) }
            guard let cg = UIGraphicsGetCurrentContext() else { return }
            cg.setLineCap(.round)

            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineWidth(10)
            drawSegments(wallSegments, cg: cg, mapX: mapX, mapY: mapY)

            let objectStroke = UIColor(red: 63 / 255, green: 117 / 255, blue: 179 / 255, alpha: 1)
            let objectFill = UIColor(red: 198 / 255, green: 226 / 255, blue: 255 / 255, alpha: 0.32)
            cg.setStrokeColor(objectStroke.cgColor)
            cg.setFillColor(objectFill.cgColor)
            cg.setLineWidth(2)
            for rect in objectRects {
                let corners = rect.corners
                guard corners.count == 4 else { continue }
                cg.beginPath()
                cg.move(to: CGPoint(x: mapX(corners[0].0), y: mapY(corners[0].1)))
                for point in corners.dropFirst() {
                    cg.addLine(to: CGPoint(x: mapX(point.0), y: mapY(point.1)))
                }
                cg.closePath()
                cg.drawPath(using: .fillStroke)

                let labelPoint = CGPoint(x: mapX(rect.cx), y: mapY(rect.cy))
                let labelRect = CGRect(x: labelPoint.x - 120, y: labelPoint.y - 16, width: 240, height: 32)
                (rect.label as NSString).draw(
                    in: labelRect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: UIColor.white,
                        .strokeColor: UIColor.white,
                        .strokeWidth: -3.2,
                        .paragraphStyle: centeredParagraph()
                    ]
                )
                (rect.label as NSString).draw(
                    in: labelRect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: UIColor(red: 22 / 255, green: 63 / 255, blue: 116 / 255, alpha: 1),
                        .paragraphStyle: centeredParagraph()
                    ]
                )
            }

            cg.setStrokeColor(UIColor.systemRed.cgColor)
            cg.setLineWidth(7)
            drawSegments(doorSegments, cg: cg, mapX: mapX, mapY: mapY)

            cg.setStrokeColor(UIColor.systemBlue.cgColor)
            cg.setLineWidth(7)
            drawSegments(windowSegments, cg: cg, mapX: mapX, mapY: mapY)

            cg.setStrokeColor(UIColor.gray.cgColor)
            cg.setLineWidth(5)
            cg.setLineDash(phase: 0, lengths: [12, 8])
            drawSegments(openingSegments, cg: cg, mapX: mapX, mapY: mapY)
            cg.setLineDash(phase: 0, lengths: [])

            let lengthGreen = UIColor(red: 31 / 255, green: 94 / 255, blue: 59 / 255, alpha: 1)
            for s in wallSegments {
                let mx = (s.x1 + s.x2) * 0.5
                let my = (s.y1 + s.y2) * 0.5
                let dx = s.x2 - s.x1
                let dy = s.y2 - s.y1
                let length = sqrt(dx * dx + dy * dy)
                let adjusted = bestWallLabelAnchor(center: (mx, my), dx: dx, dy: dy, objectRects: objectRects)
                let point = CGPoint(x: mapX(adjusted.0), y: mapY(adjusted.1))
                let label = String(format: "%.2f m", length)
                let rect = CGRect(x: point.x - 90, y: point.y - 18, width: 180, height: 36)
                (label as NSString).draw(
                    in: rect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: UIColor.white,
                        .strokeColor: UIColor.white,
                        .strokeWidth: -3.2,
                        .paragraphStyle: centeredParagraph()
                    ]
                )
                (label as NSString).draw(
                    in: rect,
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20),
                        .foregroundColor: lengthGreen,
                        .paragraphStyle: centeredParagraph()
                    ]
                )
            }
        }
        guard let data = image.pngData() else {
            throw NSError(domain: "LeadPackageBuilder", code: 7, userInfo: [NSLocalizedDescriptionKey: "Failed to encode floorplan PNG"])
        }
        try data.write(to: targetURL, options: .atomic)
        return targetURL
        #else
            try Data().write(to: targetURL, options: Data.WritingOptions.atomic)
            return targetURL
        #endif
    }

    private func stagedSourceModelIfAvailable(from scanResult: ScanResult?, projectID: String) throws -> URL? {
        guard let source = scanResult?.lidarModelURL else { return nil }
        guard FileManager.default.fileExists(atPath: source.path) else { return nil }
        let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension.lowercased()
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(projectID)-source.\(ext)")
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private func compileOBJ(schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID).obj")

        // Demo-friendly mesh: one closed box from estimated floor area.
        let sideMeters = sqrt(max(schema.geometry.squareFeet, 25) * 0.092903)
        let heightMeters = max(2.4, sideMeters * 0.35)
        let h = sideMeters / 2
        let p = format(h)
        let n = format(-h)
        let z = format(heightMeters)

        let obj = """
        # RenoScannerPro OBJ export
        # project_id: \(schema.projectID)
        # source: \(schema.geometry.source.rawValue)
        # estimated_sq_ft: \(Int(schema.geometry.squareFeet))
        o EstimatedRoom
        v \(n) \(n) 0.000
        v \(p) \(n) 0.000
        v \(p) \(p) 0.000
        v \(n) \(p) 0.000
        v \(n) \(n) \(z)
        v \(p) \(n) \(z)
        v \(p) \(p) \(z)
        v \(n) \(p) \(z)
        f 1 2 3 4
        f 5 8 7 6
        f 1 5 6 2
        f 2 6 7 3
        f 3 7 8 4
        f 4 8 5 1
        """

        try obj.data(using: .utf8)?.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private func compileDXF(from draft: LeadDraft, schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID).dxf")

        let wallSegments = extractWallSegments(from: draft.scanResult?.metadata ?? [:])
        let dxfBody: String
        if !wallSegments.isEmpty {
            dxfBody = wallSegments.enumerated().map { index, segment in
                """
                0
                LINE
                8
                WALLS
                62
                7
                100
                AcDbEntity
                100
                AcDbLine
                10
                \(format(segment.x1))
                20
                \(format(segment.y1))
                30
                0.000
                11
                \(format(segment.x2))
                21
                \(format(segment.y2))
                31
                0.000
                999
                wall_index=\(index)
                """
            }.joined(separator: "\n")
        } else {
            let sideMeters = sqrt(max(schema.geometry.squareFeet, 25) * 0.092903)
            let h = sideMeters / 2
            let fallback: [(Double, Double, Double, Double)] = [
                (-h, -h, h, -h),
                (h, -h, h, h),
                (h, h, -h, h),
                (-h, h, -h, -h)
            ]
            dxfBody = fallback.map { edge in
                """
                0
                LINE
                8
                ESTIMATED_BOUNDARY
                62
                1
                100
                AcDbEntity
                100
                AcDbLine
                10
                \(format(edge.0))
                20
                \(format(edge.1))
                30
                0.000
                11
                \(format(edge.2))
                21
                \(format(edge.3))
                31
                0.000
                """
            }.joined(separator: "\n")
        }

        let header = """
        0
        SECTION
        2
        HEADER
        9
        $ACADVER
        1
        AC1015
        0
        ENDSEC
        0
        SECTION
        2
        ENTITIES
        """

        let footer = """
        0
        ENDSEC
        0
        EOF
        """

        let dxf = "\(header)\n\(dxfBody)\n\(footer)\n"
        try dxf.data(using: .utf8)?.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private func compileIFC(schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID).ifc")

        // Minimal IFC2X3 model: one site/building/storey/space from estimated area.
        let sideMeters = sqrt(max(schema.geometry.squareFeet, 25) * 0.092903)
        let areaSquareMeters = sideMeters * sideMeters
        let timestamp = isoDate(Date())
        let projectID = ifcSafe(schema.projectID)
        let clientName = ifcSafe(schema.client.name)
        let scope = ifcSafe(schema.scopeSummary)

        let ifc = """
        ISO-10303-21;
        HEADER;
        FILE_DESCRIPTION(('ViewDefinition [CoordinationView]'),'2;1');
        FILE_NAME('lead-\(projectID).ifc','\(timestamp)',('RenoScannerPro'),('RenoScannerPro'),'Codex','RenoScannerPro','');
        FILE_SCHEMA(('IFC2X3'));
        ENDSEC;
        DATA;
        #1=IFCPERSON($,$,'\(clientName)',$,$,$,$,$);
        #2=IFCORGANIZATION($,'RenoScannerPro',$,$,$);
        #3=IFCPERSONANDORGANIZATION(#1,#2,$);
        #4=IFCAPPLICATION(#2,'1.0','RenoScannerPro','RenoScannerPro');
        #5=IFCOWNERHISTORY(#3,#4,$,.ADDED.,$,$,$,0);
        #6=IFCCARTESIANPOINT((0.,0.,0.));
        #7=IFCAXIS2PLACEMENT3D(#6,$,$);
        #8=IFCLOCALPLACEMENT($,#7);
        #9=IFCPROJECT('\(guidFrom(projectID + "-P"))',#5,'Reno Project',$,$,$,$,(#31),#40);
        #10=IFCSITE('\(guidFrom(projectID + "-S"))',#5,'Site',$,$,#8,$,$,.ELEMENT.,$,$,$,$,$);
        #11=IFCBUILDING('\(guidFrom(projectID + "-B"))',#5,'Building',$,$,#8,$,$,.ELEMENT.,$,$,$);
        #12=IFCBUILDINGSTOREY('\(guidFrom(projectID + "-ST"))',#5,'Storey',$,$,#8,$,$,.ELEMENT.,0.);
        #13=IFCSPACE('\(guidFrom(projectID + "-SP"))',#5,'Estimated Space','\(scope)',$,#8,$,$,.INTERNAL.,$);
        #20=IFCRELAGGREGATES('\(guidFrom(projectID + "-R1"))',#5,$,$,#9,(#10));
        #21=IFCRELAGGREGATES('\(guidFrom(projectID + "-R2"))',#5,$,$,#10,(#11));
        #22=IFCRELAGGREGATES('\(guidFrom(projectID + "-R3"))',#5,$,$,#11,(#12));
        #23=IFCRELCONTAINEDINSPATIALSTRUCTURE('\(guidFrom(projectID + "-R4"))',#5,$,$,(#13),#12);
        #30=IFCGEOMETRICREPRESENTATIONCONTEXT($,'Model',3,1.E-05,#7,$);
        #31=IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Body','Model',*,*,*,*,#30,$,.MODEL_VIEW.,$);
        #40=IFCUNITASSIGNMENT((IFCSIUNIT(*,.LENGTHUNIT.,$,.METRE.),IFCSIUNIT(*,.AREAUNIT.,$,.SQUARE_METRE.)));
        #50=IFCPROPERTYSINGLEVALUE('EstimatedAreaM2',$,IFCAREAMEASURE(\(format(areaSquareMeters))),$);
        #51=IFCPROPERTYSINGLEVALUE('EstimatedSideM',$,IFCLENGTHMEASURE(\(format(sideMeters))),$);
        #52=IFCPROPERTYSET('\(guidFrom(projectID + "-PS"))',#5,'Pset_RenoScanner',$,(#50,#51));
        #53=IFCRELDEFINESBYPROPERTIES('\(guidFrom(projectID + "-RP"))',#5,$,$,(#13),#52);
        ENDSEC;
        END-ISO-10303-21;
        """

        try ifc.data(using: .utf8)?.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private func compileFloorPlanSVG(from draft: LeadDraft, schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID)-floorplan.svg")
        let geometry = makeFloorPlanGeometry(from: draft, schema: schema)
        let drawingSegments = geometry.segments
        let doorSegments = extractDoorSegments(from: draft.scanResult?.metadata ?? [:])
        let windowSegments = extractWindowSegments(from: draft.scanResult?.metadata ?? [:])
        let openingSegments = extractOpeningSegments(from: draft.scanResult?.metadata ?? [:])
        let objectRects = extractObjectRects(from: draft.scanResult?.metadata ?? [:])
        let minX = geometry.minX
        let maxX = geometry.maxX
        let minY = geometry.minY
        let maxY = geometry.maxY
        let widthM = geometry.width
        let heightM = geometry.depth
        let canvasSize = 1200.0
        let padding = 80.0
        let dimensionOffset = 28.0
        let scale = min((canvasSize - 2 * padding - 80) / widthM, (canvasSize - 2 * padding - 80) / heightM)

        func toCanvasX(_ x: Double) -> Double { (x - minX) * scale + padding }
        func toCanvasY(_ y: Double) -> Double { canvasSize - ((y - minY) * scale + padding) }

        let lines = drawingSegments.map { segment in
            """
            <line x1="\(format(toCanvasX(segment.x1)))" y1="\(format(toCanvasY(segment.y1)))" x2="\(format(toCanvasX(segment.x2)))" y2="\(format(toCanvasY(segment.y2)))" />
            """
        }.joined(separator: "\n")
        let wallLengthLabels = drawingSegments.map { segment -> String in
            let mx = (segment.x1 + segment.x2) * 0.5
            let my = (segment.y1 + segment.y2) * 0.5
            let dx = segment.x2 - segment.x1
            let dy = segment.y2 - segment.y1
            let length = sqrt(dx * dx + dy * dy)
            let angle = -atan2(dy, dx) * 180.0 / .pi
            let anchor = bestWallLabelAnchor(
                center: (mx, my),
                dx: dx,
                dy: dy,
                objectRects: objectRects
            )
            let cx = toCanvasX(anchor.0)
            let cy = toCanvasY(anchor.1)
            return """
            <g transform="translate(\(format(cx)) \(format(cy))) rotate(\(format(angle)))">
              <text x="0" y="0" text-anchor="middle" dominant-baseline="middle" font-family="Helvetica" font-size="9" fill="#1f5e3b" stroke="#ffffff" stroke-width="1.3" paint-order="stroke fill">\(format(length)) m</text>
            </g>
            """
        }.joined(separator: "\n")
        let doorLines = doorSegments.map { segment in
            """
            <line x1="\(format(toCanvasX(segment.x1)))" y1="\(format(toCanvasY(segment.y1)))" x2="\(format(toCanvasX(segment.x2)))" y2="\(format(toCanvasY(segment.y2)))" />
            """
        }.joined(separator: "\n")
        let doorArcs = doorSegments.compactMap { segment -> String? in
            let dx = segment.x2 - segment.x1
            let dy = segment.y2 - segment.y1
            let radius = sqrt(dx * dx + dy * dy)
            guard radius > 0.05 else { return nil }
            let startX = toCanvasX(segment.x1)
            let startY = toCanvasY(segment.y1)
            let endX = toCanvasX(segment.x2)
            let endY = toCanvasY(segment.y2)
            let r = radius * scale
            return """
            <path d="M \(format(startX)) \(format(startY)) A \(format(r)) \(format(r)) 0 0 1 \(format(endX)) \(format(endY))" />
            """
        }.joined(separator: "\n")
        let windowLines = windowSegments.map { segment in
            """
            <line x1="\(format(toCanvasX(segment.x1)))" y1="\(format(toCanvasY(segment.y1)))" x2="\(format(toCanvasX(segment.x2)))" y2="\(format(toCanvasY(segment.y2)))" />
            """
        }.joined(separator: "\n")
        let openingLines = openingSegments.map { segment in
            """
            <line x1="\(format(toCanvasX(segment.x1)))" y1="\(format(toCanvasY(segment.y1)))" x2="\(format(toCanvasX(segment.x2)))" y2="\(format(toCanvasY(segment.y2)))" />
            """
        }.joined(separator: "\n")
        let objectPaths = objectRects.map { rect in
            let points = rect.corners
            let path = points.enumerated().map { idx, point in
                let x = format(toCanvasX(point.0))
                let y = format(toCanvasY(point.1))
                return "\(idx == 0 ? "M" : "L") \(x) \(y)"
            }.joined(separator: " ")
            return """
            <path d="\(path) Z" />
            """
        }.joined(separator: "\n")
        let objectLabels = objectRects.map { rect in
            let cx = format(toCanvasX(rect.cx))
            let cy = format(toCanvasY(rect.cy))
            return """
            <text x="\(cx)" y="\(cy)" text-anchor="middle" dominant-baseline="middle" font-family="Helvetica" font-size="11" fill="#0f2f2f" stroke="#ffffff" stroke-width="1.4" paint-order="stroke fill">\(xmlSafe(rect.label))</text>
            """
        }.joined(separator: "\n")
        let zone = draft.scanResult?.metadata["zone_name"] ?? "Unspecified Zone"
        let floor = draft.scanResult?.metadata["floor_label"] ?? "Unspecified Floor"
        let note = draft.scanResult?.metadata["area_note"] ?? ""
        let subtitle = note.isEmpty ? "\(zone) • \(floor)" : "\(zone) • \(floor) • \(note)"

        let leftX = toCanvasX(minX)
        let rightX = toCanvasX(maxX)
        let topY = toCanvasY(maxY)
        let bottomY = toCanvasY(minY)
        let dimTopY = topY - dimensionOffset
        let dimRightX = rightX + dimensionOffset

        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1200" height="1200" viewBox="0 0 1200 1200">
          <rect x="0" y="0" width="1200" height="1200" fill="#fbfaf7"/>
          <defs>
            <marker id="dim-arrow" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
              <path d="M 0 0 L 10 5 L 0 10 z" fill="#6a6a6a"/>
            </marker>
          </defs>
          <g stroke="#111111" stroke-width="6" stroke-linecap="round">
        \(lines)
          </g>
          <g>
        \(wallLengthLabels)
          </g>
          <g stroke="#c14545" stroke-width="3" fill="none" stroke-linecap="round">
        \(doorLines)
        \(doorArcs)
          </g>
          <g stroke="#2f6fb1" stroke-width="3" fill="none" stroke-linecap="round">
        \(windowLines)
          </g>
          <g stroke="#8a8a8a" stroke-width="2.5" fill="none" stroke-linecap="round" stroke-dasharray="6 4">
        \(openingLines)
          </g>
          <g stroke="#4a78a8" stroke-width="1.5" fill="#d9e7f5">
        \(objectPaths)
          </g>
          <g>
        \(objectLabels)
          </g>
          <line x1="\(format(leftX))" y1="\(format(dimTopY))" x2="\(format(rightX))" y2="\(format(dimTopY))" stroke="#6a6a6a" stroke-width="2" marker-start="url(#dim-arrow)" marker-end="url(#dim-arrow)"/>
          <line x1="\(format(leftX))" y1="\(format(topY))" x2="\(format(leftX))" y2="\(format(dimTopY))" stroke="#9a9a9a" stroke-width="1"/>
          <line x1="\(format(rightX))" y1="\(format(topY))" x2="\(format(rightX))" y2="\(format(dimTopY))" stroke="#9a9a9a" stroke-width="1"/>
          <text x="\(format((leftX + rightX) * 0.5))" y="\(format(dimTopY - 8))" text-anchor="middle" font-family="Helvetica" font-size="16" fill="#1f5e3b">Length \(format(widthM)) m</text>
          <line x1="\(format(dimRightX))" y1="\(format(topY))" x2="\(format(dimRightX))" y2="\(format(bottomY))" stroke="#6a6a6a" stroke-width="2" marker-start="url(#dim-arrow)" marker-end="url(#dim-arrow)"/>
          <line x1="\(format(rightX))" y1="\(format(topY))" x2="\(format(dimRightX))" y2="\(format(topY))" stroke="#9a9a9a" stroke-width="1"/>
          <line x1="\(format(rightX))" y1="\(format(bottomY))" x2="\(format(dimRightX))" y2="\(format(bottomY))" stroke="#9a9a9a" stroke-width="1"/>
          <text x="\(format(dimRightX + 18))" y="\(format((topY + bottomY) * 0.5))" text-anchor="middle" font-family="Helvetica" font-size="16" fill="#1f5e3b" transform="rotate(90 \(format(dimRightX + 18)) \(format((topY + bottomY) * 0.5)))">Width \(format(heightM)) m</text>
          <text x="80" y="44" font-family="Helvetica" font-size="20" fill="#333333">Floorplan | length \(format(widthM)) m | width \(format(heightM)) m</text>
          <text x="80" y="1140" font-family="Helvetica" font-size="26" fill="#333333">RenoScanner Floor Plan - \(xmlSafe(schema.projectID))</text>
          <text x="80" y="1104" font-family="Helvetica" font-size="20" fill="#555555">\(xmlSafe(subtitle))</text>
        </svg>
        """

        try svg.data(using: .utf8)?.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private func bestWallLabelAnchor(center: (Double, Double), dx: Double, dy: Double, objectRects: [ObjectRect2D]) -> (Double, Double) {
        let length = max(0.0001, sqrt(dx * dx + dy * dy))
        let nx = -dy / length
        let ny = dx / length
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
            let xs = corners.map { $0.0 }
            let ys = corners.map { $0.1 }
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
            let padding = 0.22
            if x >= minX - padding, x <= maxX + padding, y >= minY - padding, y <= maxY + padding {
                return true
            }
        }
        return false
    }

    private func compileFloorPlanSummaryJSON(from draft: LeadDraft, schema: UnifiedLeadSchema, destination: URL?) throws -> URL {
        let targetURL = destination ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(schema.projectID)-floorplan-summary.json")
        let metadata = draft.scanResult?.metadata ?? [:]
        let geometry = makeFloorPlanGeometry(from: draft, schema: schema)
        let wallSegmentsJSON: [[String: Double]] = geometry.segments.map { segment in
            [
                "x1": roundTo3(segment.x1),
                "y1": roundTo3(segment.y1),
                "x2": roundTo3(segment.x2),
                "y2": roundTo3(segment.y2)
            ]
        }
        let doorSegmentsJSON: [[String: Double]] = extractDoorSegments(from: metadata).map { segment in
            [
                "x1": roundTo3(segment.x1),
                "y1": roundTo3(segment.y1),
                "x2": roundTo3(segment.x2),
                "y2": roundTo3(segment.y2)
            ]
        }
        let windowSegmentsJSON: [[String: Double]] = extractWindowSegments(from: metadata).map { segment in
            [
                "x1": roundTo3(segment.x1),
                "y1": roundTo3(segment.y1),
                "x2": roundTo3(segment.x2),
                "y2": roundTo3(segment.y2)
            ]
        }
        let openingSegmentsJSON: [[String: Double]] = extractOpeningSegments(from: metadata).map { segment in
            [
                "x1": roundTo3(segment.x1),
                "y1": roundTo3(segment.y1),
                "x2": roundTo3(segment.x2),
                "y2": roundTo3(segment.y2)
            ]
        }
        let objectRectsJSON: [[String: Any]] = extractObjectRects(from: metadata).map { rect in
            [
                "label": rect.label,
                "cx": roundTo3(rect.cx),
                "cy": roundTo3(rect.cy),
                "width": roundTo3(rect.w),
                "depth": roundTo3(rect.d),
                "rotation_rad": roundTo3(rect.rot)
            ]
        }

        var summary: [String: Any] = [
            "project_id": schema.projectID,
            "zone_name": metadata["zone_name"] ?? "",
            "floor_label": metadata["floor_label"] ?? "",
            "area_note": metadata["area_note"] ?? "",
            "overall_bounds_m": [
                "min_x": roundTo3(geometry.minX),
                "min_z": roundTo3(geometry.minY),
                "max_x": roundTo3(geometry.maxX),
                "max_z": roundTo3(geometry.maxY),
                "width": roundTo3(geometry.width),
                "depth": roundTo3(geometry.depth)
            ],
            "wall_segments": wallSegmentsJSON,
            "door_segments": doorSegmentsJSON,
            "window_segments": windowSegmentsJSON,
            "opening_segments": openingSegmentsJSON,
            "objects": objectRectsJSON
        ]
        if let cameraEstimator = makeCameraEstimatorSummary(from: metadata) {
            summary["camera_floorplan_estimator"] = cameraEstimator
        }
        let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private func makeCameraEstimatorSummary(from metadata: [String: String]) -> [String: Any]? {
        guard metadata["capture_mode"] == "camera_floorplan_arkit" || metadata["camera_floorplan_workflow"] != nil else {
            return nil
        }

        var estimator: [String: Any] = [:]
        if let workflow = metadata["camera_floorplan_workflow"], !workflow.isEmpty {
            estimator["workflow"] = workflow
        }
        if let quality = metadata["camera_floorplan_quality"], !quality.isEmpty {
            estimator["quality"] = quality
        }
        if let confidence = metadata["camera_floorplan_confidence"], !confidence.isEmpty {
            estimator["confidence"] = confidence
        }
        if let mode = metadata["camera_floorplan_effective_mode"], !mode.isEmpty {
            estimator["effective_mode"] = mode
        }
        if let generatedFrom = metadata["camera_floorplan_generated_from"], !generatedFrom.isEmpty {
            estimator["generated_from"] = generatedFrom
        }
        if let photoCount = Int(metadata["photo_count"] ?? "") {
            estimator["photo_count"] = photoCount
        }
        if let recommended = Int(metadata["camera_floorplan_recommended_photo_count"] ?? "") {
            estimator["recommended_photo_count"] = recommended
        }
        if let downgraded = boolFromMetadata(metadata["camera_floorplan_downgraded"]) {
            estimator["downgraded"] = downgraded
        }

        var estimatedRoom: [String: Any] = [:]
        if let width = doubleFromMetadata(metadata["camera_floorplan_estimated_width_m"]) {
            estimatedRoom["width_m"] = roundTo3(width)
        }
        if let depth = doubleFromMetadata(metadata["camera_floorplan_estimated_depth_m"]) {
            estimatedRoom["depth_m"] = roundTo3(depth)
        }
        if let areaM2 = doubleFromMetadata(metadata["camera_floorplan_area_m2"]) {
            estimatedRoom["area_m2"] = roundTo3(areaM2)
        }
        if let areaSqFt = doubleFromMetadata(metadata["camera_floorplan_area_sqft"]) {
            estimatedRoom["area_sqft"] = roundTo3(areaSqFt)
        }
        if !estimatedRoom.isEmpty {
            estimator["estimated_room"] = estimatedRoom
        }

        var manualAdjustments: [String: Any] = [:]
        if let enabled = boolFromMetadata(metadata["camera_floorplan_manual_adjustments_enabled"]) {
            manualAdjustments["enabled"] = enabled
        }
        if let doorRatio = doubleFromMetadata(metadata["camera_floorplan_manual_door_ratio"]) {
            manualAdjustments["door_ratio"] = roundTo3(doorRatio)
        }
        if let windowRatio = doubleFromMetadata(metadata["camera_floorplan_manual_window_ratio"]) {
            manualAdjustments["window_ratio"] = roundTo3(windowRatio)
        }
        if !manualAdjustments.isEmpty {
            estimator["manual_adjustments"] = manualAdjustments
        }

        var pairMetrics: [String: Any] = [:]
        if let score = doubleFromMetadata(metadata["camera_floorplan_confidence_score"]) {
            pairMetrics["confidence_score"] = roundTo3(score)
        }
        if let similarity = doubleFromMetadata(metadata["camera_floorplan_pair_similarity"]) {
            pairMetrics["similarity"] = roundTo3(similarity)
        }
        if let parallax = doubleFromMetadata(metadata["camera_floorplan_pair_parallax"]) {
            pairMetrics["parallax"] = roundTo3(parallax)
        }
        if let shiftX = doubleFromMetadata(metadata["camera_floorplan_pair_shift_x"]) {
            pairMetrics["shift_x"] = roundTo3(shiftX)
        }
        if let shiftY = doubleFromMetadata(metadata["camera_floorplan_pair_shift_y"]) {
            pairMetrics["shift_y"] = roundTo3(shiftY)
        }
        if let lumaDelta = doubleFromMetadata(metadata["camera_floorplan_pair_luma_delta"]) {
            pairMetrics["luma_delta"] = roundTo3(lumaDelta)
        }
        if let edgeDelta = doubleFromMetadata(metadata["camera_floorplan_pair_edge_delta"]) {
            pairMetrics["edge_delta"] = roundTo3(edgeDelta)
        }
        if let baseline = doubleFromMetadata(metadata["camera_floorplan_pair_baseline_m"]) {
            pairMetrics["baseline_m"] = roundTo3(baseline)
        }
        if let yawDelta = doubleFromMetadata(metadata["camera_floorplan_pair_yaw_delta_norm"]) {
            pairMetrics["yaw_delta_norm"] = roundTo3(yawDelta)
        }
        if let hasPose = boolFromMetadata(metadata["camera_floorplan_pair_has_pose"]) {
            pairMetrics["has_pose_pair"] = hasPose
        }
        if let edgeA = doubleFromMetadata(metadata["camera_floorplan_photo_a_edge_density"]) {
            pairMetrics["photo_a_edge_density"] = roundTo3(edgeA)
        }
        if let edgeB = doubleFromMetadata(metadata["camera_floorplan_photo_b_edge_density"]) {
            pairMetrics["photo_b_edge_density"] = roundTo3(edgeB)
        }
        if !pairMetrics.isEmpty {
            estimator["pair_metrics"] = pairMetrics
        }

        return estimator.isEmpty ? nil : estimator
    }

    private func doubleFromMetadata(_ value: String?) -> Double? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private func boolFromMetadata(_ value: String?) -> Bool? {
        guard let value else { return nil }
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes":
            return true
        case "false", "0", "no":
            return false
        default:
            return nil
        }
    }

    private func stagedE57IfAvailable(from scanResult: ScanResult?, projectID: String) throws -> URL? {
        guard let source = scanResult?.lidarModelURL else { return nil }
        guard source.pathExtension.lowercased() == "e57" else { return nil }
        guard FileManager.default.fileExists(atPath: source.path) else { return nil }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("lead-\(projectID).e57")
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private func stagedPhotoAttachmentsIfAvailable(from scanResult: ScanResult?, projectID: String) throws -> [URL] {
        guard let photos = scanResult?.photoAttachments, !photos.isEmpty else { return [] }
        let fileManager = FileManager.default
        var stagedURLs: [URL] = []
        stagedURLs.reserveCapacity(photos.count)

        for (index, photo) in photos.enumerated() {
            guard fileManager.fileExists(atPath: photo.fileURL.path) else { continue }
            let ext = photo.fileURL.pathExtension.isEmpty ? "jpg" : photo.fileURL.pathExtension.lowercased()
            let safeLabel = sanitizeFileComponent(photo.label)
            let destination = fileManager.temporaryDirectory
                .appendingPathComponent("lead-\(projectID)-photo-\(index + 1)-\(safeLabel).\(ext)")
            if fileManager.fileExists(atPath: destination.path) {
                try? fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: photo.fileURL, to: destination)
            stagedURLs.append(destination)
        }

        return stagedURLs
    }

    private func hasFloorplanGeometryMetadata(_ metadata: [String: String]) -> Bool {
        let wallSegments = sanitizeAndDeduplicateSegments(extractWallSegments(from: metadata))
        return !wallSegments.isEmpty
    }

    private func extractWallSegments(from metadata: [String: String]) -> [WallSegment2D] {
        guard let countRaw = metadata["wall_segment_count"], let count = Int(countRaw), count > 0 else {
            return []
        }

        var segments: [WallSegment2D] = []
        segments.reserveCapacity(count)

        for index in 0..<count {
            let prefix = "wall_segment_\(index)_"
            guard
                let x1Raw = metadata["\(prefix)x1"], let x1 = Double(x1Raw),
                let y1Raw = metadata["\(prefix)y1"], let y1 = Double(y1Raw),
                let x2Raw = metadata["\(prefix)x2"], let x2 = Double(x2Raw),
                let y2Raw = metadata["\(prefix)y2"], let y2 = Double(y2Raw)
            else {
                continue
            }
            segments.append(.init(x1: x1, y1: y1, x2: x2, y2: y2))
        }

        return segments
    }

    private func extractDoorSegments(from metadata: [String: String]) -> [WallSegment2D] {
        guard let countRaw = metadata["door_segment_count"], let count = Int(countRaw), count > 0 else {
            return []
        }
        var segments: [WallSegment2D] = []
        segments.reserveCapacity(count)

        for index in 0..<count {
            let prefix = "door_segment_\(index)_"
            guard
                let x1Raw = metadata["\(prefix)x1"], let x1 = Double(x1Raw),
                let y1Raw = metadata["\(prefix)y1"], let y1 = Double(y1Raw),
                let x2Raw = metadata["\(prefix)x2"], let x2 = Double(x2Raw),
                let y2Raw = metadata["\(prefix)y2"], let y2 = Double(y2Raw)
            else {
                continue
            }
            segments.append(.init(x1: x1, y1: y1, x2: x2, y2: y2))
        }
        return segments
    }

    private func extractWindowSegments(from metadata: [String: String]) -> [WallSegment2D] {
        extractLinearSegments(from: metadata, prefixRoot: "window_segment")
    }

    private func extractOpeningSegments(from metadata: [String: String]) -> [WallSegment2D] {
        extractLinearSegments(from: metadata, prefixRoot: "opening_segment")
    }

    private func extractLinearSegments(from metadata: [String: String], prefixRoot: String) -> [WallSegment2D] {
        guard let countRaw = metadata["\(prefixRoot)_count"], let count = Int(countRaw), count > 0 else {
            return []
        }
        var segments: [WallSegment2D] = []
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

    private func normalizedFloorPlanObjectLabel(_ raw: String) -> String {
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
        if key.contains("washer") || key.contains("dryer") { return "Washer/Dryer" }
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

    private func sanitizeAndDeduplicateSegments(_ segments: [WallSegment2D]) -> [WallSegment2D] {
        var dedup: [WallSegment2D] = []
        dedup.reserveCapacity(segments.count)
        var seen = Set<String>()
        for segment in segments {
            guard
                segment.x1.isFinite, segment.y1.isFinite,
                segment.x2.isFinite, segment.y2.isFinite
            else { continue }
            let dx = segment.x2 - segment.x1
            let dy = segment.y2 - segment.y1
            let length = sqrt(dx * dx + dy * dy)
            guard length > 0.02, length < 200 else { continue }
            let key = normalizedSegmentKey(segment)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            dedup.append(segment)
        }
        return dedup
    }

    private func normalizedSegmentKey(_ segment: WallSegment2D) -> String {
        let a = (roundTo3(segment.x1), roundTo3(segment.y1))
        let b = (roundTo3(segment.x2), roundTo3(segment.y2))
        if (a.0 < b.0) || (a.0 == b.0 && a.1 <= b.1) {
            return "\(a.0),\(a.1)->\(b.0),\(b.1)"
        } else {
            return "\(b.0),\(b.1)->\(a.0),\(a.1)"
        }
    }

    private func sanitizeObjectRects(_ rects: [ObjectRect2D]) -> [ObjectRect2D] {
        rects.filter { rect in
            guard
                rect.cx.isFinite, rect.cy.isFinite,
                rect.w.isFinite, rect.d.isFinite,
                rect.rot.isFinite
            else { return false }
            guard rect.w > 0.05, rect.d > 0.05 else { return false }
            guard rect.w < 50, rect.d < 50 else { return false }
            guard abs(rect.cx) < 5000, abs(rect.cy) < 5000 else { return false }
            return true
        }
    }

    private func filteredRenderableObjectRects(_ rects: [ObjectRect2D], geometry: FloorPlanGeometry) -> [ObjectRect2D] {
        guard !rects.isEmpty else { return [] }
        let roomArea = max(0.5, geometry.width * geometry.depth)
        let maxObjectArea = roomArea * 0.35
        let minObjectArea = 0.03

        // Remove obvious outliers and near-duplicates that cause heavy overdraw (appears as black blocks).
        let areaFiltered = rects.filter { rect in
            let area = rect.w * rect.d
            return area.isFinite && area >= minObjectArea && area <= maxObjectArea
        }

        var dedup: [ObjectRect2D] = []
        var seen = Set<String>()
        for rect in areaFiltered {
            let key = normalizedObjectRectKey(rect)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            dedup.append(rect)
        }

        var accepted: [ObjectRect2D] = []
        accepted.reserveCapacity(dedup.count)
        for rect in dedup {
            let bounds = objectBounds(rect)
            let isNearDuplicate = accepted.contains { existing in
                let overlap = overlapRatio(a: bounds, b: objectBounds(existing))
                return overlap > 0.82 && rect.label == existing.label
            }
            if !isNearDuplicate {
                accepted.append(rect)
            }
            if accepted.count >= 36 { break }
        }
        return accepted
    }

    private func normalizedObjectRectKey(_ rect: ObjectRect2D) -> String {
        let cx = roundTo3(rect.cx)
        let cy = roundTo3(rect.cy)
        let w = roundTo3(rect.w)
        let d = roundTo3(rect.d)
        let r = roundTo3(rect.rot)
        return "\(rect.label)|\(cx),\(cy),\(w),\(d),\(r)"
    }

    private func objectBounds(_ rect: ObjectRect2D) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let corners = rect.corners
        let xs = corners.map { $0.0 }
        let ys = corners.map { $0.1 }
        return (xs.min() ?? rect.cx, ys.min() ?? rect.cy, xs.max() ?? rect.cx, ys.max() ?? rect.cy)
    }

    private func overlapRatio(
        a: (minX: Double, minY: Double, maxX: Double, maxY: Double),
        b: (minX: Double, minY: Double, maxX: Double, maxY: Double)
    ) -> Double {
        let xOverlap = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
        let yOverlap = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
        let intersection = xOverlap * yOverlap
        let areaA = max(0.0001, (a.maxX - a.minX) * (a.maxY - a.minY))
        let areaB = max(0.0001, (b.maxX - b.minX) * (b.maxY - b.minY))
        return intersection / min(areaA, areaB)
    }

    private func inferRoomType(from metadata: [String: String]) -> String {
        let labels = collectNormalizedObjectLabels(from: metadata)
        if labels.contains("Toilet") || labels.contains("Bathtub") {
            return "Bathroom"
        }
        if labels.contains("Bed") {
            return "Bedroom"
        }
        if labels.contains("Appliance") && labels.contains("Sink") {
            return "Kitchen"
        }
        if labels.contains("Sofa") || labels.contains("Television") {
            return "Living Room"
        }
        if labels.contains("Washer/Dryer") {
            return "Laundry"
        }
        return "General Room"
    }

    private func collectNormalizedObjectLabels(from metadata: [String: String]) -> Set<String> {
        guard let countRaw = metadata["object_rect_count"], let count = Int(countRaw), count > 0 else { return [] }
        var labels = Set<String>()
        for index in 0..<count {
            let prefix = "object_rect_\(index)_"
            let raw = metadata["\(prefix)label"] ?? "Object"
            labels.insert(normalizedFloorPlanObjectLabel(raw))
        }
        return labels
    }

    private func format(_ value: Double) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private func ifcSafe(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "'", with: "")
        return String(collapsed.unicodeScalars.map { $0.isASCII ? Character($0) : "?" })
    }

    private func isoDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private func guidFrom(_ seed: String) -> String {
        // Stable enough pseudo-guid for local demo packaging.
        let hex = SHA256.hash(data: Data(seed.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(22))
    }

    private func sanitizeFileComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-_"))
        let mapped = raw.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.map { scalar -> Character in
            if allowed.contains(scalar) {
                return Character(scalar)
            }
            if scalar == " " {
                return "_"
            }
            return "-"
        }
        let value = String(mapped)
        return value.isEmpty ? "photo" : value
    }

    private func xmlSafe(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    #if canImport(UIKit)
    private func drawSegments(
        _ segments: [WallSegment2D],
        cg: CGContext,
        mapX: (Double) -> CGFloat,
        mapY: (Double) -> CGFloat
    ) {
        for segment in segments {
            cg.move(to: CGPoint(x: mapX(segment.x1), y: mapY(segment.y1)))
            cg.addLine(to: CGPoint(x: mapX(segment.x2), y: mapY(segment.y2)))
            cg.strokePath()
        }
    }

    private func centeredParagraph() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return style
    }
    #endif

    private func roundTo3(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }

    private func makeFloorPlanGeometry(from draft: LeadDraft, schema: UnifiedLeadSchema) -> FloorPlanGeometry {
        let sourceSegments = extractWallSegments(from: draft.scanResult?.metadata ?? [:])
        let segments: [WallSegment2D]
        if sourceSegments.isEmpty {
            let sideMeters = sqrt(max(schema.geometry.squareFeet, 25) * 0.092903)
            let h = sideMeters / 2
            segments = [
                .init(x1: -h, y1: -h, x2: h, y2: -h),
                .init(x1: h, y1: -h, x2: h, y2: h),
                .init(x1: h, y1: h, x2: -h, y2: h),
                .init(x1: -h, y1: h, x2: -h, y2: -h)
            ]
        } else {
            segments = sourceSegments
        }
        let xs = segments.flatMap { [$0.x1, $0.x2] }
        let ys = segments.flatMap { [$0.y1, $0.y2] }
        let minX = xs.min() ?? -1
        let maxX = xs.max() ?? 1
        let minY = ys.min() ?? -1
        let maxY = ys.max() ?? 1
        return .init(
            segments: segments,
            minX: minX,
            minY: minY,
            maxX: maxX,
            maxY: maxY,
            width: max(0.1, maxX - minX),
            depth: max(0.1, maxY - minY)
        )
    }
}

private struct WallSegment2D {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double
}

private struct FloorPlanGeometry {
    let segments: [WallSegment2D]
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double
    let width: Double
    let depth: Double
}

private struct ObjectRect2D {
    let cx: Double
    let cy: Double
    let w: Double
    let d: Double
    let rot: Double
    let label: String

    var corners: [(Double, Double)] {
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
}
