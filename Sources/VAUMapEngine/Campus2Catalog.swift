import Foundation

public enum Campus2Catalog: Sendable {
    public static let latitude: Double = 10.80076
    public static let longitude: Double = 106.65456

    public static let info = CampusInfo(
        id: .cs2,
        name: "Cơ sở 2",
        address: "18A/1 Cộng Hòa, Phường Tân Sơn Nhất, TP. Hồ Chí Minh",
        streetContext: "Đường Cộng Hòa",
        viewBox: MapViewBox(x: 95.0, y: 755.0, width: 775.0, height: 470.0),
        boundary: [
            MapPoint2D(x: 146.5, y: 776.0),
            MapPoint2D(x: 849.0, y: 776.0),
            MapPoint2D(x: 849.0, y: 1020.0),
            MapPoint2D(x: 702.5, y: 1020.0),
            MapPoint2D(x: 702.5, y: 1206.0),
            MapPoint2D(x: 146.5, y: 1206.0),
        ],
        internalRoadPolygon: [
            MapPoint2D(x: 120.0, y: 842.5),
            MapPoint2D(x: 220.0, y: 842.5),
            MapPoint2D(x: 220.0, y: 1020.0),
            MapPoint2D(x: 680.0, y: 1020.0),
            MapPoint2D(x: 680.0, y: 1045.0),
            MapPoint2D(x: 195.0, y: 1045.0),
            MapPoint2D(x: 195.0, y: 877.5),
            MapPoint2D(x: 120.0, y: 877.5),
        ],
        greenZones: [
            CampusGreenZone(
                id: "cs2-green-1",
                campus: .cs2,
                polygon: [
                    MapPoint2D(x: 322.0, y: 886.0),
                    MapPoint2D(x: 401.5, y: 886.0),
                    MapPoint2D(x: 401.5, y: 931.0),
                    MapPoint2D(x: 322.0, y: 931.0),
                ]
            ),
            CampusGreenZone(
                id: "cs2-green-2",
                campus: .cs2,
                polygon: [
                    MapPoint2D(x: 322.0, y: 936.5),
                    MapPoint2D(x: 401.5, y: 936.5),
                    MapPoint2D(x: 401.5, y: 981.5),
                    MapPoint2D(x: 322.0, y: 981.5),
                ]
            ),
            CampusGreenZone(
                id: "cs2-green-3",
                campus: .cs2,
                polygon: [
                    MapPoint2D(x: 579.5, y: 886.0),
                    MapPoint2D(x: 624.5, y: 886.0),
                    MapPoint2D(x: 624.5, y: 965.0),
                    MapPoint2D(x: 579.5, y: 965.0),
                ]
            ),
        ],
        trees: [
            CampusTree(id: "cs2-tree-1", campus: .cs2, position: MapPoint2D(x: 162.5, y: 982.5), radius: 20.0),
            CampusTree(id: "cs2-tree-2", campus: .cs2, position: MapPoint2D(x: 169.0, y: 1027.5), radius: 20.0),
            CampusTree(id: "cs2-tree-3", campus: .cs2, position: MapPoint2D(x: 550.0, y: 965.0), radius: 47.0),
            CampusTree(id: "cs2-tree-4", campus: .cs2, position: MapPoint2D(x: 694.0, y: 1044.0), radius: 19.0),
            CampusTree(id: "cs2-tree-5", campus: .cs2, position: MapPoint2D(x: 655.0, y: 1195.0), radius: 20.0),
        ],
        roadLabels: [
            CampusRoadLabel(
                id: "cs2-road-ch",
                campus: .cs2,
                text: "ĐƯỜNG CỘNG HÒA",
                position: MapPoint2D(x: 185.0, y: 768.0),
                rotationDegrees: 0.0
            ),
        ],
        latitude: latitude,
        longitude: longitude
    )

