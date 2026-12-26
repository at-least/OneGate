import Foundation
import Testing

@testable import OneGate

// What a run of one-gate review waiting begins next, by values alone.

private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

private func pair(_ reviewer: String, _ repository: String) -> ReviewerOfARepository {
  ReviewerOfARepository(reviewer: reviewer, repository: repository)
}

/// What waits in the clone `/<repository>` for `reviewer`.
private func waits(
  _ repository: String, for reviewer: String = "fake", plans: [String] = [], range: Double? = nil,
  asksNobody: Bool = false, part: Double? = nil
) -> WhatWaits {
  WhatWaits(
    clone: "/\(repository)", pair: pair(reviewer, repository), plans: plans,
    range: range.map { RangeThatWaits(due: time($0), startsNoReviewer: asksNobody) },
    partDue: part.map(time))
}

private func turn(_ repository: String, _ kind: ReviewTurn.Kind, by reviewer: String = "fake")
  -> ReviewTurn
{
  ReviewTurn(clone: "/\(repository)", pair: pair(reviewer, repository), kind: kind)
}

private func places(_ atOnce: Int, of reviewer: String = "fake") -> [PlacesOfAReviewer] {
  [PlacesOfAReviewer(reviewer: reviewer, atOnce: atOnce)]
}

extension ReviewsUnderWay {
  /// A run that has `turns` under way.
  fileprivate init(_ turns: [ReviewTurn]) {
    self.init()
    for turn in turns { begin(turn) }
  }
}

/// Of the ranges waiting the one due longest has the free place, as many as there are places, and none before it is due.
@Test func theRangesDueLongestHaveTheFreePlaces() {
  let waiting = [waits("x", range: 30), waits("y", range: 10), waits("z", range: 20)]
  let run = ReviewsUnderWay()
  #expect(run.whatBegins(of: waiting, places: places(1), at: time(25)) == [turn("y", .range)])
  #expect(
    run.whatBegins(of: waiting, places: places(3), at: time(25))
      == [turn("y", .range), turn("z", .range)])
  #expect(run.whatBegins(of: waiting, places: places(3), at: time(9)) == [])
}

/// A reviewer has one review of a repository at a time, and the free place goes to the range due longest of another; what
/// one reviewer has under way takes no place of another, which may have the same repository.
@Test func aReviewerHasEachRepositoryOnceAndPlacesOfItsOwn() {
  let waiting = ["fake", "other"].flatMap {
    [
      waits("x", for: $0, range: 10), waits("y", for: $0, range: 20),
      waits("z", for: $0, range: 15),
    ]
  }
  let run = ReviewsUnderWay([turn("x", .range)])
  #expect(
    run.whatBegins(of: waiting, places: places(2) + places(1, of: "other"), at: time(25))
      == [turn("z", .range), turn("x", .range, by: "other")])
  #expect(run.whatBegins(of: waiting, places: places(1), at: time(25)) == [])
}

/// A plan holds work back, so it has a free place before every range, however long that is due; one that was answered in
/// this run is not begun again, though a look may still find it with no note.
@Test func aPlanHasAFreePlaceBeforeEveryRange() {
  let waiting = [waits("x", range: 10), waits("y", plans: ["a", "b"], range: 5)]
  var run = ReviewsUnderWay()
  run.see(waiting)
  let first = turn("y", .plan(commit: "a"))
  #expect(run.whatBegins(of: waiting, places: places(1), at: time(25)) == [first])
  #expect(
    run.whatBegins(of: waiting, places: places(2), at: time(25)) == [first, turn("x", .range)])
  run.begin(first)
  run.end(first, as: .answered(.failed(why: "it broke", told: "it broke")), at: time(25))
  #expect(
    run.whatBegins(of: waiting, places: places(1), at: time(25))
      == [turn("y", .plan(commit: "b"))])
}

