import XCTest
@testable import DephxKit

final class OpenAIScriptureClientTests: XCTestCase {
    private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
        static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private func makeClient() -> OpenAIScriptureClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return OpenAIScriptureClient(session: URLSession(configuration: config))
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
    }

    private func chatResponse(jsonContent: String, status: Int = 200) throws -> (HTTPURLResponse, Data) {
        let envelope: [String: Any] = [
            "choices": [["message": ["content": jsonContent]]]
        ]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let response = HTTPURLResponse(url: URL(string: "https://api.openai.com/v1/chat/completions")!,
                                       statusCode: status, httpVersion: nil, headerFields: nil)!
        return (response, data)
    }

    func testAnalyzeVerifiesMultiplePrimaryVersesAndStripsHallucinatedCitations() async throws {
        let content = """
        {
          "action": "new_insight",
          "theological_point": "God's law exposes sin while Christ's sacrifice brings redemption and healing.",
          "reason": "",
          "translation_code": "",
          "target_reference": "",
          "triggered_by": "By His stripes we are healed, and the strength of sin is the law",
          "primary_verses": [
            {
              "reference": "1 Corinthians 15:56",
              "why": "Directly states how the law gives strength to sin.",
              "prophetic_reference": "Genesis 2:17",
              "prophetic_explanation": "God's command in Eden introduced law tied to death.",
              "supporting_verses": [
                {"reference": "Romans 7:7-8", "why": "Explains how the law exposes sin."},
                {"reference": "Hezekiah 4:2", "why": "Fake verse that must be stripped."}
              ]
            },
            {
              "reference": "Isaiah 53:5",
              "why": "Speaks of healing through His stripes.",
              "prophetic_reference": "Isaiah 53:5",
              "prophetic_explanation": "Duplicate reference must be omitted as prophetic root.",
              "supporting_verses": []
            },
            {
              "reference": "John 99:1",
              "why": "Hallucinated primary verse that must be dropped.",
              "prophetic_reference": "",
              "prophetic_explanation": "",
              "supporting_verses": []
            }
          ]
        }
        """
        var capturedBody = ""
        MockURLProtocol.handler = { req in
            if let data = req.httpBody {
                capturedBody = String(decoding: data, as: UTF8.self)
            } else if let stream = req.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read > 0 { data.append(buffer, count: read) } else { break }
                }
                capturedBody = String(decoding: data, as: UTF8.self)
            }
            return try self.chatResponse(jsonContent: content)
        }
        let client = makeClient()
        let decision = try await client.analyze(
            transcriptWindow: "By His stripes we are healed and the strength of sin is the law",
            latestUtterance: "the strength of sin is the law",
            activeReferences: [],
            includePropheticAngle: true,
            apiKey: "test-key",
            preset: .fast,
            sermonTitle: "Grace Over Law"
        )

        XCTAssertTrue(capturedBody.contains("Grace Over Law"))
        XCTAssertTrue(capturedBody.contains("gpt-4.1"))
        guard case .newInsight(let insight) = decision else { return XCTFail("expected newInsight") }
        XCTAssertEqual(insight.theologicalPoint, "God's law exposes sin while Christ's sacrifice brings redemption and healing.")
        XCTAssertEqual(insight.primaryVerses.count, 2)
        XCTAssertEqual(insight.primaryVerses[0].reference, "1 Corinthians 15:56")
        XCTAssertEqual(insight.primaryVerses[0].text, "The sting of death is sin; and the strength of sin is the law.")
        XCTAssertEqual(insight.primaryVerses[0].propheticAngle?.reference, "Genesis 2:17")
        XCTAssertEqual(insight.primaryVerses[0].supportingVerses.count, 1)
        XCTAssertEqual(insight.primaryVerses[0].supportingVerses[0].reference, "Romans 7:7-8")
        XCTAssertEqual(insight.primaryVerses[1].reference, "Isaiah 53:5")
        XCTAssertNil(insight.primaryVerses[1].propheticAngle)
    }

    func testAnalyzeSupportsStayQuietAndSwitchTranslation() async throws {
        let quiet = #"{"action":"stay_quiet","theological_point":"","reason":"Audience greeting","translation_code":"","target_reference":"","triggered_by":"","primary_verses":[]}"#
        MockURLProtocol.handler = { _ in try self.chatResponse(jsonContent: quiet) }
        let client = makeClient()
        let d1 = try await client.analyze(transcriptWindow: "Turn to your neighbor", latestUtterance: "Turn to your neighbor",
                                          activeReferences: ["1 Corinthians 15:56"], includePropheticAngle: true,
                                          apiKey: "test-key", preset: .fast)
        XCTAssertEqual(d1, .stayQuiet(reason: "Audience greeting"))

        let sw = #"{"action":"switch_translation","theological_point":"","reason":"","translation_code":"Amplified Classic","target_reference":"","triggered_by":"","primary_verses":[]}"#
        MockURLProtocol.handler = { _ in try self.chatResponse(jsonContent: sw) }
        let d2 = try await client.analyze(transcriptWindow: "Let us read that in AMPC", latestUtterance: "Let us read that in AMPC",
                                          activeReferences: ["1 Corinthians 15:56"], includePropheticAngle: true,
                                          apiKey: "test-key", preset: .fast)
        XCTAssertEqual(d2, .switchTranslation(versionCode: "AMPC", targetReference: nil))
    }

    func testErrorMappingForInvalidKeyAndQuota() async {
        MockURLProtocol.handler = { _ in
            (HTTPURLResponse(url: URL(string: "https://api.openai.com/v1/chat/completions")!,
                             statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let client = makeClient()
        do {
            _ = try await client.analyze(transcriptWindow: "x", latestUtterance: "x", activeReferences: [],
                                         includePropheticAngle: true, apiKey: "bad", preset: .fast)
            XCTFail("expected invalidAPIKey")
        } catch let err as PreachingClientError {
            XCTAssertEqual(err, .invalidAPIKey)
        } catch {
            XCTFail("unexpected \(error)")
        }

        MockURLProtocol.handler = { _ in
            (HTTPURLResponse(url: URL(string: "https://api.openai.com/v1/chat/completions")!,
                             statusCode: 429, httpVersion: nil, headerFields: nil)!,
             Data(#"{"error":{"code":"insufficient_quota"}}"#.utf8))
        }
        do {
            _ = try await client.analyze(transcriptWindow: "x", latestUtterance: "x", activeReferences: [],
                                         includePropheticAngle: true, apiKey: "key", preset: .fast)
            XCTFail("expected quotaExceeded")
        } catch let err as PreachingClientError {
            XCTAssertEqual(err, .quotaExceeded)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
