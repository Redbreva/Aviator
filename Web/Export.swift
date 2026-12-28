import AppKit

// Saves the title, as the game draws it when it starts, and the bridge and town laid out to pack smaller: Export <folder> <game's folder>
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try NSBitmapImageRep(cgImage: logo!).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("logo.png"))

// Scenery.mesh is read four bytes at a time: a mark, how many models, then for each its place, its number of points and of two kinds of
// corner. After those come each model's points, five to a point, and its corners. Here all the points' firsts come together, then their
// seconds and so on, with the places rounded to 1/1024 of a unit, a hundredth of what a picture could show. Join.swift puts them back.
let mesh = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2] + "/Sources/AviatorApp/Resources/Scenery.mesh"))
let words = mesh.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
var packed = Array(words[..<(2 + Int(words[1]) * 5)]), at = packed.count
for model in 0..<Int(words[1]) {
    let head = words[(2 + model * 5)...].prefix(5).map(Int.init), points = head[2], corners = head[3] + head[4]
    for part in 0..<5 {
        for i in 0..<points {
            let word = words[at + i * 5 + part]
            packed.append(part < 3 ? ((Float(bitPattern: word) * 1024).rounded() / 1024).bitPattern : word)
        }
    }
    packed += words[(at + points * 5)...].prefix(corners)
    at += points * 5 + corners
}
guard at == words.count else { fatalError("Scenery.mesh is not laid out as expected") }
try packed.withUnsafeBytes { Data($0) }.write(to: out.appendingPathComponent("Scenery.mesh"))
