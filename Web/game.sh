# What BBCGameKit/Web/web.sh needs to know about this game.
NAME=Aviator
KIND=painted                              # it paints its picture with Core Graphics; shaders.js has the part that Metal draws
APP_FILES=(Painter HiResView ChaseCamera SceneryRenderer Countryside Screen TitleFlight Audio Input)
PICTURES=(Sources/AviatorApp/Resources/Bridge.jpg=Bridge.jpg Sources/AviatorApp/Resources/Town.jpg=Town.jpg Sources/AviatorApp/Resources/Spitfire.jpg=Spitfire.jpg)
FONTS=('Menlo-Bold:·°—' 'Menlo-Regular:·' 'MonospacedSystem-Bold:—')
PORT=8147                                 # where ./web.sh serve puts it on this Mac
# The parts of main.swift that are not tied to a Mac window: the function keys, the mouse and the frame loop. And the script of moments
# that the Mac's --snapshot saves, for the tests.
take() {
  FILES=("$BUILD/made/Scenery.mesh=Scenery.mesh" Sources/AviatorApp/Resources/Spitfire.mesh=Spitfire.mesh)        # the first made by Export.swift
  # The scenery is among the files the page loads, its pictures go straight from the page to WebGL, and the Mac's shaders are not needed.
  perl -0pi -e 's/(private static func folder\(\) -> URL\? \{).*?\n    \}\n/$1 Bundle.main.resourceURL }\n/s; s/try\? Data\(contentsOf: (folder\.appendingPathComponent\("Scenery\.mesh"\))\)/scenery($1)/;
    s/(guard let source = [^\n]*?CGImageSourceCreateImageAtIndex\(source, 0, nil\)),.*?(        let d = MTLTextureDescriptor[^\n]*\n[^\n]*\n[^\n]*\n).*?        return t\n/$1 else { return nil }\n$2        let t = device.makeTexture(descriptor: d)\n        t?.webFill(image)\n        return t\n/s;
    s/source: sceneryShaders/source: ""/; s/\/\/\/ Compiled when.*//s' "$APP/SceneryRenderer.swift"
  # Int has 32 bits on the web: too few for the squares of the distances between things, and for these sums.
  perl -pi -e 's/Int64\(x &\* (\w+) &\+ z &\* (\w+)\)/Int64(x) &* $1 &+ Int64(z) &* $2/' "$APP/Countryside.swift"
  perl -pi -e 's/9\.2e18/2147483647/' "$TO/AviatorCore/Math6502.swift"
  perl -pi -e 's/round64\((\w)AngleAccum\) & 0xFFFF/Int(Int64($1AngleAccum.rounded()) & 0xFFFF)/; s/\b(d[xyz]) \* \1\b/Double($1) * Double($1)/g;
    s/let d = \(b\.x - a\.x\) \*.*/let (x, y, z) = (Double(b.x - a.x), Double(b.y - a.y), Double(b.z - a.z)), d = x * x + y * y + z * z/; s/let r = 120 \* a\.scale/let r = Double(120 * a.scale)/' "$TO/AviatorCore/FlightModel.swift"
  sed -i '' 's/Date()\.timeIntervalSinceReferenceDate/WebClock.now/' "$APP/Screen.swift"
  { echo 'import AppleShims'; echo 'import AviatorCore'; echo 'import BBCController'; echo 'final class AppDelegate: Player {'
    web "$FROM/main.swift" | sed -n -e '/^    \/\/\/ Next stick sensitivity/,/^    }/p' -e '/^    func menuPause/p' -e '/^    \/\/ MARK: Mouse/,/^}/p' \
      | sed -e 's/func tick(_ link: CADisplayLink)/func tick(_ now: Double)/' -e '/let now = link\.timestamp/d'; } > "$APP/Frame.swift"
  { echo 'import AppleShims'; echo 'import AviatorCore'
    web "$FROM/Snapshot.swift" | sed -n '/^enum Snapshot/,/^}/p' | perl -0pe 's/    static func render\(.*?(?=    \/\/\/ Flies the session)//s;
      s/static func run\(outputDirectory: String\) \{.*?\n        \}\n/static func run(_ picture: (Session, Screen, String) -> Void) {\n        let screen = Screen()\n        func shoot(_ s: Session, _ name: String) { picture(s, screen, name) }\n/s'; } > "$APP/Snapshot.swift"
}
# Export.swift draws the title on this Mac, with this.
take_art() {
  { echo 'import BBCFrame'; echo 'import CoreGraphics'; sed -n '/private static let logo: CGImage/,/^    }()/p' "$FROM/Screen.swift" | sed 's/private static //'; } > "$1/Logo.swift"
}
