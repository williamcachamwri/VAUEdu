import Foundation

public enum Campus1Catalog: Sendable {
    public static let latitude: Double = 10.79995
    public static let longitude: Double = 106.67448

    public static let info = CampusInfo(
        id: .cs1,
        name: "Cơ sở 1",
        address: "104 Nguyễn Văn Trỗi, Phường Phú Nhuận, TP. Hồ Chí Minh",
        streetContext: "Đường Nguyễn Trọng Tuyển – Đường Nguyễn Văn Trỗi",
        viewBox: MapViewBox(x: 430.0, y: 35.0, width: 510.0, height: 690.0),
        boundary: [
            MapPoint2D(x: 542.5, y: 67.5),
            MapPoint2D(x: 924.0, y: 91.0),
            MapPoint2D(x: 916.0, y: 360.0),
            MapPoint2D(x: 900.0, y: 642.5),
            MapPoint2D(x: 875.0, y: 645.0),
            MapPoint2D(x: 860.0, y: 697.5),
            MapPoint2D(x: 796.5, y: 599.0),
            MapPoint2D(x: 750.0, y: 617.5),
            MapPoint2D(x: 619.0, y: 545.0),
            MapPoint2D(x: 541.5, y: 676.0),
            MapPoint2D(x: 464.0, y: 627.5),
            MapPoint2D(x: 525.0, y: 360.0),
        ],
        greenZones: [
            CampusGreenZone(
                id: "cs1-court",
                campus: .cs1,
                polygon: [
                    MapPoint2D(x: 706.5, y: 189.0),
                    MapPoint2D(x: 795.0, y: 193.5),
                    MapPoint2D(x: 790.0, y: 366.0),
                    MapPoint2D(x: 699.0, y: 363.5),
                ],
                isCourt: true,
                courtBoundary: [
                    MapPoint2D(x: 716.0, y: 200.0),
                    MapPoint2D(x: 785.0, y: 203.0),
                    MapPoint2D(x: 781.0, y: 355.0),
                    MapPoint2D(x: 709.0, y: 352.0),
                ],
                courtLines: [
                    MapLineSegment2D(
                        start: MapPoint2D(x: 701.0, y: 277.0),
                        end: MapPoint2D(x: 793.0, y: 281.0)
                    ),
                    MapLineSegment2D(
                        start: MapPoint2D(x: 748.0, y: 201.0),
                        end: MapPoint2D(x: 745.0, y: 354.0)
                    ),
                ]
            ),
        ],
        trees: [
            CampusTree(id: "cs1-tree-1", campus: .cs1, position: MapPoint2D(x: 647.5, y: 182.5), radius: 28.0),
            CampusTree(id: "cs1-tree-2", campus: .cs1, position: MapPoint2D(x: 650.0, y: 245.0), radius: 30.0),
            CampusTree(id: "cs1-tree-3", campus: .cs1, position: MapPoint2D(x: 640.0, y: 307.5), radius: 28.0),
            CampusTree(id: "cs1-tree-4", campus: .cs1, position: MapPoint2D(x: 640.0, y: 365.0), radius: 27.0),
            CampusTree(id: "cs1-tree-5", campus: .cs1, position: MapPoint2D(x: 794.0, y: 192.5), radius: 27.0),
            CampusTree(id: "cs1-tree-6", campus: .cs1, position: MapPoint2D(x: 791.5, y: 255.0), radius: 28.0),
            CampusTree(id: "cs1-tree-7", campus: .cs1, position: MapPoint2D(x: 790.0, y: 322.5), radius: 27.0),
            CampusTree(id: "cs1-tree-8", campus: .cs1, position: MapPoint2D(x: 790.0, y: 377.5), radius: 26.0),
        ],
        roadLabels: [
            CampusRoadLabel(
                id: "cs1-road-ntt",
                campus: .cs1,
                text: "ĐƯỜNG NGUYỄN TRỌNG TUYỂN",
                position: MapPoint2D(x: 725.0, y: 58.0),
                rotationDegrees: 3.0
            ),
            CampusRoadLabel(
                id: "cs1-road-nvt",
                campus: .cs1,
                text: "ĐƯỜNG NGUYỄN VĂN TRỖI",
                position: MapPoint2D(x: 445.0, y: 665.0),
                rotationDegrees: 35.0
            ),
        ],
        latitude: latitude,
        longitude: longitude
    )

