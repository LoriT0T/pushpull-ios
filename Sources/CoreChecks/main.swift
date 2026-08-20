import Foundation
import PushPullCore

// Tiny harness — XCTest needs a full Xcode install, which this machine does not have.
var passed = 0, failed = 0

func group(_ name: String) { print("\n\u{001B}[1m\(name)\u{001B}[0m") }

func check(_ label: String, _ cond: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") {
    if cond() { passed += 1; print("  ✓ \(label)") }
    else {
        failed += 1
        let d = detail()
        print("  ✗ \(label)\(d.isEmpty ? "" : "  →  \(d)")")
    }
}

func eq<T: Equatable>(_ label: String, _ a: T, _ b: T) {
    check(label, a == b, "got \(a), expected \(b)")
}

let plan = Split.build(cycle: 0)
func day(_ id: String) -> PlannedDay { plan.first { $0.id == id }! }
func names(_ d: PlannedDay) -> [String] { d.exercises.map { $0.exercise.name } }

group("Block 1 reproduces the original split verbatim")
eq("four training days", plan.count, 4)
eq("28 exercise slots", plan.reduce(0) { $0 + $1.exercises.count }, 28)
eq("Push A order", names(day("pushA")), [
    "Flat Barbell Bench Press", "Barbell Back Squat", "Seated Dumbbell Shoulder Press",
    "Overhead Tricep Press", "Lateral Raises", "Standing Calf Raise", "Hanging Leg Raises"])
eq("Pull A order", names(day("pullA")), [
    "Deadlift", "Weighted Pull Ups", "Chest-Supported Dumbbell Row",
    "Barbell Curl", "Face Pull", "Hamstring Curls", "Ab Wheel Rollout"])
eq("Push B order", names(day("pushB")), [
    "Incline Dumbbell Bench Press", "Leg Press", "Weighted Dips",
    "Cable Tricep Pushdown", "Lateral Raises", "Seated Calf Raise", "Machine Crunch"])
eq("Pull B order", names(day("pullB")), [
    "Romanian Deadlift", "Seated Cable Row", "Close Grip Lat Pulldown",
    "Dumbbell Curl", "Face Pull", "Hamstring Curls", "Pallof Press"])
eq("deadlift rests 240s", day("pullA").exercises[0].rest, 240)
eq("deadlift is 3 x 5", day("pullA").exercises[0].sets.map(\.reps), ["5", "5", "5"])
eq("deadlift RIR ramps 3,3,2", day("pullA").exercises[0].sets.map(\.rir), [3, 3, 2])
eq("bench RIR ramps 3,2,1", day("pushA").exercises[0].sets.map(\.rir), [3, 2, 1])
eq("pallof press is per side", day("pullB").exercises[6].perSide, true)
eq("every day has 21 sets", plan.map(\.totalSets), [21, 21, 21, 21])

group("Superset chains are wired to the right partner")
let chains = plan.flatMap { d in d.exercises.compactMap { e -> String? in
    guard let n = e.supersetInto else { return nil }
    return "\(e.exercise.name) -> \(SplitData.library[n]!.name)" } }
eq("eight chains", chains.count, 8)
eq("chain targets", chains, [
    "Overhead Tricep Press -> Lateral Raises",
    "Standing Calf Raise -> Hanging Leg Raises",
    "Barbell Curl -> Face Pull",
    "Hamstring Curls -> Ab Wheel Rollout",
    "Cable Tricep Pushdown -> Lateral Raises",
    "Seated Calf Raise -> Machine Crunch",
    "Dumbbell Curl -> Face Pull",
    "Hamstring Curls -> Pallof Press"])
check("every superset lift rests 0s",
      plan.flatMap(\.exercises).filter { $0.supersetInto != nil }.allSatisfy { $0.rest == 0 })

group("Every block-1 exercise has an image")
let unique = Set(plan.flatMap { $0.exercises.map(\.exerciseID) })
eq("25 unique lifts", unique.count, 25)
eq("all have art", unique.filter { SplitData.library[$0]?.image == nil }.count, 0)

