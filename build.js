const mobile = ["IOS", "ANDROID", "OHOS"].some(name => process.env[`GPUI_MBT_${name}`] === "1");
const mac = !mobile && process.platform === "darwin";
const sdl = process.env.SDL3_DIR?.replaceAll("\\", "/");
let flags = "";
if (mac) flags = "-ObjC -fobjc-arc -DMDP_APPKIT";
else if (mobile) flags = "-DMDP_MOBILE";
else if (process.platform === "win32") flags = `/utf-8 /std:c11${sdl ? ` /I"${sdl}/include"` : ""}`;
console.log(JSON.stringify({
  vars: { NATIVE_FLAGS: flags },
  link_configs: mac ? [{ package: "local/mdp/desktop", link_flags: "-framework AppKit" }] : [],
}));
