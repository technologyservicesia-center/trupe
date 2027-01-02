import Foundation
import Testing
@testable import PainelCore

@Suite struct PortaLocalTestes {
    @Test func leSoOQueDaParaAbrir() {
        #expect(PortaLocal.ler(["8080:80", "127.0.0.1:3000:3000/tcp", "0.0.0.0:3001->3000/tcp", "[::]:3001->3000/tcp", "8080:81", "4000-4002:4000-4002"]) == [8080, 3000, 3001, 4000])
        #expect(PortaLocal.ler(["443", "5432:5432", "5353:53/udp", "${PORTA}:80", "0:80", "70000:80", "", "a:b"]).isEmpty)
        #expect(PortaLocal.endereco(3000).absoluteString == "http://localhost:3000")
    }
}