group("Rotation gives a genuinely different exercise everywhere")
func ids(_ c: Int) -> [String] { Split.build(cycle: c).flatMap { $0.exercises.map(\.exerciseID) } }
for c in 0...5 {
    eq("block \(c + 1) -> \(c + 2) changes all 28",
       zip(ids(c), ids(c + 1)).filter { $0 != $1 }.count, 28)
    let a = Split.build(cycle: c), b = Split.build(cycle: c + 1)
    check("block \(c + 2) keeps sets, reps, RIR and rest",
          zip(a, b).allSatisfy { x, y in
              zip(x.exercises, y.exercises).allSatisfy { $0.rest == $1.rest && $0.sets == $1.sets } })
}
// Block 1 is the original split with no angle offsets, so it sits outside the cycle:
// the rotation has period 4 from block 2 onward and never reproduces block 1 exactly.
eq("period is 4 from block 2 on", ids(1), ids(1 + SplitData.cycleLength))
eq("and again a cycle later", ids(2), ids(2 + SplitData.cycleLength))
check("the original block never exactly recurs",
      (1...12).allSatisfy { ids($0) != ids(0) })

group("Second session of the week uses a different angle")
for c in 1...3 {
    let p = Split.build(cycle: c)
    check("block \(c + 1) side delts differ across the week",
          p[0].exercises[4].exerciseID != p[2].exercises[4].exerciseID)
    check("block \(c + 1) rear delts differ across the week",
          p[1].exercises[4].exerciseID != p[3].exercises[4].exerciseID)
    check("block \(c + 1) hamstrings differ across the week",
          p[1].exercises[5].exerciseID != p[3].exercises[5].exerciseID)
}

let t0 = Date(timeIntervalSince1970: 1_700_000_000)
func fresh() -> WorkoutCore {
    var c = WorkoutCore()
    c.start(day: day("pushA"), date: "2026-08-24", now: t0)
    return c
}

group("Logging an ordinary lift")
var c = fresh()
eq("starts on exercise 0, set 0", [c.exerciseIndex, c.setIndex], [0, 0])
c.logCurrentSet(weight: 80, now: t0)
eq("advances to set 1", [c.exerciseIndex, c.setIndex], [0, 1])
eq("rest is the bench's 180s", c.restEndsAt, t0.addingTimeInterval(180))
eq("weight remembered", c.lastWeight(for: "bench-barbell", set: 0), 80)
eq("reps default to the top of the range", c.session?.sets["bench-barbell"]?[0].reps, 6)
eq("RIR defaults to the prescription", c.session?.sets["bench-barbell"]?[0].rir, 3)
c.logCurrentSet(now: t0)
c.logCurrentSet(now: t0)
eq("last set moves to the next lift", [c.exerciseIndex, c.setIndex], [1, 0])
eq("three sets logged", c.session?.loggedCount, 3)
eq("weight carried into set 2", c.session?.sets["bench-barbell"]?[1].weight, 80)

group("Supersets alternate A1 -> B1 -> rest -> A2 -> B2")
c = fresh()
c.jump(to: 3)
eq("on the tricep press", c.currentExercise?.exerciseID, "tricep-overhead")
c.logCurrentSet(weight: 20, now: t0)
eq("hands straight to lateral raises", c.currentExercise?.exerciseID, "lateral-raise-db")
eq("at the same set number", c.setIndex, 0)
check("no rest between the pair", c.restEndsAt == nil)
c.logCurrentSet(weight: 10, now: t0)
eq("partner sends you back to the tricep press", c.currentExercise?.exerciseID, "tricep-overhead")
eq("for round two", c.setIndex, 1)
eq("and takes the 90s rest", c.restEndsAt, t0.addingTimeInterval(90))
c.logCurrentSet(now: t0); c.logCurrentSet(now: t0)
eq("round three back on the tricep press", c.currentExercise?.exerciseID, "tricep-overhead")
eq("set index 2", c.setIndex, 2)
c.logCurrentSet(now: t0); c.logCurrentSet(now: t0)
eq("pair exhausted, moves on to calves", c.currentExercise?.exerciseID, "calf-standing")
eq("six sets logged across the pair", c.session?.loggedCount, 6)

group("A whole session reaches exactly 21 sets")
c = fresh()
var taps = 0
while (c.session?.loggedCount ?? 0) < 21 && taps < 200 {
    c.logCurrentSet(weight: 50, now: t0); taps += 1
}
eq("21 taps logs 21 sets", taps, 21)
eq("nothing left unfinished",
   day("pushA").exercises.filter { ex in
       (c.session?.sets[ex.exerciseID] ?? []).contains { !$0.done } }.count, 0)

