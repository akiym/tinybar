import Foundation
import Testing

@testable import TinybarCore

#if canImport(CoreGraphics)
import CoreGraphics
#endif

@Suite struct LayoutEngineTests {
    // メニューバー分 25pt 下がった 1440x900 の visibleFrame
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 900)
    let somewhere = CGRect(x: 100, y: 100, width: 500, height: 400)
    // 主ディスプレイの右に並ぶ外部ディスプレイ(メニューバー無し)
    let external = CGRect(x: 1440, y: 0, width: 2560, height: 1440)

    @Test func leftCyclesHalfTwoThirdsThird() {
        let first = LayoutEngine.frame(for: .left, current: somewhere, screen: screen)
        #expect(first == CGRect(x: 0, y: 25, width: 720, height: 900))
        let second = LayoutEngine.frame(for: .left, current: first, screen: screen)
        #expect(second == CGRect(x: 0, y: 25, width: 960, height: 900))
        let third = LayoutEngine.frame(for: .left, current: second, screen: screen)
        #expect(third == CGRect(x: 0, y: 25, width: 480, height: 900))
        #expect(LayoutEngine.frame(for: .left, current: third, screen: screen) == first)
    }

    @Test func rightAlignsToRightEdge() {
        let first = LayoutEngine.frame(for: .right, current: somewhere, screen: screen)
        #expect(first == CGRect(x: 720, y: 25, width: 720, height: 900))
        let second = LayoutEngine.frame(for: .right, current: first, screen: screen)
        #expect(second == CGRect(x: 480, y: 25, width: 960, height: 900))
    }

    @Test func upAndDownCycleHeight() {
        let up = LayoutEngine.frame(for: .up, current: somewhere, screen: screen)
        #expect(up == CGRect(x: 0, y: 25, width: 1440, height: 450))
        #expect(
            LayoutEngine.frame(for: .up, current: up, screen: screen) == CGRect(x: 0, y: 25, width: 1440, height: 600))
        let down = LayoutEngine.frame(for: .down, current: somewhere, screen: screen)
        #expect(down == CGRect(x: 0, y: 475, width: 1440, height: 450))
        #expect(
            LayoutEngine.frame(for: .down, current: down, screen: screen)
                == CGRect(x: 0, y: 325, width: 1440, height: 600))
    }

    @Test func toleranceTreatsNearFrameAsMatch() {
        let almostHalf = CGRect(x: 1, y: 26, width: 719, height: 899)
        #expect(
            LayoutEngine.frame(for: .left, current: almostHalf, screen: screen)
                == CGRect(x: 0, y: 25, width: 960, height: 900))
        let tooFar = CGRect(x: 3, y: 25, width: 720, height: 900)
        #expect(
            LayoutEngine.frame(for: .left, current: tooFar, screen: screen)
                == CGRect(x: 0, y: 25, width: 720, height: 900))
    }

    @Test func maximizeFillsScreen() {
        #expect(LayoutEngine.frame(for: .maximize, current: somewhere, screen: screen) == screen)
    }

    @Test func oversizedWindowStartsCycle() {
        let huge = CGRect(x: -100, y: -100, width: 3000, height: 2000)
        #expect(
            LayoutEngine.frame(for: .left, current: huge, screen: screen)
                == CGRect(x: 0, y: 25, width: 720, height: 900))
    }

    @Test func roundsToIntegers() {
        let odd = CGRect(x: 0, y: 0, width: 1001, height: 701)
        let frame = LayoutEngine.frame(for: .left, current: somewhere, screen: odd)
        #expect(frame.width == 501 || frame.width == 500)
        #expect(frame.width == frame.width.rounded())
    }

    @Test func moveKeepsRelativeOriginAndSize() {
        let from = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let to = CGRect(x: 1440, y: 0, width: 2560, height: 1440)
        let current = CGRect(x: 144, y: 90, width: 800, height: 600)
        #expect(
            LayoutEngine.frameMovingToDisplay(current: current, from: from, to: to)
                == CGRect(x: 1696, y: 144, width: 800, height: 600))
    }

    @Test func moveShrinksAndClampsToFit() {
        let from = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let to = CGRect(x: 2560, y: 0, width: 1440, height: 900)
        let current = CGRect(x: 2000, y: 1000, width: 1600, height: 1000)
        let moved = LayoutEngine.frameMovingToDisplay(current: current, from: from, to: to)
        #expect(moved == CGRect(x: 2560, y: 0, width: 1440, height: 900))
    }

    @Test func moveFromDegenerateRectDoesNotDivideByZero() {
        let from = CGRect(x: 0, y: 0, width: 0, height: 0)
        let to = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let moved = LayoutEngine.frameMovingToDisplay(
            current: CGRect(x: 10, y: 10, width: 100, height: 100), from: from, to: to)
        #expect(moved == CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    @Test func windowCommandMapsToLayoutAction() {
        #expect(WindowCommand.left.layoutAction == .left)
        #expect(WindowCommand.maximize.layoutAction == .maximize)
        #expect(WindowCommand.nextDisplay.layoutAction == nil)
    }

    @Test func screenIndexPicksLargestOverlap() {
        // 主ディスプレイに 140pt、外部ディスプレイに 660pt 掛かっている
        let straddling = CGRect(x: 1300, y: 100, width: 800, height: 600)
        #expect(LayoutEngine.screenIndex(containing: straddling, in: [screen, external]) == 1)
        #expect(LayoutEngine.screenIndex(containing: somewhere, in: [screen, external]) == 0)
    }

    @Test func screenIndexFallsBackToPrimary() {
        let offscreen = CGRect(x: -5000, y: -5000, width: 100, height: 100)
        #expect(LayoutEngine.screenIndex(containing: offscreen, in: [external, screen]) == 0)
    }

    @Test func targetLaysOutOnTheScreenHoldingTheWindow() {
        let onExternal = CGRect(x: 1600, y: 100, width: 800, height: 600)
        #expect(
            LayoutEngine.target(for: .left, current: onExternal, screens: [screen, external])
                == CGRect(x: 1440, y: 0, width: 1280, height: 1440))
        #expect(LayoutEngine.target(for: .maximize, current: somewhere, screens: [screen, external]) == screen)
    }

    @Test func nextDisplayWrapsAround() {
        #expect(
            LayoutEngine.target(for: .nextDisplay, current: somewhere, screens: [screen, external])
                == CGRect(x: 1618, y: 120, width: 500, height: 400))
        let onExternal = CGRect(x: 1440, y: 0, width: 1280, height: 720)
        #expect(
            LayoutEngine.target(for: .nextDisplay, current: onExternal, screens: [screen, external])
                == CGRect(x: 0, y: 25, width: 1280, height: 720))
    }

    @Test func targetIsNilWithoutAnotherDisplay() {
        #expect(LayoutEngine.target(for: .nextDisplay, current: somewhere, screens: [screen]) == nil)
        #expect(LayoutEngine.target(for: .left, current: somewhere, screens: []) == nil)
    }

    @Test func layoutCommandsWorkOnSingleDisplay() {
        #expect(
            LayoutEngine.target(for: .left, current: somewhere, screens: [screen])
                == CGRect(x: 0, y: 25, width: 720, height: 900))
    }
}
