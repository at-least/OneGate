@testable import OneGate

extension Reviewer {
  /// One that reviews on this machine.
  init(
    name: String, model: String, program: String, words: [String], copied: [String],
    marks: [String], environment: [String: String], planPrompt: String, rangePrompt: String,
    quotaSpent: String, tell: [String], atOnce: Int
  ) {
    self.init(
      name: name, model: model, atOnce: atOnce,
      madeBy: .agent(
        Agent(
          program: program, words: words, copied: copied, environment: environment, marks: marks,
          planPrompt: planPrompt, rangePrompt: rangePrompt, quotaSpent: quotaSpent, tell: tell)))
  }
}