    public static let gates: [CampusGate] = [
        CampusGate(
            id: "cong-ch",
            campus: .cs2,
            pinCode: "01",
            name: "Cổng vào – đường Cộng Hòa",
            shortName: "Cổng Cộng Hòa",
            position: MapPoint2D(x: 117.0, y: 830.0),
            entryArrowStart: MapPoint2D(x: 105.0, y: 860.0),
            entryArrowEnd: MapPoint2D(x: 130.0, y: 860.0),
            note: "Cổng vào Cơ sở 2 từ đường Cộng Hòa.",
            isDefaultOrigin: true,
            latitude: latitude,
            longitude: longitude
        ),
    ]

    public static let buildings: [CampusBuilding] = {
        let radar1Spec = RadarTowerSpec(
            center: MapPoint2D(x: 270.5, y: 929.5),
            footprintRadius: 40.0,
            domeRadius: MapElevationConstants.radarDomeRadius,
            bodyRadius: MapElevationConstants.radarBodyRadius,
            groundHeight: MapElevationConstants.radarGroundHeight,
            floorHeight: MapElevationConstants.radarFloorHeight
        )
        let radar2Spec = RadarTowerSpec(
            center: MapPoint2D(x: 678.5, y: 929.5),
            footprintRadius: 40.0,
            domeRadius: MapElevationConstants.radarDomeRadius,
            bodyRadius: MapElevationConstants.radarBodyRadius,
            groundHeight: MapElevationConstants.radarGroundHeight,
            floorHeight: MapElevationConstants.radarFloorHeight
        )

        return [
            CampusBuilding(
                id: "toaG",
                campus: .cs2,
                name: "Tòa nhà G",
                shortCode: "G",
                imageAssetID: "Toa_nha_G",
                scaleDescription: "1 trệt + 6 lầu",
                description: "Tòa nhà G là nơi đặt văn phòng các khoa, từ tầng trệt đến lầu 6.",
                blocks: [
                    BuildingBlockSpec(
                        name: "Tòa G",
                        polygon: [
                            MapPoint2D(x: 233.5, y: 792.5),
                            MapPoint2D(x: 671.0, y: 792.5),
                            MapPoint2D(x: 671.0, y: 871.5),
                            MapPoint2D(x: 515.0, y: 871.5),
                            MapPoint2D(x: 516.0, y: 923.5),
                            MapPoint2D(x: 414.0, y: 925.0),
                            MapPoint2D(x: 413.0, y: 871.5),
                            MapPoint2D(x: 233.5, y: 871.5),
                        ],
                        floorCount: 7,
                        recessedGroundPolygon: [
                            MapPoint2D(x: 233.5, y: 792.5),
                            MapPoint2D(x: 671.0, y: 792.5),
                            MapPoint2D(x: 671.0, y: 871.5),
                            MapPoint2D(x: 233.5, y: 871.5),
                        ],
                        columns: [
                            MapPoint2D(x: 414.6, y: 923.6),
                            MapPoint2D(x: 440.0, y: 923.3),
                            MapPoint2D(x: 465.0, y: 923.0),
                            MapPoint2D(x: 490.0, y: 922.8),
                            MapPoint2D(x: 515.4, y: 922.6),
                        ]
                    ),
                ],
                stairIDs: ["11", "12", "13"],
                labels: [
                    BuildingLabelSpec(text: "TÒA NHÀ G", position: MapPoint2D(x: 466.0, y: 899.0), isProminent: true),
                ]
            ),
            CampusBuilding(
                id: "toaK",
                campus: .cs2,
                name: "Tòa nhà K",
                shortCode: "K",
                imageAssetID: "Toa_nha_K",
                scaleDescription: "1 trệt + 4 lầu",
                description: "Tòa nhà K nằm phía đông Cơ sở 2.",
                blocks: [
                    BuildingBlockSpec(
                        polygon: [
                            MapPoint2D(x: 685.0, y: 794.0),
                            MapPoint2D(x: 835.0, y: 794.0),
                            MapPoint2D(x: 835.0, y: 987.5),
                            MapPoint2D(x: 755.0, y: 987.5),
                            MapPoint2D(x: 755.0, y: 869.0),
                            MapPoint2D(x: 685.0, y: 869.0),
                        ],
                        floorCount: 5
                    ),
                ],
                stairIDs: ["14", "15"],
                labels: [
                    BuildingLabelSpec(text: "TÒA NHÀ K", position: MapPoint2D(x: 796.0, y: 899.0), isProminent: true),
                ]
            ),
            CampusBuilding(
                id: "toaH",
                campus: .cs2,
                name: "Hội trường F100 – Dãy H",
                shortCode: "F100",
                imageAssetID: "Toa_nha_H",
                scaleDescription: "Hội trường F100: thông tầng · Dãy H: 1 trệt + 1 lầu",
                description: "Hội trường F100 và Dãy H nằm chung một tòa nhà ở phía nam Cơ sở 2.",
                blocks: [
                    BuildingBlockSpec(
                        name: "Hội trường F100",
                        polygon: [
                            MapPoint2D(x: 478.5, y: 1073.0),
                            MapPoint2D(x: 598.0, y: 1073.0),
                            MapPoint2D(x: 598.0, y: 1178.0),
                            MapPoint2D(x: 478.5, y: 1178.0),
                        ],
                        floorCount: 1,
                        isAuditorium: true
                    ),
                    BuildingBlockSpec(
                        name: "Dãy H",
                        polygon: [
                            MapPoint2D(x: 598.0, y: 1073.0),
                            MapPoint2D(x: 680.0, y: 1073.0),
                            MapPoint2D(x: 680.0, y: 1178.0),
                            MapPoint2D(x: 598.0, y: 1178.0),
                        ],
                        floorCount: 2
                    ),
                ],
                stairIDs: ["16"],
                labels: [
                    BuildingLabelSpec(text: "HỘI TRƯỜNG F100", position: MapPoint2D(x: 538.0, y: 1124.0), isProminent: true),
                    BuildingLabelSpec(text: "DÃY H", position: MapPoint2D(x: 640.0, y: 1124.0), isProminent: true),
                ]
            ),
            CampusBuilding(
                id: "radar1",
                campus: .cs2,
                name: "Radar 1",
                shortCode: "R1",
                imageAssetID: "Radar_1",
                scaleDescription: "Tầng trệt để trống (cột chống) · 2 tầng phía trên · mái vòm radar",
                description: "Tòa Radar 1. Lầu 2 là văn phòng Đoàn Thanh niên – Hội Sinh viên.",
                blocks: [
                    BuildingBlockSpec(
                        name: "Radar 1",
                        floorCount: 3,
                        radarCircle: radar1Spec
                    ),
                ],
                radarSpec: radar1Spec,
                stairIDs: ["17"],
                labels: [
                    BuildingLabelSpec(text: "RADAR 1", position: MapPoint2D(x: 270.5, y: 924.0), isProminent: true),
                ]
            ),
            CampusBuilding(
                id: "radar2",
                campus: .cs2,
                name: "Radar 2",
                shortCode: "R2",
                imageAssetID: "Radar_2",
                scaleDescription: "Tầng trệt để trống (cột chống) · 2 tầng phía trên · mái vòm radar",
                description: "Tòa Radar 2.",
                blocks: [
                    BuildingBlockSpec(
                        name: "Radar 2",
                        floorCount: 3,
                        radarCircle: radar2Spec
                    ),
                ],
                radarSpec: radar2Spec,
                stairIDs: ["18"],
                labels: [
                    BuildingLabelSpec(text: "RADAR 2", position: MapPoint2D(x: 678.5, y: 924.0), isProminent: true),
                ]
            ),
            CampusBuilding(
                id: "parking",
                campus: .cs2,
                name: "Khu để xe",
                shortCode: "P",
                imageAssetID: "Khu_de_xe",
                scaleDescription: "Bãi để xe ngoài trời",
                description: "Khu để xe ngoài trời của Cơ sở 2.",
                blocks: [
                    BuildingBlockSpec(
                        name: "Khu để xe",
                        polygon: [
                            MapPoint2D(x: 163.5, y: 1060.5),
                            MapPoint2D(x: 453.5, y: 1060.5),
                            MapPoint2D(x: 453.5, y: 1190.0),
                            MapPoint2D(x: 163.5, y: 1190.0),
                        ],
                        floorCount: 0,
                        isParking: true
                    ),
                ],
                isParking: true,
                stairIDs: [],
                labels: [
                    BuildingLabelSpec(text: "KHU ĐỂ XE", position: MapPoint2D(x: 308.0, y: 1180.0)),
                ]
            ),
        ]
    }()

