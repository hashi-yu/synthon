import Foundation

let coreCode = CoreBehaviorChecks().runAll()
let parityCode = PrototypeParityChecks().runAll()
let regressionCode = EditorRegressionChecks().runAll()
let swiftOnlyCode = SwiftOnlyEditorChecks().runAll()
exit(max(coreCode, parityCode, regressionCode, swiftOnlyCode))
