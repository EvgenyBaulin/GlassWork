import Foundation
@testable import NetGuardCore
import Testing

/// ClientHello bytes captured on loopback from real clients.
private enum Captured {
    /// curl (LibreSSL), SNI hello.example.org.
    static let curl = hex([
        "16030101420100013e0303964b0e1f72d8bdf1be93c7dd41124be461f4f4ca1e7c19148772bcc448190ba1209d52abcb",
        "d56db0f5f9a85ce1bb7098d3e98fd00d63bc12f1b737fcaafbc7e1700062130313021301cca9cca8ccaac030c02cc028",
        "c024c014c00a009f006b0039ff8500c400880081009d003d003500c00084c02fc02bc027c023c013c009009e00670033",
        "00be0045009c003c002f00ba0041c011c00700050004c012c0080016000a00ff01000093002b00090803040303030203",
        "01003300260024001d0020c3a59ce0fa97e478da000da86c7878d3d3c417d7fadaed47ae3b1c53942117030000001600",
        "1400001168656c6c6f2e6578616d706c652e6f7267000b00020100000a000a0008001d001700180019000d0018001608",
        "0606010603080505010503080404010403020102030010000e000c02683208687474702f312e31",
    ])
    /// Python ssl (OpenSSL), SNI py.example.net.
    static let python = hex([
        "16030100c6010000c203030eca6d1a438218d87a5131c30be86c9a76fde5c6a2f89e86270295fa5d87d8b700004ccca9",
        "cca8ccaac030c02cc028c024c014c00a009f006b0039ff8500c400880081009d003d003500c00084c02fc02bc027c023",
        "c013c009009e0067003300be0045009c003c002f00ba004100ff0100004d00000013001100000e70792e6578616d706c",
        "652e6e6574000b00020100000a00080006001d0017001800230000000d001c001a06010603efef0501050304010403ee",
        "eeeded0301030302010203",
    ])
    /// The system TLS stack (nscurl): GREASE values, a post-quantum key share, SNI localhost.
    static let system = hex([
        "16030105f7010005f303036fe93d9dcacd4b789babb77f070cb94312e01a6e58d51699a03ebd82d3495e16205bb2b214",
        "8ec8d3eb524dece055e3eb7d8f1d925405dc754c65235715fd4a18a9002adada130213031301c02cc02bcca9c030c02f",
        "cca8c00ac009c014c013009d009c0035002fc008c012000a01000580dada00000000000e000c0000096c6f63616c686f",
        "737400170000ff01000100000a000e000c2a2a11ec001d001700180019000b000201000010000e000c02683208687474",
        "702f312e31000500050100000000000d00160014040308040401050308050805050108060601020100120000003304ef",
        "04ed2a2a00010011ec04c04f482314e36b99243fce7661934815b6e0317e909dd8c89f94344089d10518a3582e622f71",
        "aac60c2b32f29b585ac690ac0b8a222218e30b195ef8c74d617dbcf279adb050c9028731e1826756605f2974dd337f35",
        "d453d696839e298cfec226588080d190040dd42476103237fa90063b7f8464a56076c6d5a00b11a6600af6b1e3b70c7b",
        "e8a218ec436a27544bc52692c181de486d035a1e213cb5eb512181214993aab7709970ab1154717ca4c3485f47dca649",
        "6772227c04dc545b92f0afcb8c74cfd89d891c44836a44655633f7103695a9ce0b3032b2e40a6825c257855126664626",
        "9b69a7c081fc9a162e11c3b792b3513299a980b1e2ac79a1197d8fec32d85398c9515574e71ade6098dbfb5220a01165",
        "5299984b78e80988c8320fe0a822c61ca8ff42b21b88616ad5a925000f4af2b7061c9b5e74bb33071a60670ff0aa9c95",
        "c90807963791a6b0d7015727fb96b5300442283c3275c968503f55ba4c5d859bab0b58afe30518f537a819b346b02b73",
        "1398ae7b4c263c239d54ba82f5740a9626da131d13ec0118616855879bb2942fd36bc324138e83c8376a12a0c5e41e30",
        "839a97567bea83aaee3273aab4850978c904f958ec72ae056ac8c0f31837c4b35265245acc07ed04a0de2ba7ecd86730",
        "25a74aa90fb0b0abf7f268207480fb73278713b8315b5ed8c17cbb99c3062ca56e2808b67005d0bc6634115280b86689",
        "c19efe112f3b3117e4456c310443744864e33c782be5286ed2c9709216afea4af724c7d5f5991fa073c9f5c40f462eb6",
        "f58c00a83f2c91c169eb46d2f428f3217d37eab9e6912d2accac26b336358a2d0f4c07ff359bf01779f6677f1092626c",
        "bc21af5acdba76b42f0427d8175a0c8017ee76a6a6c721610756ba44bc70d7308f85498d441a6cf5223ec43aed42cc94",
        "82119e6c6f84213eb4f24a41f82415943c02d286f3e62ec2f543e4464c9e2a9b5db28995601eac490ba4d4a4c039c5a3",
        "daca4e9803d1c4ab7615a6018a220a192652f389c8c02e94a8aa15185a9f6c3b84bab4b852bb8bb07ebb50a971831f11",
        "509f4f063808d182da7a37d24a2a66d0c1a1061635fc34ebd109c7a7c3e955c6a272a1a7c56f2f9bc648f16de406cfca",
        "79a74133775c00bd978499fb013d47c7b4316a0c05d912690b507db185b469442f52369cf329f16b5164463c1726c12a",
        "5c04a0f588154bb203d9a1a6e928bbe1816abb442b62b3957442d80b9c7c6cbdec15c1ec1562bec73778010179fc0520",
        "371d85e2c649689b234b36c7354b4c6387fce1b96ae9ae77b356638c71e8f55a469c19b7c089ac5636ab5a04d9399508",
        "1826661493e1a044195a646b95bd9e039fbd92457e771c52d8391144af9240898269c41b7aaa3a6680d0670ce5504b98",
        "b37eb627b3f742155993c17150496828b0661431ddc10447e311e5d39da331ae6e6a8d1057ca75c972687b753b55ca43",
        "809def818b568018fd1b8c2442189e9360c266631e63635bd70711517632a92a609783b429902094808848cc61003e6f",
        "2a7e3b27cae9e9c1c466a4d77a08408548014c58c0e828c9abb264397ffc1c9ba9c6485c01b6ea7387c7f060e291185e",
        "a8973f99bb6b58750b479463540168c3bfa03b8a7b1d67c233416b7726a1f76dbf9744c2a6214e9a0b8ba68eee2f9d52",
        "aad9820aa0e30da205c55579ac1ee2eddbe76208bf09ce8d523e59001d0020d2916fd8b32464253287d72178b619279e",
        "41500b3f03ab81d970d821cb9fac4f002d00020101002b0007067a7a03040303001b00030200010a0a000100",
    ])
    /// Python ssl without a server name.
    static let noSNI = hex([
        "16030100af010000ab0303bc761e1f6be40fe3d760a04ce97a7cad91bc1173a6a0dc94db35b11a8606b67c00004ccca9",
        "cca8ccaac030c02cc028c024c014c00a009f006b0039ff8500c400880081009d003d003500c00084c02fc02bc027c023",
        "c013c009009e0067003300be0045009c003c002f00ba004100ff01000036000b00020100000a00080006001d00170018",
        "00230000000d001c001a06010603efef0501050304010403eeeeeded0301030302010203",
    ])

