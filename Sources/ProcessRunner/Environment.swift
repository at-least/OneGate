import Foundation

/// Read anew at each start, so that a variable this process sets or unsets reaches the programs started after.
var environmentOfThisProcess: [String: String] { ProcessInfo.processInfo.environment }
