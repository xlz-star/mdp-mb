// 应用菜单、Finder 和文件原子替换。窗口生命周期由 Moonbow 管理。
#include "moonbit.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <sys/stat.h>
#include <unistd.h>
#endif

static moonbit_bytes_t copy_text(const char *s) {
  if (!s || !*s) return moonbit_empty_int8_array;
  size_t n = strlen(s);
  moonbit_bytes_t b = moonbit_make_bytes_raw((int32_t)n);
  memcpy(b, s, n);
  return b;
}

int32_t mdp_publish(moonbit_bytes_t a, moonbit_bytes_t b, int32_t overwrite) {
#ifdef _WIN32
  wchar_t src[32768], dest[32768];
  if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (char *)a, -1, src, 32768) ||
      !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (char *)b, -1, dest, 32768)) return 0;
  return MoveFileExW(src, dest, MOVEFILE_WRITE_THROUGH | (overwrite ? MOVEFILE_REPLACE_EXISTING : 0)) != 0;
#else
  const char *src = (const char *)a, *dest = (const char *)b;
  if (!overwrite) {
    if (link(src, dest) != 0) return 0;
    unlink(src);
    return 1;
  }
  struct stat st;
  if (lstat(dest, &st) == 0) {
    if (!S_ISREG(st.st_mode) || access(dest, W_OK) != 0 || chmod(src, st.st_mode & 0777) != 0) return 0;
  }
  return rename(src, dest) == 0;
#endif
}

#ifdef MDP_APPKIT
#import <AppKit/AppKit.h>

@interface MDPDelegate : NSObject <NSApplicationDelegate>
@property(strong) id previous;
@end
static MDPDelegate *appDelegate;
static NSMenu *recent;
static void (*dispatchAction)(void);
static NSString *pending;
static void sendCommand(NSString *command) {
  dispatch_async(dispatch_get_main_queue(), ^{
    if (dispatchAction && !NSApp.modalWindow) {
      pending = command;
      dispatchAction();
      pending = nil;
    }
  });
}
@implementation MDPDelegate
- (BOOL)respondsToSelector:(SEL)sel { return [super respondsToSelector:sel] || [_previous respondsToSelector:sel]; }
- (id)forwardingTargetForSelector:(SEL)sel { return _previous; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
  sendCommand(@"quit"); return NSTerminateCancel;
}
- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)files {
  for (NSString *path in files) sendCommand([@"path:" stringByAppendingString:path]);
  [app replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}
- (void)performCommand:(NSMenuItem *)item {
  NSString *action = item.representedObject;
  if (NSApp.modalWindow) {
    // 打开系统文件面板时让 AppKit 自己处理编辑命令。
    NSDictionary *edit = @{@"cmd-z":@"undo:", @"cmd-shift-z":@"redo:",
      @"cmd-x":@"cut:", @"cmd-c":@"copy:", @"cmd-v":@"paste:", @"cmd-a":@"selectAll:"};
    NSString *selector = edit[action];
    if (selector) [NSApp sendAction:NSSelectorFromString(selector) to:nil from:item];
    return;
  }
  sendCommand(action);
}
@end

static NSMenu *submenu(NSMenu *parent, NSString *name) {
  NSMenuItem *item = [parent addItemWithTitle:name action:NULL keyEquivalent:@""];
  item.submenu = [[NSMenu alloc] initWithTitle:name];
  return item.submenu;
}
static void command(NSMenu *menu, NSString *name, NSString *key, NSString *action) {
  NSMenuItem *item = [menu addItemWithTitle:name action:@selector(performCommand:) keyEquivalent:key];
  item.target = appDelegate;
  item.representedObject = action;
}
void mdp_install(void (*fn)(void)) {
  dispatchAction = fn;
  appDelegate = [MDPDelegate new];
  appDelegate.previous = NSApp.delegate;
  NSApp.delegate = appDelegate;
  NSMenu *bar = [NSMenu new];
  NSMenu *app = submenu(bar, @"mdp");
  command(app,@"About mdp",@"",@"about");
  command(app,@"Settings…",@",",@"settings");
  [app addItem:NSMenuItem.separatorItem];
  [app addItemWithTitle:@"Hide mdp" action:@selector(hide:) keyEquivalent:@"h"];
  command(app,@"Quit mdp",@"q",@"quit");
  NSMenu *file = submenu(bar,@"File");
  command(file,@"New Window",@"n",@"new");
  command(file,@"New Tab",@"t",@"new-tab");
  command(file,@"Open…",@"o",@"open");
  recent = submenu(file,@"Open Recent");
  [file addItem:NSMenuItem.separatorItem];
  command(file,@"Save",@"s",@"save");
  command(file,@"Save As…",@"S",@"save-as");
  command(file,@"Reveal in Finder",@"R",@"reveal");
  command(file,@"Close Document",@"w",@"close");
  NSMenu *edit = submenu(bar,@"Edit");
  command(edit,@"Undo",@"z",@"cmd-z");
  command(edit,@"Redo",@"Z",@"cmd-shift-z");
  [edit addItem:NSMenuItem.separatorItem];
  command(edit,@"Cut",@"x",@"cmd-x");
  command(edit,@"Copy",@"c",@"cmd-c");
  command(edit,@"Paste",@"v",@"cmd-v");
  command(edit,@"Select All",@"a",@"cmd-a");
  command(edit,@"Find…",@"f",@"find");
  NSMenu *view = submenu(bar,@"View");
  command(view,@"Toggle Editor",@"E",@"toggle");
  command(view,@"Larger Text",@"+",@"larger");
  command(view,@"Smaller Text",@"-",@"smaller");
  command(view,@"Actual Size",@"0",@"reset");
  NSMenuItem *full = [view addItemWithTitle:@"Toggle Full Screen" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
  full.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
  NSMenu *windows = submenu(bar,@"Window");
  [windows addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [windows addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
  command(windows,@"Documents…",@"",@"documents");
  NSApp.mainMenu = bar;
  NSApp.windowsMenu = windows;
}

static NSString *request(NSString *op, NSString *arg) {
  if ([op isEqualToString:@"platform"]) return @"mac";
  if ([op isEqualToString:@"pending"]) return pending;
  if ([op isEqualToString:@"fonts"]) return [NSFontManager.sharedFontManager.availableFontFamilies componentsJoinedByString:@"\n"];
  if ([op isEqualToString:@"clear-recent"]) [recent removeAllItems];
  else if ([op isEqualToString:@"recent"]) command(recent,arg,@"",[@"path:" stringByAppendingString:arg]);
  else if ([op isEqualToString:@"reveal"]) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:arg]]];
  else if ([op isEqualToString:@"url"]) {
    NSURL *url = [NSURL URLWithString:arg];
    if (!url || ![NSWorkspace.sharedWorkspace openURL:url]) return @"error";
  }
  return nil;
}
moonbit_bytes_t mdp_request(moonbit_bytes_t op, moonbit_bytes_t arg) {
  @autoreleasepool {
    NSString *value = request([NSString stringWithUTF8String:(char *)op], [NSString stringWithUTF8String:(char *)arg]);
    return copy_text(value.UTF8String);
  }
}
#else
#ifndef MDP_MOBILE
#include <SDL3/SDL.h>
#endif
void mdp_install(void (*fn)(void)) { (void)fn; }
moonbit_bytes_t mdp_request(moonbit_bytes_t op, moonbit_bytes_t arg) {
#ifndef MDP_MOBILE
  if (!strcmp((char *)op,"url")) {
    if (!SDL_OpenURL((char *)arg)) return copy_text("error");
  }
#endif
  return moonbit_empty_int8_array;
}
#endif
