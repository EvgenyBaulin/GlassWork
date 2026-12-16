import Foundation
@testable import NetGuardCore
import Testing

struct HTTPResponseParserTests {
    func parse(_ text: String, closed: Bool = false) -> HTTPResponseParser.Result {
        HTTPResponseParser.parse(Data(text.utf8), closed: closed)
    }

    @Test func contentLength() {
        let body = Data("NL\n".utf8)
        #expect(parse("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nNL\n") == .complete(status: 200, body: body))
        #expect(parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nNL") == .incomplete)
        #expect(parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nNL", closed: true) == .invalid)
    }

    @Test func chunked() {
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nfl=\r\n4;x=y\r\n1\nlo\r\n0\r\n\r\n"
        #expect(parse(text) == .complete(status: 200, body: Data("fl=1\nlo".utf8)))
        #expect(parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nfl") == .incomplete)
        #expect(parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n") == .invalid)
    }

    @Test func hugeChunkSizeIsNotACrash() {
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n7fffffffffffffff\r\nab"
        #expect(parse(text) == .incomplete)
        #expect(parse(text, closed: true) == .invalid)
    }

    @Test func closeDelimited() {
        #expect(parse("HTTP/1.1 404 Not Found\r\n\r\nnope") == .incomplete)
        let nope = Data("nope".utf8)
        #expect(parse("HTTP/1.1 404 Not Found\r\n\r\nnope", closed: true) == .complete(status: 404, body: nope))
    }

    @Test func garbage() {
        #expect(parse("SSH-2.0-OpenSSH\r\n\r\n") == .invalid)
        #expect(parse("HTTP/1.1 200", closed: true) == .invalid)
        #expect(parse("HTTP/1.1 200") == .incomplete)
        #expect(HTTPResponseParser.parse(Data(repeating: 65, count: 70000), closed: false) == .invalid)
    }
}