/// A range that asks nothing of a reviewer is noted beside whatever is under way, and leaves the place to the next one.
@Test func aRangeThatAsksNobodyTakesNoPlace() {
  let waiting = [waits("x", range: 10, asksNobody: true), waits("y", range: 20)]
  let both = [turn("x", .rangeOfNoReviewer), turn("y", .range)]
  #expect(ReviewsUnderWay().whatBegins(of: waiting, places: places(1), at: time(25)) == both)
  let full = ReviewsUnderWay([turn("z", .range)])
  #expect(full.whatBegins(of: waiting, places: places(1), at: time(25)) == [both[0]])
  #expect(ReviewsUnderWay(both).placesTaken(by: "fake") == 1)
}

/// The part of a path that is due longest has the place that no range which is due could have, and one that is due keeps it.
@Test func aPartHasThePlaceThatNoRangeThatIsDueCouldHave() {
  let parts = [waits("x", part: 20), waits("y", part: 10)]
  let run = ReviewsUnderWay()
  #expect(run.whatBegins(of: parts, places: places(1), at: time(25)) == [turn("y", .part)])
  #expect(run.whatBegins(of: parts, places: places(1), at: time(9)) == [])
  let withARange = parts + [waits("z", range: 24)]
  #expect(run.whatBegins(of: withARange, places: places(1), at: time(25)) == [turn("z", .range)])
  #expect(
    run.whatBegins(of: withARange, places: places(2), at: time(25))
      == [turn("z", .range), turn("y", .part)])
  // the range of a repository under way waits for that review and not for a place
  let busy = ReviewsUnderWay([turn("z", .plan(commit: "a"))])
  #expect(
    busy.whatBegins(of: withARange, places: places(2), at: time(25)) == [turn("y", .part)])
  // and in its own repository a range that waits its day holds no part back
  #expect(
    run.whatBegins(of: [waits("x", range: 90, part: 20)], places: places(1), at: time(25))
      == [turn("x", .part)])
}

/// A reviewer whose quota is spent begins nothing for an hour, whatever of its own ends meanwhile, and the other goes on. Then
/// one review alone is tried, that of the range due longest: once it has ended the places are free again, and where the quota
/// is still spent another hour begins.
@Test func aReviewerWhoseQuotaIsSpentBeginsNothingForAnHour() {
  let waiting = [
    waits("x", range: 20), waits("z", range: 10), waits("x", for: "other", range: 10),
  ]
  let both = places(3) + places(1, of: "other")
  let (own, before) = (turn("y", .range), turn("w", .range))
  let ofTheOther = turn("x", .range, by: "other")
  for spent in [EndOfATurn.quotaSpent, .answered(.quotaSpent)] {
    var run = ReviewsUnderWay([own, before])
    run.end(own, as: spent, at: time(25))
    #expect(run.whatBegins(of: waiting, places: both, at: time(25)) == [ofTheOther])
    run.end(before, as: .done, at: time(30))
    run.begin(ofTheOther)
    #expect(run.whatBegins(of: waiting, places: both, at: time(24 + quotaRest)) == [])
    let tried = turn("z", .range)
    #expect(run.whatBegins(of: waiting, places: both, at: time(25 + quotaRest)) == [tried])
    run.begin(tried)
    #expect(run.whatBegins(of: waiting, places: both, at: time(26 + quotaRest)) == [])
    var stillSpent = run
    stillSpent.end(tried, as: .quotaSpent, at: time(30 + quotaRest))
    #expect(stillSpent.whatBegins(of: waiting, places: both, at: time(29 + 2 * quotaRest)) == [])
    #expect(
      stillSpent.whatBegins(of: waiting, places: both, at: time(30 + 2 * quotaRest)) == [tried])
    run.end(tried, as: .done, at: time(30 + quotaRest))
    #expect(
      run.whatBegins(of: waiting, places: both, at: time(30 + quotaRest))
        == [tried, turn("x", .range)])
  }
}

