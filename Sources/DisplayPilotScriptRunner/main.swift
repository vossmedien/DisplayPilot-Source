import Foundation
import JavaScriptCore

private struct RunnerRequest: Decodable {
    let source: String
    let input: String
}

private enum RunnerExit: Int32 {
    case invalidRequest = 64
    case evaluationFailed = 65
    case emptyResult = 66
}

private func fail(_ message: String, code: RunnerExit) -> Never {
    FileHandle.standardError.write(Data(message.utf8))
    exit(code.rawValue)
}

let requestData = FileHandle.standardInput.readDataToEndOfFile()
guard requestData.count <= 3 * 1_024 * 1_024,
      let request = try? JSONDecoder().decode(RunnerRequest.self, from: requestData),
      request.source.utf8.count <= 64 * 1_024,
      request.input.utf8.count <= 2 * 1_024 * 1_024
else {
    fail("Invalid DisplayPilot script request.", code: .invalidRequest)
}

guard let context = JSContext() else {
    fail("JavaScript context unavailable.", code: .evaluationFailed)
}
var exceptionMessage: String?
context.exceptionHandler = { _, exception in
    exceptionMessage = exception?.toString()
}
let wrappedSource = """
(function(input) {
"use strict";
\(request.source)
})
"""
guard let function = context.evaluateScript(wrappedSource),
      exceptionMessage == nil,
      !function.isUndefined
else {
    fail("JavaScript could not be compiled.", code: .evaluationFailed)
}
let result = function.call(withArguments: [request.input])
guard exceptionMessage == nil else {
    fail("JavaScript execution failed.", code: .evaluationFailed)
}
guard let result, !result.isUndefined, !result.isNull,
      let output = result.toString(), !output.isEmpty
else {
    fail("JavaScript returned no output.", code: .emptyResult)
}
FileHandle.standardOutput.write(Data(output.utf8))
