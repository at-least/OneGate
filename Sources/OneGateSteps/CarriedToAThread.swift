/// What the work under way on a thread has by a `@TaskLocal`, given to the threads that the work itself starts: a thread has
/// none of it by itself, so its programs' tests would be timed for nobody, and what it says of its place would name no
/// step.
struct CarriedToAThread: Sendable {
  private let folders = FolderOfTheRun.current
  private let time = TimeOfAStep.current
  private let timer = RunTimer.current
  private let place = PlaceOfAThread.current
  private let isSaidByACaller = EndOfASignal.isSaidByACaller

  /// Of the thread that calls it.
  init() {}

  /// `work`'s answer, on the thread that calls this.
  func given<Made>(to work: () -> Made) -> Made {
    FolderOfTheRun.$current.withValue(folders) {
      TimeOfAStep.$current.withValue(time) {
        RunTimer.$current.withValue(timer) {
          PlaceOfAThread.$current.withValue(place) {
            EndOfASignal.$isSaidByACaller.withValue(isSaidByACaller, operation: work)
          }
        }
      }
    }
  }
}