/// No reviewer holds back another: not by how long its reviews take, with every place of it taken by some that never end, nor
/// by its spent quota, nor by its number of commits, by which its ranges come due sooner or later than another's. Each range
/// of a third is begun at the look at which it is due, though the others wait for the same repositories since long before.
@Test func aSlowReviewerAndOneOfASpentQuotaHoldBackNoOther() {
  let repositories = ["x", "y", "z"]
  let all = places(2, of: "slow") + places(3, of: "spent") + places(3, of: "third")
  // of the same commits the slow one has its short ranges due at once, and the third its longer ones later, each at its time
  let waiting = repositories.enumerated().flatMap { at, repository in
    [
      waits(repository, for: "slow", range: 1), waits(repository, for: "spent", range: 2),
      waits(repository, for: "third", range: Double(100 * (at + 1))),
    ]
  }
  let asked = turn("w", .range, by: "spent")
  var run = ReviewsUnderWay([
    turn("x", .range, by: "slow"), turn("y", .range, by: "slow"), asked,
  ])
  run.end(asked, as: .quotaSpent, at: time(50))
  #expect(run.whatBegins(of: waiting, places: all, at: time(99)) == [])
  for (at, repository) in repositories.enumerated() {
    let own = turn(repository, .range, by: "third")
    #expect(run.whatBegins(of: waiting, places: all, at: time(Double(100 * (at + 1)))) == [own])
    run.begin(own)
  }
  #expect(run.placesTaken(by: "slow") == 2)
  #expect(run.placesTaken(by: "third") == 3)
}

/// What an error ended is begun again in the same run, as that goes on for days: after an hour where no reviewer was started,
/// and after a day where a review was made and its end is on origin nowhere. The rest goes on meanwhile. One whose end is on
/// origin is begun by what the next look says of it.
@Test func whatAnErrorEndedIsBegunAgainInTheRunOnceItsTimeHasCome() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let hour: TimeInterval = 60 * 60
  for (end, rest) in [(EndOfATurn.notBegun, hour), (.notNoted, 24 * hour)] {
    for (kind, waiting) in [
      (ReviewTurn.Kind.range, waits("x", range: 10)), (.part, waits("x", part: 10)),
      (plan, waits("x", plans: ["a"])),
    ] {
      let own = turn("x", kind)
      var run = ReviewsUnderWay()
      run.see([waiting])
      run.begin(own)
      run.end(own, as: end, at: time(25))
      let all = [waiting, waits("y", range: 20)]
      #expect(
        run.whatBegins(of: all, places: places(2), at: time(24 + rest)) == [turn("y", .range)],
        "\(kind), \(end)")
      #expect(
        run.whatBegins(of: [waiting], places: places(2), at: time(25 + rest)) == [own],
        "\(kind), \(end)")
      // and once it has begun nothing of the error is left
      run.begin(own)
      run.end(own, as: .done, at: time(26 + rest))
      #expect(
        run.howFarBehind(places(1)[0], waiting: [], at: time(25)) == "fake is behind by nothing")
    }
  }
  for end in [EndOfATurn.failed, .done, .failedOnceNoted] {
    let own = turn("x", .range)
    var run = ReviewsUnderWay([own])
    run.end(own, as: end, at: time(25))
    #expect(
      run.whatBegins(of: [waits("x", range: 10)], places: places(1), at: time(25)) == [own],
      "\(end)")
  }
}

/// An error on a plan leaves the repository's range its turn, and one on the range the plan its.
@Test func anErrorOnAPlanAndOneOnARangeEachHaveATimeOfTheirOwn() {
  let waiting = [waits("x", plans: ["a"], range: 10)]
  let (plan, range) = (turn("x", .plan(commit: "a")), turn("x", .range))
  for (own, other) in [(plan, range), (range, plan)] {
    var run = ReviewsUnderWay()
    run.see(waiting)
    run.begin(own)
    run.end(own, as: .notBegun, at: time(25))
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(26)) == [other])
  }
}

/// The review that asks whether the quota is back met an error before it asked: the next one asks, and alone.
@Test func anErrorBeforeTheReviewerWasAskedSaysNothingOfItsQuota() {
  let waiting = [waits("x", range: 10), waits("y", range: 20), waits("z", range: 30)]
  let (own, tried) = (turn("w", .range), turn("x", .range))
  var run = ReviewsUnderWay([own])
  run.end(own, as: .quotaSpent, at: time(25))
  run.begin(tried)
  run.end(tried, as: .notBegun, at: time(26 + quotaRest))
  #expect(
    run.whatBegins(of: waiting, places: places(3), at: time(27 + quotaRest))
      == [turn("y", .range)])
}

