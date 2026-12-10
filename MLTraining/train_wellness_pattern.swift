// Trains Model A (wellness pattern classifier) with Create ML on SYNTHETIC data.
// Run:  swift train_wellness_pattern.swift        (from MLTraining/)
import CreateML
import Foundation
import TabularData

struct RNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func uniform(_ a: Double, _ b: Double) -> Double { Double.random(in: a..<b, using: &self) }
    mutating func normal(_ m: Double, _ s: Double) -> Double {
        let u = max(uniform(0, 1), 1e-12)
        return m + s * (-2 * log(u)).squareRoot() * cos(2 * .pi * uniform(0, 1))
    }
}

let version = "1.0.0"
let names = ["restingHRDeviation", "hrvDeviation", "sleepHours", "bedtimeVariability", "activityRatio", "workoutMinutes", "energy"]
let labels = ["Balanced", "Under-recovered", "Short on sleep", "High training load", "Low activity"]

// Data preparation: each synthetic participant has their own habits, so splitting by participant is meaningful.
func participant(_ id: Int, days: Int) -> [([Double], String)] {
    var rng = RNG(state: 1000 &+ UInt64(id) &* 7919)
    let sleepHabit = rng.normal(7.4, 0.5), activityHabit = rng.normal(1.0, 0.2), workoutHabit = rng.uniform(10, 45)
    return (0..<days).map { _ in
        let state = Int(rng.uniform(0, 8))   // 0-3 ordinary, 4-7 one stressed pattern each
        var rhr = rng.normal(0, 0.8), hrv = rng.normal(0, 0.8), sleep = rng.normal(sleepHabit, 0.6)
        let bed = abs(rng.normal(30, 18))
        var activity = max(0.1, rng.normal(activityHabit, 0.2)), workout = max(0, rng.normal(workoutHabit, 12))
        var energy = rng.normal(3.2, 0.7)
        switch state {
        case 4: rhr = rng.normal(2.4, 0.7); hrv = rng.normal(-2.0, 0.6); energy -= 0.8
        case 5: sleep = rng.normal(4.9, 0.6); energy -= 0.6
        case 6: workout = rng.normal(82, 14); activity += 0.3
        case 7: activity = abs(rng.normal(0.3, 0.1)); workout = abs(rng.normal(3, 4))
        default: break
        }
        var label = sleep < 6 ? 2 : (rhr > 1.2 && hrv < -0.8) ? 1 : workout > 60 ? 3 : (activity < 0.5 && workout < 15) ? 4 : 0
        if rng.uniform(0, 1) < 0.04 { label = Int(rng.uniform(0, 5)) }   // label noise
        return ([rhr, hrv, max(2, sleep), bed, activity, workout, min(5, max(1, energy.rounded()))], labels[label])
    }
}

func frame(_ rows: [([Double], String)]) -> DataFrame {
    var df = DataFrame()
    for (i, n) in names.enumerated() { df.append(column: Column(name: n, contents: rows.map { $0.0[i] })) }
    df.append(column: Column(name: "pattern", contents: rows.map { $0.1 }))
    return df
}

let train = (0..<140).flatMap { participant($0, days: 60) }
let validation = (140..<170).flatMap { participant($0, days: 60) }
let test = (170..<200).flatMap { participant($0, days: 60) }

let parameters = MLBoostedTreeClassifier.ModelParameters(
    validation: .dataFrame(frame(validation)), maxDepth: 4, maxIterations: 30, randomSeed: 7)
let model = try MLBoostedTreeClassifier(trainingData: frame(train), targetColumn: "pattern", featureColumns: names, parameters: parameters)

// Evaluation on held-out participants.
let predicted = try model.predictions(from: frame(test)).compactMap { $0 as? String }
precondition(predicted.count == test.count)
var perClass: [[String: Any]] = []
for label in labels {
    let tp = zip(test, predicted).filter { $0.0.1 == label && $0.1 == label }.count
    let fp = zip(test, predicted).filter { $0.0.1 != label && $0.1 == label }.count
    let fn = zip(test, predicted).filter { $0.0.1 == label && $0.1 != label }.count
    let negatives = test.count - tp - fn
    let precision = tp + fp > 0 ? Double(tp) / Double(tp + fp) : 0
    let recall = tp + fn > 0 ? Double(tp) / Double(tp + fn) : 0
    perClass.append(["label": label, "precision": precision, "recall": recall,
                     "f1": precision + recall > 0 ? 2 * precision * recall / (precision + recall) : 0,
                     "falsePositiveRate": negatives > 0 ? Double(fp) / Double(negatives) : 0, "support": tp + fn])
}
let accuracy = Double(zip(test, predicted).filter { $0.0.1 == $0.1 }.count) / Double(test.count)
let majority = Double(test.filter { $0.1 == "Balanced" }.count) / Double(test.count)

// Conversion, versioning and compilation.
let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = here.appending(path: "WellnessPattern.mlmodel")
try model.write(to: source, metadata: MLModelMetadata(
    author: "Vital Intelligence", shortDescription: "DEMONSTRATION ONLY. Trained on synthetic data.", version: version))
let resources = here.appending(path: "../VitalCore/Sources/VitalCore/Resources").standardizedFileURL
let compile = Process()
compile.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
compile.arguments = ["coremlcompiler", "compile", source.path, resources.path]
try compile.run()
compile.waitUntilExit()
precondition(compile.terminationStatus == 0, "model compilation failed")

let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
let metrics: [String: Any] = [
    "model": "WellnessPattern", "version": version, "trainingData": "synthetic", "split": "participant-separated 140/30/30",
    "testRows": test.count, "accuracy": accuracy, "majorityClassBaselineAccuracy": majority,
    "perClass": perClass, "modelBytes": size]
let json = try JSONSerialization.data(withJSONObject: metrics, options: [.prettyPrinted, .sortedKeys])
try json.write(to: here.appending(path: "metrics.json"))
print(String(decoding: json, as: UTF8.self))
