import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("GradeEndpoints")
struct GradeEndpointsTests {
    @Test func decodesVietnameseGradeKeysAndStringifiedDecimals() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = GradeEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "statusCode": 200,
          "success": true,
          "data": {
            "diemTBTinChiTichLuy": "3.46",
            "diemTBHocLucTichLuy": "8,38",
            "soTCTichLuy": "92",
            "soTCDangKy": 95,
            "soTCKhongDat": 0,
            "xepLoaiTichLuy": "Gioi",
            "semesters": [
              {
                "semesterId": "20261",
                "tenDot": "HK1 (2026 - 2027)",
                "namHoc": "2026 - 2027",
                "diemTBTinChi": "3.65",
                "diemTBHocLuc": "8.68",
                "stcDangKyHocKy": 15,
                "stcDatHocKy": 15,
                "soDiemRenLuyen": "92",
                "xepLoaiDiemRenLuyen": "Xuat sac",
                "courses": [
                  {
                    "maLopHocPhan": "010100420101",
                    "tenMonHoc": "Kien truc he thong hang khong",
                    "soTinChi": "3",
                    "diemTuHoc": "9.0",
                    "diemGiuaKy1": "8.5",
                    "diemTBThuongKy": "8.8",
                    "diemThi": "8.7",
                    "diemTongKet": "8.8",
                    "diemTinChi": "4.0",
                    "diemChu": "A",
                    "isDat": true
                  }
                ]
              }
            ]
          }
        }
        """)

        let transcript = try await endpoints.fetchAcademicTranscript()
        #expect(transcript.overview.cumulativeGPA4 == 3.46)
        #expect(transcript.overview.cumulativeGPA10 == 8.38)
        #expect(transcript.overview.cumulativeCredits == 92)
        #expect(transcript.semesters.count == 1)
        #expect(transcript.semesters[0].conductScore == 92)
        #expect(transcript.semesters[0].courses[0].totalScore10 == 8.8)
        #expect(transcript.semesters[0].courses[0].letterGrade == "A")

        let requests = await mock.requests()
        #expect(requests.count == 1)
        #expect(requests[0].url.host == "portal.vau.edu.vn")
        #expect(requests[0].url.path == "/api/academic/results")
    }

    @Test func decodesLiveVAUKestrelFlatDiemsTongKetDotAndStcKeys() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = GradeEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "canDat": 145,
          "dat": 68,
          "thieu": 77,
          "diems": [
            {
              "tenDot": "HK1 (2025 - 2026)",
              "maLopHocPhan": "010100112201",
              "tenMonHoc": "An toan hang khong",
              "stc": 3,
              "diemTuHoc": 8.5,
              "diemGiuaKy1": 8.0,
              "diemTBThuongKy": 8.2,
              "diemThi": 9.0,
              "diemTongKet": 8.7,
              "diemTinChi": 4.0,
              "diemChu": "A",
              "xepLoai": "Gioi",
              "isDat": true,
              "isNganh2": false,
              "tenKhoa": "Khoa Ky thuat hang khong"
            }
          ],
          "tongKetDot": [
            {
              "tenDot": "HK1 (2025 - 2026)",
              "diemTBTinChi": 3.62,
              "diemTBTinChiTichLuy": 3.51,
              "diemTBHocLuc": 8.55,
              "diemTBHocLucTichLuy": 8.42,
              "stcDangKyHocKy": 18,
              "stcDatHocKy": 18,
              "soTCTichLuy": 68,
              "soTCKhongDat": 2,
              "soDiemRenLuyen": 90,
              "xepLoaiDiemRenLuyen": "Xuat sac",
              "xepLoaiHocLuc": "Gioi",
              "xepLoaiHocLucTichLuy": "Gioi"
            }
          ]
        }
        """)

        let transcript = try await endpoints.fetchAcademicTranscript()
        #expect(transcript.overview.cumulativeGPA4 == 3.51)
        #expect(transcript.overview.cumulativeGPA10 == 8.42)
        #expect(transcript.overview.cumulativeCredits == 68)
        #expect(transcript.overview.requiredCredits == 145)
        #expect(transcript.overview.debtCredits == 2)
        #expect(transcript.overview.academicRank == "Gioi")
        #expect(transcript.semesters.count == 1)
        #expect(transcript.semesters[0].semesterName == "HK1 (2025 - 2026)")
        #expect(transcript.semesters[0].semesterGPA4 == 3.62)
        #expect(transcript.semesters[0].conductScore == 90)
        #expect(transcript.semesters[0].courses.count == 1)
        #expect(transcript.semesters[0].courses[0].credits == 3)
        #expect(transcript.semesters[0].courses[0].letterGrade == "A")
    }

    @Test func decodesGroupedSemestersWithNestedDiemsAndTongKetDotObject() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = GradeEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "statusCode": 200,
          "data": {
            "overview": {
              "canDat": 130,
              "dat": 42,
              "thieu": 88
            },
            "semesters": [
              {
                "hocKy": "HK2 (2025 - 2026)",
                "tongKetDot": {
                  "diemTBTinChi": 3.4,
                  "diemTBTinChiTichLuy": 3.35,
                  "diemTBHocLuc": 8.1,
                  "diemTBHocLucTichLuy": 8.05,
                  "stcDangKyHocKy": 15,
                  "stcDatHocKy": 15,
                  "soTCTichLuy": 42,
                  "soTCKhongDat": 0,
                  "soDiemRenLuyen": 86,
                  "xepLoaiDiemRenLuyen": "Tot",
                  "xepLoaiHocLuc": "Gioi",
                  "xepLoaiHocLucTichLuy": "Gioi"
                },
                "diems": [
                  {
                    "MaLopHocPhan": "01020033",
                    "TenMonHoc": "Khi dong luc hoc",
                    "Stc": 4,
                    "DiemTongKet": 8.4,
                    "DiemTinChi": 3.5,
                    "DiemChu": "B+",
                    "IsDat": true
                  }
                ]
              }
            ]
          }
        }
        """)

        let transcript = try await endpoints.fetchAcademicTranscript()
        #expect(transcript.overview.cumulativeGPA4 == 3.35)
        #expect(transcript.overview.cumulativeCredits == 42)
        #expect(transcript.overview.requiredCredits == 130)
        #expect(transcript.overview.academicRank == "Gioi")
        #expect(transcript.semesters.count == 1)
        #expect(transcript.semesters[0].semesterGPA4 == 3.4)
        #expect(transcript.semesters[0].conductScore == 86)
        #expect(transcript.semesters[0].courses.count == 1)
        #expect(transcript.semesters[0].courses[0].credits == 4)
        #expect(transcript.semesters[0].courses[0].subjectName == "Khi dong luc hoc")
    }
}
