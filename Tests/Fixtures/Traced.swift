#if os(Linux)
  import OneGate
  public import Testing

  extension Trait where Self == ConditionTrait {
    /// Given to each test that starts a strace, itself or by `one-gate reads`: it is skipped in a process that is traced
    /// already, as the tests of a step of `one-gate reads` are, and runs in every other. Nothing else has it skipped: with
    /// no strace installed it fails.
    public static var startsAStrace: Self {
      let tracer = Result { try tracerOfThisProcess() }
      let named = (try? tracer.get()).map { "\($0)" } ?? "none"
      return .disabled(
        "this process is traced by \(named), and a process has one tracer, so the test can start no strace of its own here; each untraced run runs it"
      ) { try tracer.get() != nil }
    }
  }
#endif