group("Undo steps back to the genuinely last set")
c = fresh()
c.jump(to: 3)
c.logCurrentSet(now: t0)
c.logCurrentSet(now: t0.addingTimeInterval(30))
eq("cursor back on the tricep press for round 2", c.currentExercise?.exerciseID, "tricep-overhead")
c.undoLastSet()
eq("undo lands on the lateral raise, not the higher index",
   c.currentExercise?.exerciseID, "lateral-raise-db")
eq("that set is unticked", c.session?.sets["lateral-raise-db"]?[0].done, false)
eq("one set still logged", c.session?.loggedCount, 1)

group("Tapping a ticked row clears that exact set")
c = fresh()
c.logCurrentSet(now: t0); c.logCurrentSet(now: t0); c.logCurrentSet(now: t0)
eq("three logged", c.session?.loggedCount, 3)
c.untick(exerciseID: "bench-barbell", set: 0)
eq("that set cleared", c.session?.sets["bench-barbell"]?[0].done, false)
eq("the later sets are untouched", c.session?.sets["bench-barbell"]?[2].done, true)
eq("cursor moves to the cleared set", [c.exerciseIndex, c.setIndex], [0, 0])
c.untick(exerciseID: "bench-barbell", set: 99)
eq("out-of-range untick is a no-op", c.session?.loggedCount, 2)

group("Resuming mid-session")
c = fresh()
c.logCurrentSet(now: t0); c.logCurrentSet(now: t0)
c.finish(now: t0)
check("session archived", c.activeSessionID == nil)
c.start(day: day("pushA"), date: "2026-08-24", now: t0)
eq("resumes at the first unfinished set", [c.exerciseIndex, c.setIndex], [0, 2])
eq("earlier work retained", c.session?.loggedCount, 2)

group("Rest controls")
c = fresh()
c.logCurrentSet(now: t0)
c.addRest(30, now: t0.addingTimeInterval(180))
eq("+30s extends the timer", c.restEndsAt, t0.addingTimeInterval(210))
c.skipRest()
check("skip clears it", c.restEndsAt == nil)

group("Navigation never walks off the ends")
c = fresh()
c.previousExercise()
eq("cannot go before the first lift", c.exerciseIndex, 0)
for _ in 0..<20 { c.nextExercise() }
eq("cannot go past the last lift", c.exerciseIndex, 6)
c.jump(to: 99)
eq("out-of-range jump ignored", c.exerciseIndex, 6)
c.jump(to: 0, set: 99)
eq("out-of-range set clamped", c.setIndex, 2)

group("Block timer and rotation")
let b = WorkoutCore.Block(cycle: 0, startedAt: "2026-08-20")
eq("day zero", b.daysLive(now: DateKey.fmt.date(from: "2026-08-20")!), 0)
eq("counts days", b.daysLive(now: DateKey.fmt.date(from: "2026-08-27")!), 7)
check("not due at 55 days", !b.isRotationDue(now: DateKey.fmt.date(from: "2026-10-14")!))
check("due at 56 days", b.isRotationDue(now: DateKey.fmt.date(from: "2026-10-15")!))
c = fresh()
let before = c.session?.loggedCount
c.rotateSplit(now: t0)
eq("cycle advances", c.block.cycle, 1)
eq("old block archived", c.archivedBlocks.count, 1)
eq("history survives rotation", c.sessions.count, 1)
eq("logged sets untouched", c.sessions.values.first?.loggedCount, before)

group("State survives a cold start")
c = fresh()
c.logCurrentSet(weight: 82.5, now: t0)
let data = try! JSONEncoder().encode(c)
let restored = try! JSONDecoder().decode(WorkoutCore.self, from: data)
eq("round-trips exactly", restored, c)
eq("cursor preserved", [restored.exerciseIndex, restored.setIndex], [0, 1])
eq("rest deadline preserved", restored.restEndsAt, c.restEndsAt)
eq("weight preserved", restored.lastWeight(for: "bench-barbell", set: 0), 82.5)

print("\n\u{001B}[1m\(passed) passed, \(failed) failed\u{001B}[0m\n")
exit(failed == 0 ? 0 : 1)
