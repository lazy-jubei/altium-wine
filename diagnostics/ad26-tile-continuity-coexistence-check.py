#!/usr/bin/env python3
"""Exercise exact main C gate and extracted Objective-C hold guard with mock state only."""
from pathlib import Path
import subprocess
import argparse
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("--source",type=Path,required=True)
parser.add_argument("--out",type=Path,required=True)
args=parser.parse_args()
repo=Path(__file__).resolve().parents[1]
source=args.source.resolve(strict=True)
out=args.out.resolve()
if out.exists() or out==repo or repo in out.parents or out==source or source in out.parents or (Path.home()/"AltiumWine") in out.parents:
    raise SystemExit("Use a new separate review output directory.")
d=source/'dlls/winemac.drv'
m=(d/'macdrv_main.c').read_text(); w=(d/'cocoa_window.m').read_text(); p=(d/'cocoa_schematicpan.m').read_text()
def extract(text,start,end):
 a=text.index(start); b=text.index(end,a);return text[a:b]
gate='bool combined_review = false;\n'+extract(m,'#if defined(AD26_VISUAL_CONTINUITY_REVIEW_ENABLED) && defined(AD26_TILE_CONTINUITY_COEXISTENCE_REVIEW)\n        const char *combined_option', '#endif')+'#endif\n'
guard=extract(w,'        if (macdrv_ad26_gdi_tile_process_enabled())\n        {\n            macdrv_ad26_gdi_tile_cancel_view(self, true);','        /* Recheck after enumerating peers;')
block=extract(w,'bool macdrv_ad26_gdi_tile_blocked_by_hold(id view)','bool macdrv_ad26_gdi_tile_has_backing')
# Exact guards must still surround dirty assignment and existing lifetime.
assert 'retiredClients.count || (shapeImage && !cropped)' in w
assert w.index(guard) < w.index('remaining = 140 -') < w.index('[retiredClients addObject:view];',w.index(guard))
assert p.count('macdrv_ad26_gdi_tile_blocked_by_hold(')==3
assert 'if (ad26_tile_pending_window.contentView == view) ad26_tile_clear_pending();' in p
assert 'if (ad26_tile_view == view) ad26_tile_end(restore);' in p
assert 'if (same_ticks) ad26_tile_clear_pending();' in p
assert 'if (tile_result == 2) return;' in w
assert '[self ad26DropTiles];\n                [CATransaction commit];' in w
# Compile exact process gate in all compile-flag permutations.
out.mkdir(parents=True,exist_ok=False)
(out/'gate.c').write_text('''#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
static bool gate(bool tile_enabled) {
'''+gate+'''
return combined_review;
}
int main(void) {
    const char *options[] = {NULL, "", "0", "1", "2", "yes"};
    for (int tile=0;tile<2;tile++) for (int i=0;i<6;i++) {
        if (options[i]) setenv("AD26_TILE_CONTINUITY_COEXISTENCE",options[i],1);
        else unsetenv("AD26_TILE_CONTINUITY_COEXISTENCE");
#if defined(AD26_VISUAL_CONTINUITY_REVIEW_ENABLED) && defined(AD26_TILE_CONTINUITY_COEXISTENCE_REVIEW)
        assert(gate(tile)==(tile && i==3));
#else
        assert(!gate(tile));
#endif
    }
}
''')
for flags in [[],['-DAD26_VISUAL_CONTINUITY_REVIEW_ENABLED=1'],['-DAD26_TILE_CONTINUITY_COEXISTENCE_REVIEW=1'],['-DAD26_VISUAL_CONTINUITY_REVIEW_ENABLED=1','-DAD26_TILE_CONTINUITY_COEXISTENCE_REVIEW=1']]:
 subprocess.run(['/usr/bin/clang','-Wall','-Werror',*[f for f in flags],str(out/'gate.c'),'-o',str(out/'gate')],check=True)
 subprocess.run([str(out/'gate')],check=True)
# Actual extracted ObjC guard and blocked-by-hold function, using a fake
# NSObject rather than NSView/AppKit, no window/event/display/controller.
(out/'guard.m').write_text('''#import <Foundation/Foundation.h>
#include <stdbool.h>
#include <assert.h>
static int enabled, cancelled, requested, rejected;
static id cancelled_root;
static bool macdrv_ad26_gdi_tile_process_enabled(void) {return enabled;}
static void macdrv_ad26_gdi_tile_cancel_view(id root,bool restore) {assert(restore);cancelled++;cancelled_root=root;}
static void trace_client_view(const char *op,id view,const char *reason,int a,int b) {
 assert(!strcmp(op,"visual-continuity-reject"));
 assert(!strcmp(reason,"tile-backing-awaiting-full-restore")); rejected++;
}
@interface WineContentView : NSObject { @public id ad26TileHost; BOOL held; }
-(BOOL)hasVisualContinuityHold;
-(BOOL)permit:(id)view;
-(void)setNeedsDisplay:(BOOL)yes;
@end
@implementation WineContentView
-(BOOL)hasVisualContinuityHold {return held;}
-(void)setNeedsDisplay:(BOOL)yes {assert(yes); requested++;}
-(BOOL)permit:(id)view {
'''+guard+'''
return YES;
}
@end
'''+block+'''
int main(void) {
 @autoreleasepool {
 WineContentView *root=[WineContentView new]; NSObject *other=[NSObject new];
 for (int e=0;e<2;e++) for (int host=0;host<2;host++) for (int held=0;held<2;held++) {
   enabled=e; root->ad26TileHost=host?other:nil; root->held=held;
   cancelled=requested=rejected=0;cancelled_root=nil;
   assert([root permit:other]==!(e&&host));
   assert(cancelled==e && requested==(e&&host) && rejected==(e&&host));
   assert(cancelled_root==(e?root:nil));
   assert(macdrv_ad26_gdi_tile_blocked_by_hold(root)==held);
   assert(!macdrv_ad26_gdi_tile_blocked_by_hold(other));
   assert(!macdrv_ad26_gdi_tile_blocked_by_hold(nil));
 }
 [root release];[other release];
 }
}
''')
subprocess.run(['/usr/bin/clang','-framework','Foundation','-Wall','-Werror',str(out/'guard.m'),'-o',str(out/'guard')],check=True)
subprocess.run([str(out/'guard')],check=True)
print('PASS 48 compile/runtime gate permutations and 8 exact mock hold/host states; cancellation before deadline, delayed confirm exclusion, dirty fallback ordering.')
