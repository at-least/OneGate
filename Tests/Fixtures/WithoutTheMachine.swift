package import OneGate

/// What a gate said, without what the speed of the machine and the other work on it add: the seconds a check or a step
/// took are told as none, `(0s)` and `after 0s`, and a failure says nothing of what the kernel killed for memory
/// meanwhile. A test that compares whole lines compares these.
public func withoutTheMachine(_ said: String) -> String {
  said.replacing(#/\([0-9]+s\)/#, with: "(0s)").replacing(#/ after [0-9]+s\b/#, with: " after 0s")
    .replacing(#/\nthe kernel killed [0-9]+ processes for memory meanwhile, .*/#, with: "")
}

package func withoutTheMachine(_ said: Line) -> Line {
  switch said {
  case .passed(let text): .passed(withoutTheMachine(text))
  case .failed(let text): .failed(withoutTheMachine(text))
  }
}
