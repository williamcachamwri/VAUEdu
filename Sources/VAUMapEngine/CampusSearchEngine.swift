import Foundation
import VAUCore

public struct MapSearchResult: Hashable, Sendable, Identifiable {
    public let selection: MapSelection
    public let campus: CampusID
    public let category: MapCategory?
    public let badgeCode: String
    public let title: String
    public let subtitleVI: String
    public let subtitleEN: String
    public let matchScore: Int

    public var id: String { selection.id }

    public init(
        selection: MapSelection,
        campus: CampusID,
        category: MapCategory?,
        badgeCode: String,
        title: String,
        subtitleVI: String,
        subtitleEN: String,
        matchScore: Int
    ) {
        self.selection = selection
        self.campus = campus
        self.category = category
        self.badgeCode = badgeCode
        self.title = title
        self.subtitleVI = subtitleVI
        self.subtitleEN = subtitleEN
        self.matchScore = matchScore
    }
}

public enum CampusSearchEngine: Sendable {
    public static func foldText(_ text: String) -> String {
        RoomCodeNormalizer.foldVietnameseDiacritics(text)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func resolveRoom(
        _ raw: String,
        existingRooms: [CampusRoom] = CampusCatalog.allRooms
    ) -> CampusRoom? {
        guard let normalized = RoomCodeNormalizer.normalize(raw) else { return nil }
        let targetCode = normalized.canonicalCode

        if let known = existingRooms.first(where: { roomMatchesCanonicalCode($0, canonicalCode: targetCode) }) {
            return known
        }

        guard
            let buildingID = normalized.buildingID,
            let floor = normalized.floorIndex,
            let building = CampusCatalog.building(id: buildingID),
            !building.isParking,
            floor >= 0,
            floor <= building.maxFloorIndex
        else { return nil }

        let assignedStair = building.stairIDs.count == 1 ? building.stairIDs[0] : nil
        let floorNote = floor == 0 ? "Tầng trệt" : "Lầu \(floor)"

        return CampusRoom(
            id: targetCode,
            code: targetCode,
            name: "Phòng \(targetCode)",
            kind: "Phòng",
            category: .department,
            campus: building.campus,
            buildingID: building.id,
            floor: floor,
            floorNote: floorNote,
            stairID: assignedStair,
            position: nil,
            isSynthesized: true
        )
    }

    public static func search(
        _ query: String,
        activeCampus: CampusID = .cs1,
        categories: Set<MapCategory> = Set(MapCategory.allCases),
        includeBuildings: Bool = true,
        extraRooms: [CampusRoom] = []
    ) -> [MapSearchResult] {
        let foldedQuery = foldText(query)
        let isCrossCampus = !foldedQuery.isEmpty

        let combinedRooms = deduplicatedRooms(base: CampusCatalog.allRooms, extra: extraRooms)
        var results: [MapSearchResult] = []
        var seenRoomIDs: Set<String> = []

        if isCrossCampus, categories.contains(.department),
           let resolved = resolveRoom(query, existingRooms: combinedRooms),
           resolved.isSynthesized {
            results.append(makeRoomResult(resolved, score: 120))
            seenRoomIDs.insert(resolved.id)
        }

        for room in combinedRooms where categories.contains(room.category) {
            if !isCrossCampus && room.campus != activeCampus { continue }
            if seenRoomIDs.contains(room.id) { continue }
            guard let score = roomMatchScore(room, foldedQuery: foldedQuery) else { continue }
            results.append(makeRoomResult(room, score: score))
        }

        if includeBuildings {
            for building in CampusCatalog.allBuildings {
                if !isCrossCampus && building.campus != activeCampus { continue }
                guard let score = buildingMatchScore(building, foldedQuery: foldedQuery) else { continue }
                results.append(makeBuildingResult(building, score: score))
            }
        }

        if categories.contains(.stair) {
            for stair in CampusCatalog.allStairs {
                if !isCrossCampus && stair.campus != activeCampus { continue }
                guard let score = stairMatchScore(stair, foldedQuery: foldedQuery) else { continue }
                results.append(makeStairResult(stair, score: score))
            }
        }

        if categories.contains(.gate) {
            for gate in CampusCatalog.allGates {
                if !isCrossCampus && gate.campus != activeCampus { continue }
                guard let score = gateMatchScore(gate, foldedQuery: foldedQuery) else { continue }
                results.append(makeGateResult(gate, score: score))
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.matchScore != rhs.matchScore {
                return lhs.matchScore > rhs.matchScore
            }
            let lhsGroup = groupPriority(lhs.selection)
            let rhsGroup = groupPriority(rhs.selection)
            if lhsGroup != rhsGroup {
                return lhsGroup < rhsGroup
            }
            if lhs.campus != rhs.campus {
                return lhs.campus == activeCampus
            }
            return lhs.badgeCode.localizedStandardCompare(rhs.badgeCode) == .orderedAscending
        }
    }

    private static func deduplicatedRooms(
        base: [CampusRoom],
        extra: [CampusRoom]
    ) -> [CampusRoom] {
        var result = base
        var seen = Set(base.map(\.id))
        for room in extra where seen.insert(room.id).inserted {
            result.append(room)
        }
        return result
    }

    private static func roomMatchesCanonicalCode(_ room: CampusRoom, canonicalCode: String) -> Bool {
        for candidate in room.allLookupCodes {
            let folded = stripToAlphanumericsUpper(candidate)
            if folded == canonicalCode {
                return true
            }
        }
        return false
    }

    private static func stripToAlphanumericsUpper(_ text: String) -> String {
        let folded = RoomCodeNormalizer.foldVietnameseDiacritics(text).uppercased()
        var output = ""
        output.reserveCapacity(folded.count)
        for scalar in folded.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            output.unicodeScalars.append(scalar)
        }
        return output
    }

    private static func roomMatchScore(_ room: CampusRoom, foldedQuery: String) -> Int? {
        guard !foldedQuery.isEmpty else { return 10 }
        let normalizedQueryCode = RoomCodeNormalizer.normalize(foldedQuery)?.canonicalCode
            ?? stripToAlphanumericsUpper(foldedQuery)
        if !normalizedQueryCode.isEmpty && roomMatchesCanonicalCode(room, canonicalCode: normalizedQueryCode) {
            return 100
        }

        let codeFolded = foldText(room.code)
        let nameFolded = foldText(room.name)
        if codeFolded.hasPrefix(foldedQuery) || nameFolded.hasPrefix(foldedQuery) {
            return 80
        }

        let buildingName = CampusCatalog.building(id: room.buildingID)?.name ?? ""
        let haystack = foldText(
            ([room.code, room.name, room.floorNote, buildingName]
                + room.alternateCodes
                + room.keywords
                + room.services).joined(separator: " ")
        )
        guard haystack.contains(foldedQuery) else { return nil }
        return nameFolded.contains(foldedQuery) ? 60 : 40
    }

    private static func buildingMatchScore(_ building: CampusBuilding, foldedQuery: String) -> Int? {
        guard !foldedQuery.isEmpty else { return 10 }
        let shortFolded = foldText(building.shortCode)
        let nameFolded = foldText(building.name)
        if shortFolded == foldedQuery || nameFolded == foldedQuery {
            return 90
        }
        if nameFolded.contains(foldedQuery) {
            return 55
        }
        let haystack = foldText(
            [building.id, building.name, building.shortCode, building.description, building.scaleDescription]
                .joined(separator: " ")
        )
        return haystack.contains(foldedQuery) ? 35 : nil
    }

    private static func stairMatchScore(_ stair: CampusStaircase, foldedQuery: String) -> Int? {
        guard !foldedQuery.isEmpty else { return 10 }
        let buildingName = CampusCatalog.building(id: stair.buildingID)?.name ?? ""
        if foldText(stair.code) == foldedQuery || foldText(stair.id) == foldedQuery {
            return 85
        }
        let haystack = foldText([stair.id, stair.code, stair.name, buildingName].joined(separator: " "))
        return haystack.contains(foldedQuery) ? 30 : nil
    }

    private static func gateMatchScore(_ gate: CampusGate, foldedQuery: String) -> Int? {
        guard !foldedQuery.isEmpty else { return 10 }
        let campusName = CampusCatalog.campus(gate.campus).name
        let haystack = foldText([gate.id, gate.pinCode, gate.name, gate.shortName, gate.note, campusName].joined(separator: " "))
        return haystack.contains(foldedQuery) ? 35 : nil
    }

    private static func makeRoomResult(_ room: CampusRoom, score: Int) -> MapSearchResult {
        let stairSuffixVI = room.stairID.map { ", cầu thang \($0)" } ?? ""
        let stairSuffixEN = room.stairID.map { ", Stair \($0)" } ?? ""
        let campusName = CampusCatalog.campus(room.campus).name
        return MapSearchResult(
            selection: .room(room),
            campus: room.campus,
            category: room.category,
            badgeCode: room.code.replacingOccurrences(of: ", ", with: "/"),
            title: room.name,
            subtitleVI: "\(room.floorDisplayVI)\(stairSuffixVI) · \(campusName)",
            subtitleEN: "\(room.floorDisplayEN)\(stairSuffixEN) · \(campusName)",
            matchScore: score
        )
    }

    private static func makeBuildingResult(_ building: CampusBuilding, score: Int) -> MapSearchResult {
        let campusName = CampusCatalog.campus(building.campus).name
        return MapSearchResult(
            selection: .building(building),
            campus: building.campus,
            category: nil,
            badgeCode: building.shortCode,
            title: building.name,
            subtitleVI: "\(campusName) · \(building.scaleDescription)",
            subtitleEN: "\(campusName) · \(building.scaleDescription)",
            matchScore: score
        )
    }

    private static func makeStairResult(_ stair: CampusStaircase, score: Int) -> MapSearchResult {
        let buildingName = CampusCatalog.building(id: stair.buildingID)?.name ?? stair.buildingID
        let campusName = CampusCatalog.campus(stair.campus).name
        return MapSearchResult(
            selection: .stair(stair),
            campus: stair.campus,
            category: .stair,
            badgeCode: stair.code,
            title: stair.name,
            subtitleVI: "\(buildingName) · \(campusName)",
            subtitleEN: "\(buildingName) · \(campusName)",
            matchScore: score
        )
    }

    private static func makeGateResult(_ gate: CampusGate, score: Int) -> MapSearchResult {
        let campusName = CampusCatalog.campus(gate.campus).name
        return MapSearchResult(
            selection: .gate(gate),
            campus: gate.campus,
            category: .gate,
            badgeCode: gate.pinCode,
            title: gate.name,
            subtitleVI: campusName,
            subtitleEN: campusName,
            matchScore: score
        )
    }

    private static func groupPriority(_ selection: MapSelection) -> Int {
        switch selection {
        case .room: 0
        case .building: 1
        case .stair: 2
        case .gate: 3
        }
    }
}