/// A command that gave no end of a review is given nothing of that repository by that reviewer until its pause is over, whatever
/// waits there; the rest goes on, and the other reviewer has the same repository. It fails nothing, and answers no plan.
@Test func aCommandThatGaveNoEndIsLeftAloneWithTheRepositoryForItsPause() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let all = [
    waits("x", plans: ["a", "b"], range: 10), waits("y", range: 20),
    waits("x", for: "other", plans: ["a"]),
  ]
  let both = places(3) + places(1, of: "other")
  let pause = TimeInterval(lookAgainAfter)
  for kind in [ReviewTurn.Kind.range, .part, plan] {
    let own = turn("x", kind)
    var run = ReviewsUnderWay()
    run.see(all)
    run.begin(own)
    run.end(own, as: .noEndCame, at: time(25))
    let ofTheOther = turn("x", plan, by: "other")
    #expect(
      run.whatBegins(of: all, places: both, at: time(24 + pause))
        == [turn("y", .range), ofTheOther], "\(kind)")
    #expect(
      run.whatBegins(of: [all[0]], places: places(1), at: time(25 + pause)) == [turn("x", plan)],
      "\(kind)")
    #expect(run.plansLeftUnnoted() == [], "\(kind)")
    let until = reviewTimeFormat().string(from: time(25 + pause))
    #expect(
      run.howFarBehind(places(1)[0], waiting: [], at: time(25))
        == "fake is behind by nothing; 1 repositories wait as the command that a review was given to gave no end of it, which "
        + "was said as it came, until \(until) at the latest, or for the next run where that begins before",
      "\(kind)")
    // the plan is still to be answered by it: what the other did not finish waits
    run.begin(ofTheOther)
    run.end(ofTheOther, as: .answered(.quotaSpent), at: time(26))
    #expect(run.plansAnswered(by: ["fake", "other"]) == [], "\(kind)")
  }
}

/// A reviewer whose review of a plan was given out and gave no end is waited for, though its quota is found spent by another
/// review or the file gives it no more: its review may go on. Once it is begun again it is as any other's.
@Test func whatMayGoOnHoldsTheNoteOfAPlanBackThoughItsReviewerRests() {
  let plan = ReviewTurn.Kind.plan(commit: "a")
  let (own, others, another) = (
    turn("x", plan), turn("x", plan, by: "other"), turn("y", .range, by: "other")
  )
  for (end, isWaitedFor) in [(EndOfATurn.noEndCame, true), (.notBegun, false)] {
    var run = ReviewsUnderWay()
    run.see([waits("x", plans: ["a"]), waits("x", for: "other", plans: ["a"])])
    for one in [own, others, another] { run.begin(one) }
    run.end(own, as: .quotaSpent, at: time(25))
    run.end(another, as: .quotaSpent, at: time(26))
    run.end(others, as: end, at: time(27))
    for reviewers in [["fake", "other"], ["fake"]] {
      #expect(run.plansAnswered(by: reviewers).isEmpty == isWaitedFor, "\(end) \(reviewers)")
    }
    run.begin(others)
    run.end(others, as: .done, at: time(28))
    #expect(run.plansAnswered(by: ["fake", "other"]).count == 1, "\(end)")
  }
}

/// The review that asks whether the quota is back gave no end: the next one asks, and alone. One that did says that it is.
@Test func aReviewOfNoKnownEndSaysNothingOfTheQuotaThatItTries() {
  let waiting = [waits("x", range: 10), waits("y", range: 20), waits("z", range: 30)]
  let (own, tried) = (turn("w", .range), turn("x", .range))
  for (end, begun) in [
    (EndOfATurn.noEndCame, [turn("y", .range)]), (.failed, [tried, turn("y", .range)]),
  ] {
    var run = ReviewsUnderWay([own])
    run.end(own, as: .quotaSpent, at: time(25))
    run.begin(tried)
    run.end(tried, as: end, at: time(26 + quotaRest))
    #expect(
      run.whatBegins(of: waiting, places: places(2), at: time(27 + quotaRest)) == begun, "\(end)")
  }
}