    static func hex(_ lines: [String]) -> Data {
        let text = lines.joined()
        var data = Data(capacity: text.count / 2)
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            data.append(UInt8(text[index ..< next], radix: 16)!)
            index = next
        }
        return data
    }
}

struct ServerNameSnifferTests {
    @Test func realClientHellos() {
        #expect(ServerNameSniffer.sniff(Captured.curl) == .name("hello.example.org"))
        #expect(ServerNameSniffer.sniff(Captured.python) == .name("py.example.net"))
        #expect(ServerNameSniffer.sniff(Captured.system) == .name("localhost"))
        #expect(ServerNameSniffer.sniff(Captured.noSNI) == .none)
    }

    @Test func greaseIsPresentInTheSystemCapture() {
        // 0xDADA cipher suite and extension: the parser must skip unknown values.
        #expect(Captured.system.range(of: Data([0xDA, 0xDA])) != nil)
    }

    @Test func everyPrefixIsAskedToWaitOrAnswersCorrectly() {
        for capture in [Captured.curl, Captured.python, Captured.system] {
            let full = ServerNameSniffer.sniff(capture)
            for length in 0 ..< capture.count {
                switch ServerNameSniffer.sniff(capture.prefix(length)) {
                case let .needMore(count):
                    #expect(count > length && count <= capture.count, "length \(length)")
                case let .name(name):
                    #expect(.name(name) == full, "length \(length)")
                case .none, .ambiguous:
                    Issue.record("prefix of \(length) bytes gave up")
                }
            }
        }
    }

