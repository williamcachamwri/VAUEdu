import Foundation
import Testing
import VAUCore
import VAUCrypto

@Suite("JWTDecoder")
struct JWTDecoderTests {
    @Test func dualRoleStaffAndStudentResolvesToStaff() throws {
        let token = makeUnsignedJWT([
            "sub": "user-42",
            "realm_access": ["roles": ["Student", "STAFF"]],
            "user_source": "edu",
        ])

        let claims = try JWTDecoder.decode(token)
        let role = try JWTDecoder.resolveRole(payloadUserType: nil, claims: claims)
        #expect(role == .staff)
    }

    @Test func dualRoleTeacherAndStudentResolvesToStaff() throws {
        let token = makeUnsignedJWT([
            "sub": "user-43",
            "realm_access": ["roles": ["student", "teacher"]],
        ])

        let claims = try JWTDecoder.decode(token)
        let role = try JWTDecoder.resolveRole(payloadUserType: nil, claims: claims)
        #expect(role == .staff)
    }

    @Test func explicitUserTypeTakesPrecedenceOverRealmRoles() throws {
        let token = makeUnsignedJWT([
            "sub": "2254810128",
            "realm_access": ["roles": ["staff"]],
        ])

        let claims = try JWTDecoder.decode(token)
        let role = try JWTDecoder.resolveRole(payloadUserType: "student", claims: claims)
        #expect(role == .student)

        #expect(throws: JWTError.unknownUserRole("guest")) {
            try JWTDecoder.resolveRole(payloadUserType: "guest", claims: claims)
        }
    }

    @Test func userSourceFallbackHandlesEduAndHrmAndUnknown() throws {
        let eduClaims = try JWTDecoder.decode(makeUnsignedJWT(["sub": "s1", "user_source": "EDU"]))
        #expect(try JWTDecoder.resolveRole(claims: eduClaims) == .student)

        let hrmClaims = try JWTDecoder.decode(makeUnsignedJWT(["sub": "t1", "user_source": "hrm"]))
        #expect(try JWTDecoder.resolveRole(claims: hrmClaims) == .staff)

        let missingClaims = try JWTDecoder.decode(makeUnsignedJWT(["sub": "u1"]))
        #expect(throws: JWTError.unknownUserRole(nil)) {
            try JWTDecoder.resolveRole(claims: missingClaims)
        }
    }

    @Test func verifiesIDTokenNonce() throws {
        let idToken = makeUnsignedJWT(["sub": "s1", "nonce": "nonce-abc-123"])
        try JWTDecoder.verifyNonce("nonce-abc-123", in: idToken)

        #expect(throws: JWTError.nonceMismatch) {
            try JWTDecoder.verifyNonce("different-nonce", in: idToken)
        }

        let noNonceToken = makeUnsignedJWT(["sub": "s1"])
        #expect(throws: JWTError.missingNonce) {
            try JWTDecoder.verifyNonce("nonce-abc-123", in: noNonceToken)
        }
    }

    @Test func resolvesStudentIdentityUsingObservedKeyPrecedence() throws {
        let token = makeUnsignedJWT([
            "sub": "acc-9001",
            "preferred_username": "2254810128",
            "name": "Nguyen Minh Khang",
            "email": "2254810128@vau.edu.vn",
            "sid": "jwt-sid-1",
            "realm_access": ["roles": ["student"]],
        ])

        let identity = try JWTDecoder.resolveStudentIdentity(
            from: token,
            role: .student,
            fallbackSessionID: "  override-sid  "
        )
        #expect(identity.accountID == "acc-9001")
        #expect(identity.studentCode == "2254810128")
        #expect(identity.fullName == "Nguyen Minh Khang")
        #expect(identity.email == "2254810128@vau.edu.vn")
        #expect(identity.sessionID == "override-sid")
    }

    @Test func rejectsMalformedJWTAndMissingAccountID() throws {
        #expect(throws: JWTError.malformedToken) {
            try JWTDecoder.decode("only.two")
        }
        #expect(throws: JWTError.invalidBase64Payload) {
            try JWTDecoder.decode("hdr.@@@.sig")
        }

        let emptyClaimsToken = makeUnsignedJWT(["email": "anon@vau.edu.vn"])
        #expect(throws: JWTError.missingAccountID) {
            try JWTDecoder.resolveStudentIdentity(from: emptyClaimsToken, role: .student)
        }
    }

    private func makeUnsignedJWT(_ payload: [String: Any]) -> String {
        let headerData = try! JSONSerialization.data(withJSONObject: ["alg": "none", "typ": "JWT"])
        let payloadData = try! JSONSerialization.data(withJSONObject: payload)
        return "\(Base64URL.encode(headerData)).\(Base64URL.encode(payloadData)).sig"
    }
}
