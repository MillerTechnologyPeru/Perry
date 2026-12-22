import Testing
@testable import AppKitPrivate

@Test func solverMeetsRequiredEquations() {
    let x = LayoutVariable(), y = LayoutVariable()
    let solver = LayoutSolver()
    // x = 10, y = x + 5.
    #expect(solver.add(LayoutExpression(x) + -10, .equal, strength: LayoutSolver.required))
    #expect(solver.add(LayoutExpression(y) - LayoutExpression(x) + -5, .equal, strength: LayoutSolver.required))
    solver.updateVariables()
    #expect(x.value == 10 && y.value == 15)
}

@Test func solverRefusesConflictingRequirements() {
    let x = LayoutVariable()
    let solver = LayoutSolver()
    #expect(solver.add(LayoutExpression(x) + -10, .equal, strength: LayoutSolver.required))
    #expect(!solver.add(LayoutExpression(x) + -20, .equal, strength: LayoutSolver.required))
}

@Test func solverPrefersTheStrongerWish() {
    let x = LayoutVariable()
    let solver = LayoutSolver()
    solver.add(LayoutExpression(x) + -30, .equal, strength: LayoutSolver.strength(900))
    solver.add(LayoutExpression(x) + -60, .equal, strength: LayoutSolver.strength(800))
    solver.updateVariables()
    #expect(x.value == 30)
}

@Test func solverHonoursInequalities() {
    let x = LayoutVariable()
    let solver = LayoutSolver()
    solver.add(LayoutExpression(x), .greaterOrEqual, strength: LayoutSolver.required)
    solver.add(LayoutExpression(x) + -50, .lessOrEqual, strength: LayoutSolver.required)
    solver.add(LayoutExpression(x) + -80, .equal, strength: LayoutSolver.strength(250))
    solver.updateVariables()
    #expect(x.value == 50)
}

@Test func priorityStrengths() {
    #expect(LayoutSolver.strength(1000) == LayoutSolver.required)
    #expect(LayoutSolver.strength(750) > LayoutSolver.strength(250))
    #expect(LayoutSolver.strength(999) < LayoutSolver.required)
}

@Test func visualFormatChain() throws {
    let made = try VisualFormat.constraints("H:|-10-[a(100)]-[b]-20-|", known: { $0 == "a" || $0 == "b" })
    #expect(made.count == 4)
    #expect(made[0] == VisualFormatConstraint(first: .view("a"), firstAttribute: 5, relation: 0, second: .superview, secondAttribute: 5, constant: 10, priority: 1000))
    #expect(made[1] == VisualFormatConstraint(first: .view("a"), firstAttribute: 7, relation: 0, second: nil, secondAttribute: 0, constant: 100, priority: 1000))
    #expect(made[2] == VisualFormatConstraint(first: .view("b"), firstAttribute: 5, relation: 0, second: .view("a"), secondAttribute: 6, constant: 8, priority: 1000))
    #expect(made[3] == VisualFormatConstraint(first: .superview, firstAttribute: 6, relation: 0, second: .view("b"), secondAttribute: 6, constant: 20, priority: 1000))
}

@Test func visualFormatVerticalFlushAndMetrics() throws {
    let made = try VisualFormat.constraints("V:[a(>=w@750)][b(==a)]", metrics: ["w": 30], known: { _ in true })
    #expect(made.count == 3)
    #expect(made[0] == VisualFormatConstraint(first: .view("a"), firstAttribute: 8, relation: 1, second: nil, secondAttribute: 0, constant: 30, priority: 750))
    #expect(made[1].constant == 0 && made[1].firstAttribute == 3 && made[1].secondAttribute == 4)
    #expect(made[2].second == .view("a") && made[2].secondAttribute == 8)
}

@Test func visualFormatStandardSpacingToEdge() throws {
    let made = try VisualFormat.constraints("|-[a]-|", known: { _ in true })
    #expect(made.map(\.constant) == [20, 20])
}

@Test func visualFormatAlignment() throws {
    let made = try VisualFormat.constraints("[a]-[b]", alignment: 1 << 3, known: { _ in true })
    #expect(made.last == VisualFormatConstraint(first: .view("b"), firstAttribute: 3, relation: 0, second: .view("a"), secondAttribute: 3, constant: 0, priority: 1000))
}

@Test func visualFormatErrors() {
    #expect(throws: VisualFormatError.self) { try VisualFormat.constraints("[a", known: { _ in true }) }
    #expect(throws: VisualFormatError.self) { try VisualFormat.constraints("[a]%", known: { _ in true }) }
    #expect(throws: VisualFormatError.self) { try VisualFormat.constraints("[a(x)]", known: { $0 == "a" }) }
    #expect(throws: VisualFormatError.self) { try VisualFormat.constraints("[a]-[b]", known: { $0 == "a" }) }
}
