ObjC.import('AppKit');
function run(argv) {
  const img = $.NSImage.alloc.initWithContentsOfFile(argv[0]);
  if (!img || img.isNil()) return "no image";
  const ws = $.NSWorkspace.sharedWorkspace;
  return argv.slice(1).map(p => p + ": " + ws.setIconForFileOptions(img, p, 0)).join("\n");
}
