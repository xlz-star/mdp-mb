///|
/// 两个可滚动文档之间的纵向位置对应关系。
pub struct Pair {
  priv mut left : Float
  priv mut right : Float
  priv mut limits : (Float, Float)
  priv mut follow_right : Bool
}

///|
pub fn Pair::new() -> Pair {
  { left: 0, right: 0, limits: (0, 0), follow_right: false, }
}

///|
/// 根据对应块的位置映射视口顶部。加入文档两端以确保较短的视图也能到达末行，插值时跳过零高度块。
fn project(
  value : Float,
  from : Array[Float],
  to : Array[Float],
  limit : Float,
  target : Float,
) -> Float {
  if value <= 0 || target <= 0 {
    return 0
  }
  if value >= limit {
    return target
  }
  let mut x = 0.0F
  let mut y = 0.0F
  for i in 0..<from.length().min(to.length()) {
    let next = from[i]
    let dest = to[i]
    if next >= limit || dest >= target {
      break
    }
    if next <= x || dest <= y {
      continue
    }
    if next > value {
      return y + (value - x) / (next - x) * (dest - y)
    }
    x = next
    y = dest
  }
  y + (value - x) / (limit - x) * (target - y)
}

///|
pub fn Pair::sync(
  self : Pair,
  a : @ui.ScrollHandle,
  b : @ui.ScrollHandle,
  source : Array[Float],
  preview : Array[Float],
) -> Unit {
  let left = a.offset()
  let right = b.offset()
  let limits = (a.max_offset(), b.max_offset())
  if left != self.left {
    self.follow_right = false
  } else if right != self.right {
    self.follow_right = true
  } else if self.limits == limits {
    return
  }
  self.limits = limits
  if self.follow_right && limits.1 > 0 {
    a.scroll_to(project(right, preview, source, limits.1, limits.0))
  } else if !self.follow_right && limits.0 > 0 {
    b.scroll_to(project(left, source, preview, limits.0, limits.1))
  }
  self.left = a.offset()
  self.right = b.offset()
}

///|
test "non-uniform block heights, collapsed items, and unequal scroll ranges" {
  let a = [10.0F, 30.0F, 40.0F, 60.0F, 120.0F]
  let b = [10.0F, 50.0F, 50.0F, 80.0F, 250.0F]
  assert_eq(project(20, a, b, 100, 200), 30.0F)
  assert_eq(project(30, b, a, 200, 100), 20.0F)
  assert_eq(project(50, b, a, 200, 100), 30.0F)
  assert_eq(project(100, a, b, 100, 200), 200.0F)
  assert_eq(project(80, a, b, 100, 200), 140.0F)
}