    public static let gates: [CampusGate] = [
        CampusGate(
            id: "cong-nvt",
            campus: .cs1,
            pinCode: "01",
            name: "Cổng vào – đường Nguyễn Văn Trỗi",
            shortName: "Cổng Nguyễn Văn Trỗi",
            position: MapPoint2D(x: 514.0, y: 672.0),
            entryArrowStart: MapPoint2D(x: 523.0, y: 660.0),
            entryArrowEnd: MapPoint2D(x: 533.0, y: 646.0),
            note: "Cổng phía tây nam Cơ sở 1, gần Tòa nhà A (cầu thang 04).",
            isDefaultOrigin: true,
            latitude: 10.79955,
            longitude: 106.67418
        ),
        CampusGate(
            id: "cong-ntt",
            campus: .cs1,
            pinCode: "01",
            name: "Cổng vào – đường Nguyễn Trọng Tuyển",
            shortName: "Cổng Nguyễn Trọng Tuyển",
            position: MapPoint2D(x: 740.0, y: 67.5),
            entryArrowStart: MapPoint2D(x: 740.0, y: 80.0),
            entryArrowEnd: MapPoint2D(x: 740.0, y: 92.0),
            note: "Cổng phía bắc Cơ sở 1, đi vào lối giữa hai khối Tòa nhà C.",
            isDefaultOrigin: false,
            latitude: 10.80045,
            longitude: 106.67472
        ),
    ]

