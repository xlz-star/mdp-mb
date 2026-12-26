name = "local/mdp"

version = "0.1.0"

license = "MIT"

description = "A MoonBit / Moonbow adaptation of Eric Hamiter's mdp (ehamiter/mdp at 6368a4fa)."

preferred_target = "native"

import {
  "xlz-star/moonbow@0.13.0",
  "xlz-star/scrollsync@0.1.0",
  "moonbitlang/x@0.5.9",
  "moonbitstack/moonmd@0.2.1",
  "moonbitstack/moonimage@0.2.1",
}

options(
  "--moonbit-unstable-prebuild": "build.js",
)