/// What a command said of a plan's review is an answer where the review has an end on origin, or a spent quota, which alone is
/// noted here: a failure that is noted there is not noted a second time.
@Test(
  arguments: [
    (EndOfATurn.done, AnswerOnAPlan.finished), (.failed, .finished), (.failedOnceNoted, .finished),
    (.quotaSpent, .quotaSpent), (.notNoted, .notNoted), (.notBegun, .notNoted), (.noEndCame, nil),
  ] as [(EndOfATurn, AnswerOnAPlan?)])
func anEndThatACommandGaveIsAnAnswerOnAPlan(end: EndOfATurn, answer: AnswerOnAPlan?) throws {
  let own = turn("x", .plan(commit: "a"))
  var run = ReviewsUnderWay()
  run.see([waits("x", plans: ["a"])])
  run.begin(own)
  run.end(own, as: end, at: time(25))
  #expect(run.plans.map { $0.answers["fake"] } == [answer])
  #expect(
    run.plansLeftUnnoted().map(\.leftToNote) == (end == .quotaSpent ? [["fake": .quotaSpent]] : []))
}

/// An answer on a plan that was to be noted with the others' and could not be is asked for again: after a day where the
/// review failed, and after an hour where a spent quota was all of it. The other reviewer waits for that one's new answer.
@Test func anAnswerThatCouldNotBeNotedIsAskedForAgain() throws {
  let waiting = [waits("x", plans: ["a"]), waits("x", for: "other", plans: ["a"])]
  let own = turn("x", .plan(commit: "a"))
  let ofTheOther = turn("x", .plan(commit: "a"), by: "other")
  for (answer, rest) in [
    (AnswerOnAPlan.failed(why: "it broke", told: "it broke"), rangeWait), (.quotaSpent, quotaRest),
  ] {
    var run = ReviewsUnderWay()
    run.see(waiting)
    for one in [own, ofTheOther] { run.begin(one) }
    run.end(own, as: .answered(answer), at: time(25))
    run.end(ofTheOther, as: .answered(.finished), at: time(25))
    let plan = try #require(run.plansAnswered(by: ["fake", "other"]).first)
    run.setNoted(plan, but: ["fake"], at: time(25))
    #expect(run.plansAnswered(by: ["fake", "other"]) == [])
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(24 + rest)) == [])
    #expect(run.whatBegins(of: waiting, places: places(1), at: time(25 + rest)) == [own])
    run.begin(own)
    run.end(own, as: .answered(answer), at: time(26 + rest))
    #expect(
      run.plansAnswered(by: ["fake", "other"]).map(\.leftToNote) == [["fake": answer]], "\(answer)")
  }
}

/// What did not finish of a plan is to be noted once each reviewer has answered that had not reviewed it, and once alone:
/// a spent quota noted before would let the work through while the next one still reads the plan.
@Test func aPlanIsToBeNotedOnceEachReviewerHasAnswered() throws {
  let waiting = [waits("x", plans: ["a"]), waits("x", for: "other", plans: ["a"])]
  var run = ReviewsUnderWay()
  run.see(waiting)
  let (first, second) = (
    turn("x", .plan(commit: "a")), turn("x", .plan(commit: "a"), by: "other")
  )
  run.begin(first)
  run.begin(second)
  run.end(first, as: .answered(.quotaSpent), at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]) == [])
  // a look while the other still answers lists it for both, as neither has a note
  run.see(waiting)
  run.end(second, as: .answered(.finished), at: time(25))
  let plan = try #require(run.plansAnswered(by: ["fake", "other"]).first)
  #expect(plan.answers == ["fake": .quotaSpent, "other": .finished])
  run.setNoted(plan, at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]) == [])
}