    @Test func helloSplitOverRecords() {
        // The same handshake message carried in three TLS records.
        let message = Captured.system.dropFirst(5)
        var split = Data()
        var rest = message[...]
        for size in [100, 700, rest.count - 800] {
            let part = rest.prefix(size)
            rest = rest.dropFirst(size)
            split.append(contentsOf: [0x16, 0x03, 0x01, UInt8(part.count >> 8), UInt8(part.count & 0xFF)])
            split.append(part)
        }
        #expect(ServerNameSniffer.sniff(split) == .name("localhost"))
        #expect(ServerNameSniffer.sniff(split.prefix(120)) == .needMore(5 + 100 + 5 + 700))
        // The name is read as soon as it has arrived, before the record that holds it is complete.
        #expect(ServerNameSniffer.sniff(split.prefix(400)) == .name("localhost"))
    }

    @Test(arguments: [1, 2, 3])
    func handshakeHeaderSplitOverRecords(firstRecordBytes: Int) {
        let message = Captured.system.dropFirst(5)
        var split = Data()
        for part in [message.prefix(firstRecordBytes), message.dropFirst(firstRecordBytes)] {
            split.append(contentsOf: [0x16, 0x03, 0x01, UInt8(part.count >> 8), UInt8(part.count & 0xFF)])
            split.append(part)
        }
        #expect(ServerNameSniffer.sniff(split) == .name("localhost"))
        if case .none = ServerNameSniffer.sniff(split.prefix(5 + firstRecordBytes + 5)) {
            Issue.record("gave up before the second record arrived")
        }
    }

    @Test func outerNameOfEncryptedClientHello() {
        // A ClientHello with an ECH extension (0xfe0d): only the outer, public name can be read.
        var body = Data([0x03, 0x03]) + Data(repeating: 7, count: 32) + Data([0])
        body += Data([0x00, 0x02, 0x13, 0x01, 0x01, 0x00])
        let name = Array("public.example".utf8)
        var sni = Data([0x00, 0x00])
        let list = Data([0x00]) + Data([0x00, UInt8(name.count)]) + Data(name)
        sni += Data([0x00, UInt8(list.count + 2), 0x00, UInt8(list.count)]) + list
        let ech = Data([0xFE, 0x0D, 0x00, 0x08]) + Data(repeating: 0xAB, count: 8)
        let extensions = ech + sni
        body += Data([0x00, UInt8(extensions.count)]) + extensions
        let handshake = Data([0x01, 0x00, 0x00, UInt8(body.count)]) + body
        let record = Data([0x16, 0x03, 0x01, 0x00, UInt8(handshake.count)]) + handshake
        #expect(ServerNameSniffer.sniff(record) == .name("public.example"))
    }

    @Test func garbageAndOtherProtocols() {
        #expect(ServerNameSniffer.sniff(Data("SSH-2.0-OpenSSH_9.6\r\n".utf8)) == .none)
        #expect(ServerNameSniffer.sniff(Data([0x16, 0x02, 0x00, 0x00, 0x10])) == .none)
        #expect(ServerNameSniffer.sniff(Data([0x18, 0x03, 0x03, 0x00, 0x10])) == .none)
        #expect(ServerNameSniffer.sniff(Data()) == .needMore(1))
        var corrupt = Captured.curl
        corrupt[5] = 0x02 // not a ClientHello
        #expect(ServerNameSniffer.sniff(corrupt) == .none)
        // A record longer than TLS allows.
        #expect(ServerNameSniffer.sniff(Data([0x16, 0x03, 0x01, 0x48, 0x01])) == .none)
        var random = SystemRandomNumberGenerator()
        for _ in 0 ..< 2000 {
            let length = Int.random(in: 0 ..< 600, using: &random)
            var bytes = Data((0 ..< length).map { _ in UInt8.random(in: 0 ... 255, using: &random) })
            if !bytes.isEmpty, Bool.random(using: &random) {
                bytes[0] = 0x16
            }
            _ = ServerNameSniffer.sniff(bytes) // must not crash
        }
    }