    public static let buildings: [CampusBuilding] = [
        CampusBuilding(
            id: "toaC",
            campus: .cs1,
            name: "Tòa nhà C",
            shortCode: "C",
            imageAssetID: "Toa_nha_C",
            scaleDescription: "1 trệt + 2 lầu",
            description: "Tòa nhà C gồm hai khối sát đường Nguyễn Trọng Tuyển, hai bên lối vào cổng 01.",
            blocks: [
                BuildingBlockSpec(
                    name: "Khối tây Tòa C",
                    polygon: [
                        MapPoint2D(x: 546.0, y: 86.0),
                        MapPoint2D(x: 728.5, y: 93.5),
                        MapPoint2D(x: 725.0, y: 160.0),
                        MapPoint2D(x: 543.5, y: 151.5),
                    ],
                    floorCount: 3
                ),
                BuildingBlockSpec(
                    name: "Khối đông Tòa C",
                    polygon: [
                        MapPoint2D(x: 749.0, y: 95.0),
                        MapPoint2D(x: 908.5, y: 102.5),
                        MapPoint2D(x: 905.0, y: 167.5),
                        MapPoint2D(x: 746.5, y: 160.0),
                    ],
                    floorCount: 3
                ),
            ],
            skybridges: [
                BuildingBlockSpec(
                    name: "Lối cổng – nối 2 khối C",
                    polygon: [
                        MapPoint2D(x: 728.5, y: 93.5),
                        MapPoint2D(x: 749.0, y: 95.0),
                        MapPoint2D(x: 746.5, y: 160.0),
                        MapPoint2D(x: 725.0, y: 160.0),
                    ],
                    floorCount: 3,
                    baseFloor: 1,
                    barrelArch: BuildingArchSpec(
                        frontStart: MapPoint2D(x: 728.5, y: 93.5),
                        frontEnd: MapPoint2D(x: 749.0, y: 95.0),
                        backStart: MapPoint2D(x: 746.5, y: 160.0),
                        backEnd: MapPoint2D(x: 725.0, y: 160.0),
                        springHeight: 2.5
                    ),
                    isSkybridge: true
                ),
            ],
            stairIDs: ["09"],
            labels: [
                BuildingLabelSpec(text: "TÒA NHÀ C", position: MapPoint2D(x: 631.5, y: 100.0)),
                BuildingLabelSpec(text: "TÒA NHÀ C", position: MapPoint2D(x: 828.5, y: 108.0)),
            ]
        ),
        CampusBuilding(
            id: "toaB",
            campus: .cs1,
            name: "Tòa nhà B",
            shortCode: "B",
            imageAssetID: "Toa_nha_B",
            scaleDescription: "1 trệt + 3 lầu",
            description: "Tòa nhà B nằm phía tây sân trung tâm.",
            blocks: [
                BuildingBlockSpec(
                    polygon: [
                        MapPoint2D(x: 541.5, y: 164.0),
                        MapPoint2D(x: 617.5, y: 167.5),
                        MapPoint2D(x: 609.0, y: 376.0),
                        MapPoint2D(x: 532.5, y: 373.5),
                    ],
                    floorCount: 4
                ),
            ],
            stairIDs: ["08"],
            labels: [
                BuildingLabelSpec(text: "TÒA NHÀ B", position: MapPoint2D(x: 578.5, y: 175.0)),
            ]
        ),
        CampusBuilding(
            id: "toaD",
            campus: .cs1,
            name: "Tòa nhà D",
            shortCode: "D",
            imageAssetID: "Toa_nha_D",
            scaleDescription: "1 trệt + 3 lầu",
            description: "Tòa nhà D nằm phía đông sân trung tâm.",
            blocks: [
                BuildingBlockSpec(
                    polygon: [
                        MapPoint2D(x: 826.5, y: 179.0),
                        MapPoint2D(x: 898.5, y: 182.5),
                        MapPoint2D(x: 890.0, y: 387.5),
                        MapPoint2D(x: 816.5, y: 382.5),
                    ],
                    floorCount: 4
                ),
            ],
            stairIDs: ["07"],
            labels: [
                BuildingLabelSpec(text: "TÒA NHÀ D", position: MapPoint2D(x: 861.0, y: 191.0)),
            ]
        ),
        CampusBuilding(
            id: "toaA",
            campus: .cs1,
            name: "Tòa nhà A",
            shortCode: "A",
            imageAssetID: "Toa_nha_A",
            scaleDescription: "Khối chính & khối giữa: 1 trệt + 3 lầu + sân thượng · Dãy phía tây (A113–A114, cầu thang 04, 05): 1 trệt + 1 lầu · Khối A106 (dãy phía đông, cầu thang 03, 06): 1 trệt + 1 lầu, lầu 1 nối với lầu 1 khối chính",
            description: "Tòa nhà A gồm nhiều khối ở phía nam Cơ sở 1: Phòng Đào tạo, Phòng Tài chính, Bộ phận Công tác sinh viên, Bộ phận Tuyển sinh và các phòng máy.",
            blocks: [
                BuildingBlockSpec(
                    name: "Dãy phía tây",
                    polygon: [
                        MapPoint2D(x: 517.5, y: 375.0),
                        MapPoint2D(x: 570.0, y: 377.5),
                        MapPoint2D(x: 550.0, y: 508.5),
                        MapPoint2D(x: 494.0, y: 505.0),
                    ],
                    floorCount: 2
                ),
                BuildingBlockSpec(
                    name: "Dãy phía tây – trệt để trống (nhà xe giảng viên)",
                    polygon: [
                        MapPoint2D(x: 492.5, y: 519.0),
                        MapPoint2D(x: 549.0, y: 520.0),
                        MapPoint2D(x: 522.5, y: 619.0),
                        MapPoint2D(x: 471.0, y: 629.0),
                    ],
                    floorCount: 2,
                    baseFloor: 1,
                    autoGenerateColumns: true,
                    corePosition: MapPoint2D(x: 526.0, y: 530.0)
                ),
                BuildingBlockSpec(
                    name: "Khối giữa",
                    polygon: [
                        MapPoint2D(x: 577.5, y: 410.0),
                        MapPoint2D(x: 662.5, y: 414.0),
                        MapPoint2D(x: 647.5, y: 502.5),
                        MapPoint2D(x: 568.5, y: 491.0),
                    ],
                    floorCount: 4,
                    hasTerrace: true,
                    recessedGroundPolygon: [
                        MapPoint2D(x: 577.5, y: 410.0),
                        MapPoint2D(x: 662.5, y: 414.0),
                        MapPoint2D(x: 652.5, y: 473.0),
                        MapPoint2D(x: 571.5, y: 464.0),
                    ],
                    columns: [
                        MapPoint2D(x: 568.5, y: 491.0),
                        MapPoint2D(x: 595.0, y: 494.8),
                        MapPoint2D(x: 621.0, y: 498.6),
                        MapPoint2D(x: 647.5, y: 502.5),
                    ]
                ),
                BuildingBlockSpec(
                    name: "Khối chính",
                    polygon: [
                        MapPoint2D(x: 680.0, y: 415.0),
                        MapPoint2D(x: 851.0, y: 421.0),
                        MapPoint2D(x: 849.0, y: 503.4),
                        MapPoint2D(x: 752.5, y: 507.5),
                        MapPoint2D(x: 745.0, y: 539.0),
                        MapPoint2D(x: 674.0, y: 537.5),
                        MapPoint2D(x: 671.0, y: 505.0),
                        MapPoint2D(x: 665.0, y: 505.0),
                    ],
                    floorCount: 4,
                    hasTerrace: true,
                    recessedGroundPolygon: [
                        MapPoint2D(x: 680.0, y: 415.0),
                        MapPoint2D(x: 851.0, y: 421.0),
                        MapPoint2D(x: 849.0, y: 503.4),
                        MapPoint2D(x: 752.5, y: 507.5),
                        MapPoint2D(x: 671.0, y: 505.0),
                        MapPoint2D(x: 665.0, y: 505.0),
                    ],
                    columns: [
                        MapPoint2D(x: 745.0, y: 539.0),
                        MapPoint2D(x: 721.3, y: 538.5),
                        MapPoint2D(x: 697.6, y: 538.0),
                        MapPoint2D(x: 674.0, y: 537.5),
                    ]
                ),
                BuildingBlockSpec(
                    name: "Khối A106",
                    polygon: [
                        MapPoint2D(x: 851.0, y: 395.0),
                        MapPoint2D(x: 903.0, y: 397.0),
                        MapPoint2D(x: 902.0, y: 500.0),
                        MapPoint2D(x: 849.0, y: 503.4),
                        MapPoint2D(x: 851.0, y: 421.0),
                    ],
                    floorCount: 2
                ),
            ],
            skybridges: [
                BuildingBlockSpec(
                    name: "Nối dãy phía tây",
                    polygon: [
                        MapPoint2D(x: 494.0, y: 505.0),
                        MapPoint2D(x: 550.0, y: 508.5),
                        MapPoint2D(x: 549.0, y: 520.0),
                        MapPoint2D(x: 492.5, y: 519.0),
                    ],
                    floorCount: 2,
                    baseFloor: 1,
                    isSkybridge: true
                ),
                BuildingBlockSpec(
                    name: "Nối khối giữa – khối chính",
                    polygon: [
                        MapPoint2D(x: 662.5, y: 414.0),
                        MapPoint2D(x: 680.0, y: 415.0),
                        MapPoint2D(x: 665.0, y: 505.0),
                        MapPoint2D(x: 647.5, y: 502.5),
                    ],
                    floorCount: 4,
                    baseFloor: 1,
                    hasTerrace: true,
                    isSkybridge: true
                ),
                BuildingBlockSpec(
                    name: "Nối dãy phía tây – khối giữa (lầu 1)",
                    polygon: [
                        MapPoint2D(x: 565.0, y: 410.0),
                        MapPoint2D(x: 577.5, y: 410.0),
                        MapPoint2D(x: 568.5, y: 491.0),
                        MapPoint2D(x: 552.7, y: 491.0),
                    ],
                    floorCount: 2,
                    baseFloor: 1,
                    isSkybridge: true
                ),
            ],
            stairIDs: ["02", "03", "04", "05", "06"],
            labels: [
                BuildingLabelSpec(text: "TÒA NHÀ A", position: MapPoint2D(x: 522.0, y: 514.0)),
                BuildingLabelSpec(text: "TÒA NHÀ A", position: MapPoint2D(x: 711.0, y: 514.0)),
            ]
        ),
        CampusBuilding(
            id: "toaE",
            campus: .cs1,
            name: "Tòa nhà E",
            shortCode: "E",
            imageAssetID: "Toa_nha_E",
            scaleDescription: "1 trệt + 3 lầu",
            description: "Tòa nhà E nằm ở góc đông nam Cơ sở 1, nối tiếp dãy phía đông của Tòa nhà A.",
            blocks: [
                BuildingBlockSpec(
                    polygon: [
                        MapPoint2D(x: 846.0, y: 503.5),
                        MapPoint2D(x: 902.0, y: 500.0),
                        MapPoint2D(x: 901.0, y: 642.5),
                        MapPoint2D(x: 841.0, y: 632.5),
                    ],
                    floorCount: 4
                ),
            ],
            stairIDs: ["10"],
            labels: [
                BuildingLabelSpec(text: "TÒA NHÀ E", position: MapPoint2D(x: 870.0, y: 628.0)),
            ]
        ),
    ]

