/// What `xcresulttool get test-results`, version 25407 of Xcode 27.2, answered of one run on macOS 27.3.1 of a package's
/// tests in two bundles, which recorded warnings, as it is but for what tells of the machine and the time: its devices, the
/// times, the counts for each device and the references to the source are left out, and the folder of the package is
/// another. `known()` recorded one in withKnownIssue, `logs()` wrote a fault to the system's log for
/// com.apple.runtime-issues, and `Old/testWarns()` recorded an XCTIssue with no place. No suite's own scope recorded one:
/// XCTest ends the tests' process at that ("Recording issues for suites is not supported").
package enum XcodesRecordOfWarnings {
  /// Of `tests`.
  package static let tests = #"""
    {"testNodes": [
      {"name": "Heron-Package", "nodeType": "Test Plan", "result": "Failed", "children": [
        {"name": "OtherTests", "nodeIdentifierURL": "test://com.apple.xcode/Heron/OtherTests", "nodeType": "Unit test bundle", "result": "Passed", "children": [
          {"name": "two()", "nodeIdentifier": "two()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/OtherTests/two()", "nodeType": "Test Case", "result": "Passed", "children": [{"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}]}
        ]},
        {"name": "HeronTests", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests", "nodeType": "Unit test bundle", "result": "Failed", "children": [
          {"name": "logs()", "nodeIdentifier": "logs()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/logs()", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "a runtime issue", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 24}}
          ]},
          {"name": "known()", "nodeIdentifier": "known()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/known()", "nodeType": "Test Case", "result": "Expected Failure", "children": [{"name": "Heron.swift:22: Issue recorded: a known warning", "nodeType": "Expected Failure"}]},
          {"name": "two()", "nodeIdentifier": "two()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/two()", "nodeType": "Test Case", "result": "Passed", "children": [{"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}]},
          {"name": "quiet()", "nodeIdentifier": "quiet()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/quiet()", "nodeType": "Test Case", "result": "Passed"},
          {"name": "fails()", "nodeIdentifier": "fails()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/fails()", "nodeType": "Test Case", "result": "Failed", "children": [
            {"name": "Expectation failed: 1 == 2: the failure's words", "nodeType": "Failure Message", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 20}},
            {"name": "Issue recorded: beside a failure", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 19}}
          ]},
          {"name": "one()", "nodeIdentifier": "one()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/one()", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "Issue recorded: one warning", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 6}}
          ]},
          {"name": "broken()", "nodeIdentifier": "broken()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/broken()", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "Issue recorded: its first line\nits second line", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 16}}
          ]},
          {"name": "cases(n:)", "nodeIdentifier": "cases(n:)", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/cases(n:)", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "1", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/cases(n:)?args=6b86b273ff34fce19d6b804eff5a3f5747ada4eaa22f1d49c01e52ddb7875b4b", "nodeType": "Arguments", "result": "Passed", "children": [
              {"name": "Issue recorded: of the case 1", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 11}}
            ]},
            {"name": "2", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/cases(n:)?args=d4735e3a265e16eee03f59718b9b5d03019c07d8b6c51f90da3a666eec13ab35", "nodeType": "Arguments", "result": "Passed", "children": [
              {"name": "Issue recorded: of the case 2", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 11}}
            ]}
          ]},
          {"name": "bare()", "nodeIdentifier": "bare()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/bare()", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "Issue recorded", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 17}}
          ]},
          {"name": "pairs(n:text:)", "nodeIdentifier": "pairs(n:text:)", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "1, \"a, b\"", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)?args=5583daaae734c7b43a620e0b6029bf4cc2eefd749e7a0431a979fe672dff7251", "nodeType": "Arguments", "result": "Passed", "children": [
              {"name": "Issue recorded: first", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 13}}
            ]},
            {"name": "2, \"a, b\"", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)?args=d20ca0bf08dac47dd5f11a665c0ce3f0662fccd254f924a7484020e40a340145", "nodeType": "Arguments", "result": "Passed", "children": [{"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}]}
          ]},
          {"name": "Old", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/Old", "nodeType": "Test Suite", "result": "Passed", "children": [
            {"name": "testWarns()", "nodeIdentifier": "Old/testWarns()", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/Old/testWarns", "nodeType": "Test Case", "result": "Passed", "children": [
              {"name": "with no place", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 0}}
            ]}
          ]}
        ]}
      ]}
    ]}
    """#

  /// Of `summary`.
  package static let summary = #"""
    {"expectedFailures": 1, "failedTests": 1, "passedTests": 10, "result": "Failed", "skippedTests": 0, "title": "Test - Heron-Package", "totalTestCount": 12, "runtimeWarnings": [
      {"issueType": "Runtime Warning", "message": "with no place", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: one warning", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: the first of two", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: the second of two", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: of the case 1", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: of the case 2", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: first", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: first", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: second", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: its first line\nits second line", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: beside a failure", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "a runtime issue", "sourceURL": "file:///Users/USER/Heron/Tests/HeronTests/Heron.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: the first of another two", "sourceURL": "file:///Users/USER/Heron/Tests/OtherTests/Other.swift"},
      {"issueType": "Runtime Warning", "message": "Issue recorded: the second of another two", "sourceURL": "file:///Users/USER/Heron/Tests/OtherTests/Other.swift"}
    ], "testFailures": [
      {"failureText": "Expectation failed: 1 == 2: the failure's words", "targetName": "HeronTests", "testIdentifier": 7, "testIdentifierString": "fails()", "testIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/fails()", "testName": "fails()"}
    ]}
    """#

  /// Of `test-details` for `HeronTests/two()`.
  package static let twoOfHeron = #"""
    {"testDescription": "Test case with 1 run", "testIdentifier": "two()", "testIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/two()", "testName": "two()", "testResult": "Passed", "testRuns": [
      {"name": "A Mac", "nodeType": "Device", "result": "Passed", "children": [
        {"name": "Test Scheme Action", "nodeIdentifier": "1", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/two()", "nodeType": "Test Plan Configuration", "result": "Passed", "children": [
          {"name": "Issue recorded: the first of two", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 8}},
          {"name": "Issue recorded: the second of two", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 9}}
        ]}
      ]}
    ]}
    """#

  /// Of `test-details` for `OtherTests/two()`.
  package static let twoOfOther = #"""
    {"testDescription": "Test case with 1 run", "testIdentifier": "two()", "testIdentifierURL": "test://com.apple.xcode/Heron/OtherTests/two()", "testName": "two()", "testResult": "Passed", "testRuns": [
      {"name": "A Mac", "nodeType": "Device", "result": "Passed", "children": [
        {"name": "Test Scheme Action", "nodeIdentifier": "1", "nodeIdentifierURL": "test://com.apple.xcode/Heron/OtherTests/two()", "nodeType": "Test Plan Configuration", "result": "Passed", "children": [
          {"name": "Issue recorded: the first of another two", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/OtherTests/Other.swift", "lineNumber": 4}},
          {"name": "Issue recorded: the second of another two", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/OtherTests/Other.swift", "lineNumber": 5}}
        ]}
      ]}
    ]}
    """#

  /// Of `test-details` for `HeronTests/pairs(n:text:)`.
  package static let pairs = #"""
    {"testDescription": "Test case with 2 runs", "testIdentifier": "pairs(n:text:)", "testIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)", "testName": "pairs(n:text:)", "testResult": "Passed", "arguments": [{"value": "2"}, {"value": "1"}, {"value": "\"a, b\""}], "testRuns": [
      {"name": "2, \"a, b\"", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)?args=d20ca0bf08dac47dd5f11a665c0ce3f0662fccd254f924a7484020e40a340145", "nodeType": "Arguments", "result": "Passed", "children": [
        {"name": "Arguments", "nodeType": "Arguments", "children": [{"name": "n : 2", "nodeType": "Test Value"}, {"name": "text : \"a, b\"", "nodeType": "Test Value"}]},
        {"name": "Issue recorded: first", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 13}},
        {"name": "Issue recorded: second", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 14}}
      ]},
      {"name": "1, \"a, b\"", "nodeIdentifierURL": "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)?args=5583daaae734c7b43a620e0b6029bf4cc2eefd749e7a0431a979fe672dff7251", "nodeType": "Arguments", "result": "Passed", "children": [
        {"name": "Arguments", "nodeType": "Arguments", "children": [{"name": "n : 1", "nodeType": "Test Value"}, {"name": "text : \"a, b\"", "nodeType": "Test Value"}]},
        {"name": "Issue recorded: first", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/Users/USER/Heron/Tests/HeronTests/Heron.swift", "lineNumber": 13}}
      ]}
    ]}
    """#

  /// Of `test-details` for the test's URL.
  package static let details = [
    "test://com.apple.xcode/Heron/HeronTests/two()": twoOfHeron,
    "test://com.apple.xcode/Heron/OtherTests/two()": twoOfOther,
    "test://com.apple.xcode/Heron/HeronTests/pairs(n:text:)": pairs,
  ]
}