    @Test func httpAuthorityMustBeUnambiguous() {
        func sniff(_ text: String) -> ServerNameSniffer.Result {
            ServerNameSniffer.sniff(Data(text.utf8))
        }
        // A CONNECT target names the authority the proxy connects to; when it and `Host` differ, the
        // request may go to either name.
        let both = ServerNameSniffer.Result.ambiguous(["blocked.test", "allowed.test"])
        #expect(sniff("CONNECT blocked.test:443 HTTP/1.1\r\nHost: allowed.test:443\r\n\r\n") == both)
        #expect(sniff("CONNECT blocked.test:443 HTTP/1.1\r\n\r\n") == .name("blocked.test"))
        #expect(sniff("CONNECT Blocked.test:443 HTTP/1.1\r\nHost: blocked.test:443\r\n\r\n") == .name("Blocked.test"))
        #expect(sniff("GET / HTTP/1.1\r\nHost: a.test\r\nHost: b.test\r\n\r\n") == .ambiguous(["a.test", "b.test"]))
        // A name is only accepted once the whole head has arrived (a second Host could follow).
        #expect(sniff("GET / HTTP/1.1\r\nHost: a.test\r\n") == .needMore(31))
        #expect(sniff("OPTIONS * HTTP/1.1\r\nHost: allowed.test\r\n\r\n") == .name("allowed.test"))
    }

    /// Any target other than origin-form or CONNECT routes by itself: an absolute-form request through a
    /// forward proxy (whose later requests on the same connection are never read), another scheme, a
    /// bare authority, userinfo, or a form lenient parsers read as a host. It may go anywhere.
    @Test(arguments: [
        "GET http://blocked.test/x HTTP/1.1\r\nHost: blocked.test\r\n\r\n",
        "GET http://unlisted.test/ HTTP/1.1\r\nHost: unlisted.test\r\n\r\n",
        "GET http://blocked.test:8080/ HTTP/1.1\r\n\r\n",
        "GET http://user@blocked.test/ HTTP/1.1\r\n\r\n",
        "GET ftp://blocked.test/ HTTP/1.1\r\nHost: allowed.test\r\n\r\n",
        "GET blocked.test:80 HTTP/1.1\r\nHost: allowed.test\r\n\r\n",
        "GET http:/listed.com/ HTTP/1.1\r\nHost: unlisted.com\r\n\r\n",
        "GET http:listed.com/ HTTP/1.1\r\nHost: unlisted.com\r\n\r\n",
        "GET http:\\\\listed.com\\ HTTP/1.1\r\nHost: unlisted.com\r\n\r\n",
        "CONNECT user@blocked.test:443 HTTP/1.1\r\n\r\n",
    ])
    func forwardedTargetsMayGoAnywhere(request: String) {
        #expect(ServerNameSniffer.sniff(Data(request.utf8)) == .ambiguous([]))
    }

    /// An unbracketed host with more than one `:` names nothing a rule could match.
    @Test func hostWithSeveralColonsIsUnusable() {
        let request = "GET / HTTP/1.1\r\nHost: listed.com:80:80\r\n\r\n"
        #expect(ServerNameSniffer.sniff(Data(request.utf8)) == .ambiguous([]))
        let connect = "CONNECT listed.com:80:80 HTTP/1.1\r\n\r\n"
        #expect(ServerNameSniffer.sniff(Data(connect.utf8)) == .ambiguous([]))
        let bracketed = "GET / HTTP/1.1\r\nHost: [2001:db8::1]x\r\n\r\n"
        #expect(ServerNameSniffer.sniff(Data(bracketed.utf8)) == .ambiguous([]))
    }

    @Test func bareLineFeedsEndLines() {
        func sniff(_ text: String) -> ServerNameSniffer.Result {
            ServerNameSniffer.sniff(Data(text.utf8))
        }
        #expect(sniff("GET / HTTP/1.1\nHost: blocked.test\n\n") == .name("blocked.test"))
        #expect(sniff("GET / HTTP/1.1\r\nHost: blocked.test\n\r\n") == .name("blocked.test"))
        #expect(sniff("GET / HTTP/1.1\nHost: a.test\r\nHost: b.test\n\n") == .ambiguous(["a.test", "b.test"]))
        #expect(sniff("GET / HTTP/1.1\nHost: blocked.test\n") == .needMore(35))
    }

    @Test func recordsBeforeTheHandshakeAreSkipped() {
        let empty = Data([0x16, 0x03, 0x01, 0x00, 0x00])
        let changeCipherSpec = Data([0x14, 0x03, 0x03, 0x00, 0x01, 0x01])
        #expect(ServerNameSniffer.sniff(empty + Captured.curl) == .name("hello.example.org"))
        #expect(ServerNameSniffer.sniff(changeCipherSpec + Captured.python) == .name("py.example.net"))
        #expect(ServerNameSniffer.sniff(empty) == .needMore(10))
        #expect(ServerNameSniffer.sniff(Data([0x17, 0x03, 0x03, 0x00, 0x10])) == .needMore(21))
    }