/// A reviewer whose quota was spent on another review is not waited for, as it does not read the plan in this run.
@Test func aPlanDoesNotWaitForAReviewerWhoseQuotaIsSpent() {
  let waiting = [waits("x", plans: ["a"]), waits("x", for: "other", plans: ["a"])]
  let elsewhere = turn("y", .range, by: "other")
  var run = ReviewsUnderWay([elsewhere, turn("x", .plan(commit: "a"))])
  run.see(waiting)
  run.end(
    turn("x", .plan(commit: "a")), as: .answered(.failed(why: "it broke", told: "it broke")),
    at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]) == [])
  #expect(run.plansLeftUnnoted().map(\.commit) == ["a"])
  // nor is one that the machine's file gives no more
  #expect(run.plansAnswered(by: ["fake"]).map(\.commit) == ["a"])
  run.end(elsewhere, as: .quotaSpent, at: time(25))
  #expect(run.plansAnswered(by: ["fake", "other"]).map(\.commit) == ["a"])
  // tried again after its hour, it reads the plan too, and what it answers is noted by itself
  let plan = run.plansAnswered(by: ["fake", "other"])[0]
  run.setNoted(plan, at: time(25))
  let late = turn("x", .plan(commit: "a"), by: "other")
  #expect(
    run.whatBegins(of: waiting, places: places(1, of: "other"), at: time(25 + quotaRest)) == [late])
  run.begin(late)
  run.end(late, as: .answered(.quotaSpent), at: time(26 + quotaRest))
  #expect(
    run.plansAnswered(by: ["fake", "other"]).map(\.leftToNote) == [["other": .quotaSpent]])
}

/// How far a reviewer is behind is one line with every commit that waits for it, due or not, under way or not, those of the
/// other left out; and after them what it reads of paths, what bounds it and what could not be looked at.
@Test func howFarAReviewerIsBehindCountsAllThatWaitsForIt() {
  func since(_ seconds: Double) -> String { reviewTimeFormat().string(from: time(seconds)) }
  var (x, y) = (waits("x", range: 10), waits("y", range: 90))
  (x.behind, y.behind) = (
    CommitsBehind(commits: 170, since: time(7)), CommitsBehind(commits: 3, since: time(5))
  )
  var ofTheOther = waits("z", for: "other", range: 10)
  ofTheOther.behind = CommitsBehind(commits: 1000, since: time(1))
  let place = places(1)[0]
  func said(_ run: ReviewsUnderWay, _ waiting: [WhatWaits]) -> String {
    run.howFarBehind(place, waiting: waiting + [ofTheOther], at: time(25))
  }
  let commits = "fake is behind by 173 commits of 2 repositories, the oldest from \(since(5))"
  #expect(said(ReviewsUnderWay(), [x, y]) == "\(commits); 0 of 1 places taken")
  // the range of x is due and has the place
  #expect(said(ReviewsUnderWay([turn("x", .range)]), [x, y]) == "\(commits); 1 of 1 places taken")
  #expect(
    said(ReviewsUnderWay([turn("y", .range)]), [x, y])
      == "\(commits); 1 of 1 places taken; a range is due and no place is free: \"at-once\" in the machine's file is "
      + "what bounds it")
  var spent = ReviewsUnderWay([turn("x", .range)])
  spent.end(turn("x", .range), as: .quotaSpent, at: time(25))
  #expect(
    said(spent, [x, y])
      == "\(commits); 0 of 1 places taken; its quota is spent, and it is tried again at \(since(25 + quotaRest)), or by "
      + "the next run where that begins before")
  #expect(said(ReviewsUnderWay(), [waits("x")]) == "fake is behind by nothing")
  var afterErrors = ReviewsUnderWay([turn("x", .range), turn("y", .range)])
  afterErrors.end(turn("x", .range), as: .notBegun, at: time(20))
  afterErrors.end(turn("y", .range), as: .notNoted, at: time(21))
  #expect(
    said(afterErrors, [x, y])
      == "\(commits); 0 of 1 places taken; 2 repositories wait after an error, which was said as it came, until "
      + "\(since(21 + rangeWait)) at the latest, or for the next run where that begins before")
  var parts = waits("w", part: 90)
  parts.openParts = 2
  let saidOfParts = "2 open parts of paths that are read whole"
  #expect(
    said(ReviewsUnderWay(), [parts]) == "fake is behind by \(saidOfParts); 0 of 1 places taken")
  #expect(
    said(ReviewsUnderWay(), [x, y, parts])
      == "\(commits); 0 of 1 places taken; and by \(saidOfParts)")
  var unknown = waits("v")
  unknown.isKnown = false
  #expect(
    said(ReviewsUnderWay(), [unknown])
      == "fake is behind by nothing; 1 clones could not be looked at, as said above")
}