    public static let stairs: [CampusStaircase] = {
        let fh = MapElevationConstants.floorHeight
        return [
            CampusStaircase(
                code: "02",
                campus: .cs1,
                buildingID: "toaA",
                position: MapPoint2D(x: 715.0, y: 447.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 4,
                    flightCount: 4,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 4.0 * fh
                )
            ),
            CampusStaircase(
                code: "03",
                campus: .cs1,
                buildingID: "toaA",
                position: MapPoint2D(x: 838.0, y: 454.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 90.0,
                    servedFloors: 4,
                    flightCount: 4,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 4.0 * fh
                )
            ),
            CampusStaircase(
                code: "04",
                campus: .cs1,
                buildingID: "toaA",
                position: MapPoint2D(x: 526.0, y: 530.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 75.0,
                    servedFloors: 2,
                    flightCount: 2,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 2.0 * fh
                )
            ),
            CampusStaircase(
                code: "05",
                campus: .cs1,
                buildingID: "toaA",
                position: MapPoint2D(x: 570.5, y: 395.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 99.0,
                    servedFloors: 2,
                    flightCount: 1,
                    isIndoor: false,
                    hasRooftopBulkhead: false,
                    hasOutdoorCanopy: true,
                    topElevation: 1.0 * fh
                )
            ),
            CampusStaircase(
                code: "06",
                campus: .cs1,
                buildingID: "toaA",
                position: MapPoint2D(x: 848.0, y: 405.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 90.0,
                    servedFloors: 2,
                    flightCount: 1,
                    isIndoor: false,
                    hasRooftopBulkhead: false,
                    hasOutdoorCanopy: true,
                    topElevation: 1.0 * fh
                )
            ),
            CampusStaircase(
                code: "07",
                campus: .cs1,
                buildingID: "toaD",
                position: MapPoint2D(x: 856.5, y: 278.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 90.0,
                    servedFloors: 4,
                    flightCount: 4,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 4.0 * fh
                )
            ),
            CampusStaircase(
                code: "08",
                campus: .cs1,
                buildingID: "toaB",
                position: MapPoint2D(x: 579.0, y: 278.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 90.0,
                    servedFloors: 4,
                    flightCount: 4,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 4.0 * fh
                )
            ),
            CampusStaircase(
                code: "09",
                campus: .cs1,
                buildingID: "toaC",
                position: MapPoint2D(x: 707.5, y: 112.5),
                shaft: StairShaftSpec(
                    rotationDegrees: 0.0,
                    servedFloors: 3,
                    flightCount: 3,
                    isIndoor: true,
                    hasRooftopBulkhead: true,
                    hasOutdoorCanopy: false,
                    topElevation: 3.0 * fh
                )
            ),
            CampusStaircase(
                code: "10",
                campus: .cs1,
                buildingID: "toaE",
                position: MapPoint2D(x: 838.0, y: 620.0),
                shaft: StairShaftSpec(
                    rotationDegrees: 92.0,
                    servedFloors: 4,
                    flightCount: 3,
                    isIndoor: false,
                    hasRooftopBulkhead: false,
                    hasOutdoorCanopy: true,
                    topElevation: 3.0 * fh
                )
            ),
        ]
    }()