    public static let stairs: [CampusStaircase] = {
        let fh = MapElevationConstants.floorHeight
        // Radar 1 and Radar 2 stairs sit directly at the south balcony (y = 24.4)
        // and serve the two upper tower floors up to topFloorElevation (42.2).
        let radarTop = MapElevationConstants.radarGroundHeight + (2.0 * MapElevationConstants.radarFloorHeight)
        return [
            CampusStaircase(
                code: "11",
                campus: .cs2,
                buildingID: "toaG",
                position: MapPoint2D(x: 467.5, y: 832.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 7,
                    flightCount: 7,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 7.0 * fh
                )
            ),
            CampusStaircase(
                code: "12",
                campus: .cs2,
                buildingID: "toaG",
                position: MapPoint2D(x: 280.5, y: 833.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 7,
                    flightCount: 7,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 7.0 * fh
                )
            ),
            CampusStaircase(
                code: "13",
                campus: .cs2,
                buildingID: "toaG",
                position: MapPoint2D(x: 631.5, y: 834.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 7,
                    flightCount: 7,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 7.0 * fh
                )
            ),
            CampusStaircase(
                code: "14",
                campus: .cs2,
                buildingID: "toaK",
                position: MapPoint2D(x: 751.0, y: 843.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 5,
                    flightCount: 5,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 5.0 * fh
                )
            ),
            CampusStaircase(
                code: "15",
                campus: .cs2,
                buildingID: "toaK",
                position: MapPoint2D(x: 774.0, y: 919.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 90.0,
                    servedFloors: 5,
                    flightCount: 5,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 5.0 * fh
                )
            ),
            CampusStaircase(
                code: "16",
                campus: .cs2,
                buildingID: "toaH",
                position: MapPoint2D(x: 646.0, y: 1091.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 2,
                    flightCount: 2,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 2.0 * fh
                )
            ),
            CampusStaircase(
                code: "17",
                campus: .cs2,
                buildingID: "radar1",
                position: MapPoint2D(x: 271.0, y: 951.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    width: 9.0,
                    depth: 5.5,
                    servedFloors: 3,
                    flightCount: 4,
                    isIndoor: false,
                    hasRooftopBulkhead: false,
                    hasOutdoorCanopy: true,
                    topElevation: radarTop
                )
            ),
            CampusStaircase(
                code: "18",
                campus: .cs2,
                buildingID: "radar2",
                position: MapPoint2D(x: 678.0, y: 951.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    width: 9.0,
                    depth: 5.5,
                    servedFloors: 3,
                    flightCount: 4,
                    isIndoor: false,
                    hasRooftopBulkhead: false,
                    hasOutdoorCanopy: true,
                    topElevation: radarTop
                )
            ),
        ]
    }()

    public static let wcs: [CampusWC] = [
        CampusWC(id: "cs2-wc-1", campus: .cs2, position: MapPoint2D(x: 250.0, y: 825.0), buildingID: "toaG"),
        CampusWC(id: "cs2-wc-2", campus: .cs2, position: MapPoint2D(x: 655.0, y: 825.0), buildingID: "toaG"),
        CampusWC(id: "cs2-wc-3", campus: .cs2, position: MapPoint2D(x: 812.5, y: 812.5), buildingID: "toaK"),
        CampusWC(id: "cs2-wc-4", campus: .cs2, position: MapPoint2D(x: 547.5, y: 1171.0), buildingID: "toaH"),
        CampusWC(id: "cs2-wc-5", campus: .cs2, position: MapPoint2D(x: 618.5, y: 1171.0), buildingID: "toaH"),
    ]
}
