import Foundation

let coreCode = CoreBehaviorChecks().runAll()
let parityCode = PrototypeParityChecks().runAll()
let regressionCode = EditorRegressionChecks().runAll()
exit(max(coreCode, parityCode, regressionCode))
