//
//  ReduceMotion.swift
//  InstaReply
//
//  Helpers that respect the system "Reduce Motion" setting.
//

import SwiftUI

private struct MotionAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// Like `.animation(_:value:)`, but disabled when Reduce Motion is on.
    func motionAnimation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(MotionAnimationModifier(animation: animation, value: value))
    }

    /// Replaces slide/scale transitions with a plain fade when Reduce Motion is on.
    func motionTransition(_ transition: AnyTransition, reduceMotion: Bool) -> some View {
        self.transition(reduceMotion ? .opacity : transition)
    }
}

/// `withAnimation` that skips the animation when Reduce Motion is on.
func withMotionAnimation<Result>(
    _ animation: Animation? = .default,
    reduceMotion: Bool,
    _ body: () throws -> Result
) rethrows -> Result {
    try withAnimation(reduceMotion ? nil : animation, body)
}
