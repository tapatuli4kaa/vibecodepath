import XCTest
@testable import PasscodeCore

final class PasscodeAccessGroupTests: XCTestCase {
    private let appGroup = "group.com.telepath.app"
    private let privateGroup = "TEAM.com.telepath.app"

    func testSharedStorageUsesSharedCredentialsByDefault() throws {
        let environment = PasscodeEnvironment()
        try environment.configure(PasscodeConfiguration(appGroupIdentifier: self.appGroup, processRole: .mainApp), privateAccessGroup: { self.privateGroup })
        XCTAssertEqual(try environment.sharedAccessGroup(), self.appGroup)
        XCTAssertEqual(try environment.privateAccessGroup(), self.privateGroup)
    }

    func testPrivateStorageUsesValidatedPrivateGroupForBothQueries() throws {
        let environment = PasscodeEnvironment()
        let configuration = PasscodeConfiguration(appGroupIdentifier: self.appGroup, processRole: .mainApp, usePrivateKeychain: true)
        try environment.configure(configuration, privateAccessGroup: { self.privateGroup })
        XCTAssertEqual(try environment.sharedAccessGroup(), self.privateGroup)
        XCTAssertEqual(try environment.privateAccessGroup(), self.privateGroup)

        let unavailable = PasscodeEnvironment()
        try unavailable.configure(configuration, privateAccessGroup: { nil })
        XCTAssertThrowsError(try unavailable.sharedAccessGroup())
    }

    func testExtensionsCannotSelectPrivateStorage() throws {
        let environment = PasscodeEnvironment()
        XCTAssertThrowsError(try environment.configure(PasscodeConfiguration(appGroupIdentifier: self.appGroup, processRole: .appExtension, usePrivateKeychain: true)))
        try environment.configure(PasscodeConfiguration(appGroupIdentifier: self.appGroup, processRole: .appExtension))
        XCTAssertEqual(try environment.sharedAccessGroup(), self.appGroup)
        XCTAssertThrowsError(try environment.privateAccessGroup())
    }
}
