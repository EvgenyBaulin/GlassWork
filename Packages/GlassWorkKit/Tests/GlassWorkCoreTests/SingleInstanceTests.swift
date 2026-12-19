import GlassWorkCore
import Testing

struct SingleInstanceTests {
    @Test func aloneMeansNoOtherCopy() {
        #expect(SingleInstance.other(currentPID: 10, among: []) == nil)
        #expect(SingleInstance.other(currentPID: 10, among: [.init(processID: 10, isTerminated: false)]) == nil)
    }

    @Test func anotherLiveCopyIsFound() {
        let found = SingleInstance.other(
            currentPID: 10,
            among: [.init(processID: 10, isTerminated: false), .init(processID: 7, isTerminated: false)]
        )
        #expect(found == 7)
    }

    @Test func aCopyThatIsQuittingDoesNotBlockARelaunch() {
        #expect(SingleInstance.other(currentPID: 10, among: [.init(processID: 7, isTerminated: true)]) == nil)
    }
}
