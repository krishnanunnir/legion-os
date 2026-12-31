//! Interruptible damped spring-physics solver for 144 Hz mobile transitions.
//!
//! Uses semi-implicit Euler sub-stepping at 1 ms increments so springs remain
//! unconditionally stable regardless of frame rate (60 / 120 / 144 Hz or
//! emulator jitter) and preserve momentum seamlessly when retargeted mid-flight.

#[derive(Debug, Clone, Copy)]
pub struct Spring {
    pub value: f64,
    pub target: f64,
    pub velocity: f64,
    pub stiffness: f64,
    pub damping: f64,
}

impl Spring {
    /// Snappy Android-16-style critically-damped UI spring (fast settle, no wobble).
    pub fn snappy(initial: f64) -> Self {
        Self {
            value: initial,
            target: initial,
            velocity: 0.0,
            stiffness: 380.0,
            damping: 36.0,
        }
    }

    /// Expressive launch/morph spring with tiny organic overshoot.
    pub fn expressive(initial: f64) -> Self {
        Self {
            value: initial,
            target: initial,
            velocity: 0.0,
            stiffness: 300.0,
            damping: 28.0,
        }
    }

    /// Smooth shade / drawer spring.
    pub fn gentle(initial: f64) -> Self {
        Self {
            value: initial,
            target: initial,
            velocity: 0.0,
            stiffness: 260.0,
            damping: 30.0,
        }
    }

    pub fn set_target(&mut self, target: f64) {
        self.target = target;
    }

    pub fn set_immediate(&mut self, value: f64) {
        self.value = value;
        self.target = value;
        self.velocity = 0.0;
    }

    pub fn impulse(&mut self, delta_v: f64) {
        self.velocity += delta_v;
    }

    pub fn is_settled(&self) -> bool {
        (self.value - self.target).abs() < 0.001 && self.velocity.abs() < 0.005
    }

    /// Advance spring by `dt_secs`. Returns `true` if still animating.
    pub fn step(&mut self, dt_secs: f64) -> bool {
        let dt = dt_secs.clamp(0.0, 0.05);
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        // Sub-step at <= 1ms for rock-solid numerical stability at high stiffness
        let substeps = ((dt / 0.001).ceil() as u32).max(1);
        let h = dt / (substeps as f64);
        for _ in 0..substeps {
            let force = -self.stiffness * (self.value - self.target) - self.damping * self.velocity;
            self.velocity += force * h;
            self.value += self.velocity * h;
        }
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        true
    }
}

#[derive(Debug, Clone, Copy)]
pub struct RectF {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl RectF {
    pub fn new(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self { x, y, w, h }
    }

    pub fn contains(&self, px: f64, py: f64) -> bool {
        px >= self.x && px <= self.x + self.w && py >= self.y && py <= self.y + self.h
    }

    pub fn lerp(a: RectF, b: RectF, t: f64) -> RectF {
        RectF {
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            w: a.w + (b.w - a.w) * t,
            h: a.h + (b.h - a.h) * t,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn spring_converges_to_target() {
        let mut s = Spring::expressive(0.0);
        s.set_target(1.0);
        for _ in 0..180 {
            s.step(1.0 / 120.0);
        }
        assert!(s.is_settled(), "spring did not settle: {:?}", s);
        assert!((s.value - 1.0).abs() < 0.002);
    }

    #[test]
    fn spring_retarget_preserves_velocity() {
        let mut s = Spring::snappy(0.0);
        s.set_target(1.0);
        for _ in 0..10 {
            s.step(1.0 / 120.0);
        }
        let v_mid = s.velocity;
        assert!(v_mid > 0.5);
        s.set_target(0.0);
        assert_eq!(s.velocity, v_mid);
        for _ in 0..240 {
            s.step(1.0 / 120.0);
        }
        assert!((s.value - 0.0).abs() < 0.002);
    }
}
