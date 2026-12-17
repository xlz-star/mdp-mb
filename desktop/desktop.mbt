///|
#borrow(op, arg)
extern "C" fn request(op : Bytes, arg : Bytes) -> Bytes = "mdp_request"

///|
#borrow(src, dest)
extern "C" fn publish_file(src : Bytes, dest : Bytes, overwrite : Bool) -> Bool = "mdp_publish"

///|
extern "C" fn native_install(fnref : FuncRef[() -> Unit]) -> Unit = "mdp_install"

///|
let handler : Ref[((String) -> Unit)?] = Ref(None)

///|
fn encoded(text : String) -> Bytes {
  @utf8.encode(text + "\u0000")
}

///|
pub fn perform(operation : String, argument~ : String = "") -> String {
  @utf8.decode_lossy(request(encoded(operation), encoded(argument)))
}

///|
pub fn publish(temp : String, path : String, overwrite : Bool) -> Bool {
  publish_file(encoded(temp), encoded(path), overwrite)
}

///|
pub let mac : Bool = perform("platform") == "mac"

///|
fn dispatch() -> Unit {
  if handler.val is Some(callback) {
    callback(perform("pending"))
  }
}

///|
pub fn install(callback : (String) -> Unit) -> Unit {
  handler.val = Some(callback)
  native_install(fn() { dispatch() })
}

///|
pub fn shutdown() -> Unit {
  handler.val = None
}
