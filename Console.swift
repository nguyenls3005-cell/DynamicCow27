import Foundation
import Combine

/// Singleton stdout capture. Started once at app launch — every print() from
/// Swift or fprintf(stdout, ...) from ObjC lands here and in the log view.
final class Console: ObservableObject {
    static let shared = Console()

    @Published var output = ""

    private var pipe: Pipe?
    private var originalOut: Int32 = 0
    private var started = false

    private init() {}

    func start() {
        if started { return }
        started = true

        let newPipe = Pipe()
        pipe = newPipe
        originalOut = dup(STDOUT_FILENO)

        dup2(newPipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        setvbuf(stdout, nil, _IONBF, 0)

        newPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if let self = self {
                data.withUnsafeBytes { rawBuffer in
                    _ = write(self.originalOut, rawBuffer.baseAddress, data.count)
                }
            }
            if let string = String(data: data, encoding: .utf8), !string.isEmpty {
                DispatchQueue.main.async {
                    self?.output += string
                }
            }
        }
    }
}