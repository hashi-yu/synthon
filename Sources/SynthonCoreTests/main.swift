import Foundation

let coreCode = CoreBehaviorChecks().runAll()
let regressionCode = EditorRegressionChecks().runAll()
exit(max(coreCode, regressionCode))
