import CoreText
import Foundation
import SnowCore

// A fictional workspace, entirely Core Graphics / Core Text. Its only input from
// the simulation is the same ordered list of window rectangles as the engine's.
struct Desktop {
    let context: CGContext
    let light: Bool

    private func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private var ink: Int { light ? 0x27282a : 0xe8e7e3 }
    private var dim: Int { light ? 0x757578 : 0x94989f }

    private func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                      _ tint: Int, font: String = "PingFangSC-Regular", center: Bool = false) {
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
            .init(kCTForegroundColorAttributeName as String): color(tint)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        let offset = center ? -CTLineGetTypographicBounds(line, nil, nil, nil) / 2 : 0
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x + offset, y: y)
        CTLineDraw(line, context)
    }

    private func wallpaper() {
        let sky = light ? [0x86a9c0, 0xe7e1db, 0xf5dbc2] : [0x1a263c, 0x515d79, 0xc59792]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: sky.map { color($0) } as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 100, y: 640),
                                   options: .drawsAfterEndLocation)
        let ridges = light ? [0xbac4cb, 0x9dacbd, 0x7c93aa, 0x55718a] :
                             [0x535f7a, 0x394765, 0x25324b, 0x17243a]
        for (index, tint) in ridges.enumerated() {
            let i = Double(index)
            context.move(to: CGPoint(x: 0, y: 900))
            for x in stride(from: 0, through: 1440, by: 2) {
                let p = Double(x) / 100
                let y = 474 + 104 * i + 90 * sin(p * 0.58 + i * 2.1)
                    + 13 * cos(p * 1.6 + i) + 5 * sin(p * 4 + i)
                context.addLine(to: CGPoint(x: Double(x), y: y))
            }
            context.addLine(to: CGPoint(x: 1440, y: 900))
            context.setFillColor(color(tint))
            context.fillPath()
        }

        context.setFillColor(color(light ? 0xffffff : 0x000000, 0.16))
        context.fill(CGRect(x: 0, y: 0, width: 1440, height: Scene.menuHeight))
        text("", 22, 20, 17, ink, font: "HelveticaNeue")
        text("手记", 57, 19, 14, ink, font: "PingFangSC-Semibold")
        text("文件      编辑      格式      显示      窗口      帮助", 109, 19, 13, ink)
        text("12月27日  周日   16:42", 1276, 19, 13, ink)
        context.setStrokeColor(color(ink))
        context.setLineWidth(1)
        context.addPath(CGPath(roundedRect: CGRect(x: 1235, y: 9, width: 22, height: 11),
                               cornerWidth: 3, cornerHeight: 3, transform: nil))
        context.strokePath()
        context.setFillColor(color(ink))
        context.fill(CGRect(x: 1237, y: 11, width: 14, height: 7))
        context.fill(CGRect(x: 1258, y: 13, width: 1.5, height: 3))
    }

    private func article(in bounds: CGRect) {
        context.saveGState()
        context.translateBy(x: bounds.midX - 254, y: bounds.midY - 192)
        text("十二月 · 北岸", 0, 0, 14, dim, font: "PingFangSC-Medium")
        text("回程的渡船", 0, 53, 30, ink, font: "PingFangSC-Semibold")
        let lines = [
            "到码头的时候，上一班船刚开走。售票的人把小窗推开一条缝，",
            "告诉我还有四十分钟，可以去街角吃碗面。",
            "",
            "面馆只有三张桌子。靠窗的那张晒得到太阳，桌角放着一只",
            "装筷子的白瓷杯。老板坐在门边剥橘子，隔着玻璃看船进港。",
            "他指着远处一片灰蓝色的山，说天晴时能看见对岸的灯塔。",
            "",
            "回到岸边，船已经靠好了。甲板上有两个骑车的学生，把车",
            "并排停在栏杆旁。汽笛响了一声，我们慢慢离开了小岛。"
        ]
        for (index, line) in lines.enumerated() where !line.isEmpty {
            text(line, 0, 111 + CGFloat(index) * 34, 17, ink)
        }
        context.restoreGState()
    }

    private func editor() {
        let lines = [
            "import Foundation", "", "struct Crossing {", "    let pier: String",
            "    let departure: Date", "    let duration: TimeInterval", "",
            "    var arrival: Date {", "        departure.addingTimeInterval(duration)",
            "    }", "}", "", "// MARK: - North coast", "",
            "let timetable = crossings", "    .filter { $0.pier == north }",
            "    .sorted { $0.departure < $1.departure }", "",
            "let next = timetable.first {", "    $0.departure > Date()", "}"
        ]
        for (index, line) in lines.enumerated() {
            let y = CGFloat(index) * 22 + 79
            text(String(format: "%2d", index + 1), 16, y, 12, dim, font: "Menlo")
            let accent = line.hasPrefix("//") ? dim : (light ? 0x65558e : 0xb3b3d3)
            text(line, 54, y, 13, line.contains("let ") || line.contains("//") ? accent : ink, font: "Menlo")
        }
    }

    private func files() {
        text("名称", 26, 69, 12, dim)
        text("修改日期", 306, 69, 12, dim)
        text("大小", 473, 69, 12, dim)
        let names = ["渡口", "灯塔", "船票", "面馆", "归途", "岸边", "堤岸", "船舷", "海滩"]
        for (i, name) in names.enumerated() {
            let y = 100 + CGFloat(i) * 33
            if i.isMultiple(of: 2) {
                context.setFillColor(color(ink, 0.04))
                context.fill(CGRect(x: 12, y: y - 21, width: 527, height: 31))
            }
            text("\(name).heic", 26, y, 13, ink)
            text("12月\(26 - i)日   1\(i):2\(i)", 306, y, 13, dim)
            text("\([22, 31, 27, 13, 33, 29, 14, 27, 38][i]) MB", 473, y, 13, dim)
        }
    }

    func draw(windows: [SnowWindow], fullscreen: Bool) {
        let paper = light ? 0xfbfaf7 : 0x242527
        if fullscreen {
            context.setFillColor(color(paper))
            context.fill(CGRect(origin: .zero, size: Scene.screen.size))
            article(in: CGRect(origin: .zero, size: Scene.screen.size))
            return
        }
        wallpaper()
        for window in windows.reversed() {
            let rect = Scene.local(window.frame)
            let front = window.id == windows.first?.id
            let reader = window.id == 1 || window.id == 4
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.minY)
            let bounds = CGRect(origin: .zero, size: rect.size)
            let shape = CGPath(roundedRect: bounds, cornerWidth: 12, cornerHeight: 12, transform: nil)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -16), blur: front ? 62 : 38,
                              color: color(0x050a18, light ? 0.25 : 0.46))
            context.setFillColor(color(front ? paper : (light ? 0xf3f4f6 : 0x1f2229)))
            context.addPath(shape)
            context.fillPath()
            context.restoreGState()
            context.addPath(shape)
            context.clip()
            context.setFillColor(color(ink, 0.09))
            context.fill(CGRect(x: 0, y: 46, width: rect.width, height: 0.5))
            for (i, tint) in [0xff6059, 0xffbe31, 0x28c840].enumerated() {
                context.setFillColor(color(front ? tint : dim, front ? 1 : 0.44))
                context.fillEllipse(in: CGRect(x: 18 + i * 20, y: 17, width: 12, height: 12))
            }
            let title = reader ? "回程的渡船.md" : (window.id == 2 ? "Crossing.swift" : "北岸")
            text(title, reader ? bounds.midX : 99, 28, 13, front ? ink : dim,
                 font: "PingFangSC-Medium", center: reader)
            if reader {
                text("•••", rect.width - 42, 27, 14, dim)
                article(in: bounds)
            } else if window.id == 2 {
                editor()
            } else {
                files()
            }
            context.restoreGState()
        }
    }

    func drawCursor(_ position: CGPoint) {
        context.saveGState()
        context.translateBy(x: position.x - Scene.screen.minX, y: position.y - Scene.screen.minY)
        context.move(to: .zero)
        for (x, y) in [(0, 17), (4, 13), (7, 20), (10, 19), (7, 12), (13, 12)] {
            context.addLine(to: CGPoint(x: x, y: y))
        }
        context.closePath()
        context.setLineJoin(.round)
        context.setStrokeColor(color(0xffffff))
        context.setLineWidth(1.3)
        context.setFillColor(color(0x161616))
        context.drawPath(using: .fillStroke)
        context.restoreGState()
    }
}
