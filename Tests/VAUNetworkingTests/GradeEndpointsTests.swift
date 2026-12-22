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
}
