import 'package:flutter/widgets.dart';

/// Spring values matched to src/lib/motion.ts.
/// Something heavy carried by hand.
const carrySpring = SpringDescription(mass: 1, stiffness: 95, damping: 18);

/// Everyday moves: there before you wait for it.
const quickSpring = SpringDescription(mass: 1, stiffness: 520, damping: 40);

/// Paper sliding in under a hand.
const slideSpring = SpringDescription(mass: 1, stiffness: 300, damping: 34);

/// A hanging key swinging around its ring and settling.
const swingSpring = SpringDescription(mass: 1, stiffness: 62, damping: 3.4);

/// Gentle lift off a hook while a request is in flight.
const liftSpring = SpringDescription(mass: 1, stiffness: 500, damping: 26);

/// Wall arrival spring when changing days.
const hangSpring = SpringDescription(mass: 1, stiffness: 480, damping: 26);

/// Tag flip spring when a key becomes yours.
const flipSpring = SpringDescription(mass: 1, stiffness: 70, damping: 13);

/// True when the phone asks for less motion. Everything still completes immediately.
bool reducedMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Standard spring tolerance for rotation in degrees.
const swingTolerance = Tolerance(distance: 0.05, velocity: 0.5);

/// Standard spring tolerance for flight progress (0..1).
const carryTolerance = Tolerance(distance: 0.002, velocity: 0.02);
