import Testing
@testable import NamusKitAPI

struct HTTPMethodTests {
    @Test(arguments: [HTTPMethod.get, .head, .options])
    func readingMethodsAreSafeAndIdempotent(method: HTTPMethod) {
        #expect(method.isSafe)
        #expect(method.isIdempotent)
    }

    @Test(arguments: [HTTPMethod.put, .delete])
    func replacingAndDeletingAreIdempotentWrites(method: HTTPMethod) {
        #expect(method.isSafe == false)
        #expect(method.isIdempotent)
    }

    /// Method names are case-sensitive, and a method the kit doesn't know is never assumed harmless to repeat.
    @Test(arguments: [HTTPMethod.post, .patch, HTTPMethod(rawValue: "PROPFIND"), HTTPMethod(rawValue: "get")])
    func otherMethodsAreNeitherSafeNorIdempotent(method: HTTPMethod) {
        #expect(method.isSafe == false)
        #expect(method.isIdempotent == false)
    }

    @Test func aMethodIsItsName() {
        #expect(HTTPMethod.patch.rawValue == "PATCH")
        #expect(HTTPMethod(rawValue: "PROPFIND").description == "PROPFIND")
        #expect(HTTPMethod(rawValue: "GET") == .get)
    }
}
