import SceneKit

// swift Art/garage_scene.swift : the set exported by garage.py, in the format that opens at once.
let set = try SCNScene(url: URL(fileURLWithPath: ".build/garage/Garage.usdz"))
let output = URL(fileURLWithPath: "Sources/GolfApp/Resources/Garage.scn")
guard set.write(to: output, options: nil, delegate: nil, progressHandler: nil) else { fatalError("Garage.scn not written") }