    public static let wcs: [CampusWC] = [
        CampusWC(id: "cs1-wc-1", campus: .cs1, position: MapPoint2D(x: 586.0, y: 184.0), buildingID: "toaB"),
        CampusWC(id: "cs1-wc-2", campus: .cs1, position: MapPoint2D(x: 549.0, y: 277.5), buildingID: "toaB"),
        CampusWC(id: "cs1-wc-3", campus: .cs1, position: MapPoint2D(x: 565.0, y: 367.5), buildingID: "toaB"),
        CampusWC(id: "cs1-wc-4", campus: .cs1, position: MapPoint2D(x: 881.0, y: 281.0), buildingID: "toaD"),
        CampusWC(id: "cs1-wc-5", campus: .cs1, position: MapPoint2D(x: 893.0, y: 403.0), buildingID: "toaA"),
        CampusWC(id: "cs1-wc-6", campus: .cs1, position: MapPoint2D(x: 860.0, y: 418.5), buildingID: "toaA"),
        CampusWC(id: "cs1-wc-7", campus: .cs1, position: MapPoint2D(x: 873.0, y: 496.0), buildingID: "toaA"),
        CampusWC(id: "cs1-wc-8", campus: .cs1, position: MapPoint2D(x: 502.0, y: 526.5), buildingID: "toaA"),
    ]
}