    /// A ClientHello with the server name first and `padding` bytes after it, in records of at most
    /// `recordSize` bytes.
    private static func paddedHello(padding: Int, recordSize: Int = 16384) -> Data {
        var body = Data([0x03, 0x03]) + Data(repeating: 7, count: 32) + Data([0])
        body += Data([0x00, 0x02, 0x13, 0x01, 0x01, 0x00])
        let name = Array("big.example".utf8)
        let list = Data([0x00, 0x00, UInt8(name.count)]) + Data(name)
        let sni = Data([0x00, 0x00, 0x00, UInt8(list.count + 2), 0x00, UInt8(list.count)]) + list
        let pad = Data([0x00, 0x15, UInt8(padding >> 8), UInt8(padding & 0xFF)]) + Data(repeating: 0, count: padding)
        let extensions = sni + pad
        body += Data([UInt8(extensions.count >> 8), UInt8(extensions.count & 0xFF)]) + extensions
        let handshake = Data([0x01, 0x00, UInt8(body.count >> 8), UInt8(body.count & 0xFF)]) + body
        var out = Data()
        var rest = handshake[...]
        while !rest.isEmpty {
            let part = rest.prefix(recordSize)
            rest = rest.dropFirst(recordSize)
            out += Data([0x16, 0x03, 0x01, UInt8(part.count >> 8), UInt8(part.count & 0xFF)]) + part
        }
        return out
    }

    @Test func largeHelloGivesItsEarlyName() {
        let hello = Self.paddedHello(padding: 20000)
        #expect(hello.count > ServerNameSniffer.maxBytes)
        #expect(ServerNameSniffer.sniff(hello) == .name("big.example"))
        #expect(ServerNameSniffer.sniff(hello.prefix(200)) == .name("big.example"))
        #expect(ServerNameSniffer.sniff(Self.paddedHello(padding: 20000, recordSize: 100)) == .name("big.example"))
    }

    @Test func fullSizeRecordIsWaitedForWithinTheLimit() {
        // The first record is 16 KB of hello: the wait is capped at the most the filter holds.
        let hello = Self.paddedHello(padding: 17000)
        #expect(ServerNameSniffer.sniff(hello.prefix(60)) == .needMore(ServerNameSniffer.maxBytes))
        var noName = hello
        noName[5 + 4 + 2 + 32 + 1 + 6 + 2 + 1] = 0x77 // the server name extension becomes an unknown one
        #expect(ServerNameSniffer.sniff(noName.prefix(1000)) == .needMore(ServerNameSniffer.maxBytes))
        #expect(ServerNameSniffer.sniff(noName.prefix(ServerNameSniffer.maxBytes)) == .none)
    }

    @Test func badNamesAreRejected() {
        #expect(ServerNameSniffer.validName(Array("a b".utf8)) == nil)
        #expect(ServerNameSniffer.validName(Array(repeating: UInt8(0x61), count: 254)) == nil)
        #expect(ServerNameSniffer.validName([UInt8]()) == nil)
        #expect(ServerNameSniffer.validName(Array("xn--e1afmkfd.xn--p1ai".utf8)) == "xn--e1afmkfd.xn--p1ai")
    }

    @Test func httpHostHeader() {
        let request = "GET /x HTTP/1.1\r\nUser-Agent: t\r\nhOsT:  Example.COM:8080 \r\nAccept: */*\r\n\r\n"
        #expect(ServerNameSniffer.sniff(Data(request.utf8)) == .name("Example.COM"))
        #expect(ServerNameSniffer.sniff(Data("POST / HTTP/1.1\r\nHost: [2001:db8::1]:80\r\n\r\n".utf8))
            == .name("2001:db8::1"))
        #expect(ServerNameSniffer.sniff(Data("GET / HTTP/1.1\r\nAccept: x\r\n\r\n".utf8)) == .none)
        #expect(ServerNameSniffer.sniff(Data("GET / HTTP/1.1\r\nAcc".utf8)) == .needMore(20))
        #expect(ServerNameSniffer.sniff(Data("GE".utf8)) == .needMore(3))
        #expect(ServerNameSniffer.sniff(Data("HELLO world\r\n".utf8)) == .none)
        #expect(ServerNameSniffer.sniff(Data("GET / HTTP/1.1\r\nHost: bad host\r\n\r\n".utf8)) == .ambiguous([]))
        // A cache server's "GET key" waits for a reply after one line: never hold it.
        #expect(ServerNameSniffer.sniff(Data("GET session:42\r\n".utf8)) == .none)
    }
}
