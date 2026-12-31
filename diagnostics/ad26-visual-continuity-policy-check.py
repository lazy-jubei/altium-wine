#!/usr/bin/env python3
"""Pure local review checks of the actually patched Wine source; no Wine/UI."""
from pathlib import Path
import argparse
import re
import subprocess

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("--source", required=True, type=Path, help="fully patched Wine source root")
p.add_argument("--out", required=True, type=Path, help="new private scratch directory")
args = p.parse_args()
repo = Path(__file__).resolve().parents[1]
source, out = args.source.resolve(strict=True), args.out.resolve()
if (out.exists() or repo == out or repo in out.parents or source == out or
        source in out.parents or (Path.home() / "AltiumWine") in out.parents):
    raise SystemExit("Use a new separate output directory, not repo/source/production.")
s = source / "dlls/winemac.drv"
m = (s / "macdrv_main.c").read_text()
w = (s / "window.c").read_text()
c = (s / "cocoa_window.m").read_text()
app = (s / "cocoa_app.m").read_text()
builder = (repo / "build-patched-wine.sh").read_text()
patches = re.search(r'^SOURCE_PATCHES="([^"]+)"', builder, re.M).group(1).split()
assert patches[-4:] == [
    "0071-winemac-ad26-schematic-dirty-tiles.patch",
    "0072-winemac-ad26-visual-continuity-review.patch",
    "0073-winemac-ad26-tile-continuity-coexistence-review.patch",
    "0074-winemac-ad26-schematic-release-admission-review.patch",
]
assert len(patches) == len(set(patches)) == 61
assert "0069-comdlg32-ad-native-local-picker.patch" not in patches
assert "SCHEMATIC_REVIEW_BUILD=0" in builder
assert 'if [ "$SCHEMATIC_REVIEW_BUILD" = 1 ]; then' in builder
assert "#ifdef AD26_VISUAL_CONTINUITY_REVIEW_ENABLED" in w
assert 'AD26_VISUAL_BINDER_CONTINUITY' in w
assert 'macdrv_visual_retention_set_process(exact_x2 && (!release_profile || release_ready) &&' in m
assert 'macdrv_handoff_layer_set_process(trace_option && !strcmp(trace_option, "1") && exact_x2 &&' in m
assert '(!tile_enabled || combined_review));' in m
assert 'macdrv_ad26_gdi_tile_set_process(tile_enabled)' in m
assert 'u"X2.exe"' in m
assert "macdrv_visual_continuity_ready()" in w
assert "pattern ? macdrv_visual_continuity_admit() : 0" in w
assert "return self.clientRetired ? nil : [super hitTest:point];" in c
assert "visual-view-dispose" in c and "visual-continuity-destroyed" in c
assert "visual_click_outside_canvas" in c
assert "if (![wineController handleEvent:anEvent])" in app
assert ('SchView/TSCHView_GraphicalForm/TViewComponent/TdxTabSheet/'
        'TBinderViewControl/TBinderView/TXPExtPanel/TDocumentForm') in w

def between(text, begin, end):
    assert text.count(begin) == text.count(end) == 1, (begin, end)
    a = text.index(begin)
    b = text.index(end, a)
    return text[a:b]

# Extract actual compiled helpers, not copies of their policy.
parts = [
    between(w, "struct binder_snapshot\n{", "static HWND binder_schematic_child"),
    between(w, "#define AD26_BINDER_HIDE_STATE", "static bool visual_retention_process"),
    between(c, "static unsigned int visual_continuity_take_token", "bool macdrv_visual_continuity_ready"),
    between(c, "static int visual_continuity_delta", "static unsigned int visual_continuity_reorder_increment"),
    between(c, "static unsigned int visual_continuity_reorder_increment", "static void trace_visual_continuity_release"),
    between(c, "#define VISUAL_SAFE_REORDER_MASK", "void macdrv_set_view_superview"),
    between(c, "enum visual_click_stage", "static struct visual_click_sequence visual_click;"),
    between(c, "static bool visual_click_location_near", "static bool visual_click_outside_canvas"),
]
test = r'''
#include <assert.h>
#include <stdbool.h>
#include <math.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
typedef void *HWND;
typedef bool BOOL;
enum { NSEventTypeLeftMouseDown=1, NSEventTypeLeftMouseUp=2 };
''' + "\n".join(parts) + r'''
int main(void) {
    HWND old=(HWND)1, tab=(HWND)2, binder=(HWND)3, other=(HWND)4;
    struct binder_snapshot ok={.binder=binder,.tab=tab,.style_tab=tab,.style_peer=old,
        .state=675,.effective_count=0,.style_count=1,.sibling_count=3,
        .stop="binder-not-effectively-visible"};
    struct binder_snapshot t=ok;
    assert(binder_visual_continuity_pattern(&t,old));
    for(unsigned i=0;i<10;i++){
        t=ok;t.state^=1u<<i;assert(!binder_visual_continuity_pattern(&t,old));
    }
    t=ok;t.state=1023;t.effective_count=2;t.style_count=2;
    assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.style_peer=other;assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.style_tab=other;assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.style_count=0;assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.effective_count=-1;assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.sibling_count=1;assert(!binder_visual_continuity_pattern(&t,old));
    t=ok;t.stop="sibling-limit";assert(!binder_visual_continuity_pattern(&t,old));
    assert(!binder_visual_continuity_pattern(&ok,0));
    /* Cold PCB shares the exact pattern: accepted continuity, NOT destination proof. */
    assert(binder_visual_continuity_pattern(&ok,old));

    unsigned int ordinary=0, admitted=0, rejected=0, routine=0;
    for(unsigned i=1;i<=256;i++)assert(visual_continuity_take_token(&ordinary,256)==i);
    assert(!visual_continuity_take_token(&ordinary,256));
    for(unsigned i=1;i<=32;i++){
        for(unsigned j=0;j<80;j++)routine=visual_continuity_reorder_increment(routine);
        assert(visual_continuity_take_token(&admitted,32)==i);
        assert(visual_continuity_take_token(&rejected,32)==i);
    }
    assert(routine==2560 && ordinary==256);
    assert(!visual_continuity_take_token(&admitted,32));
    assert(!visual_continuity_take_token(&rejected,32));
    assert(visual_continuity_reorder_increment(INT_MAX)==INT_MAX);
    assert(visual_continuity_delta(1000,1140)==140);
    assert(visual_continuity_delta(1000,999)==-1);
    assert(visual_continuity_delta(0,1140)==-1);
    assert(visual_continuity_delta(1,(unsigned long long)INT_MAX+2)==INT_MAX);
    assert(visual_continuity_safe_reorder(511));
    for(unsigned i=0;i<9;i++)assert(!visual_continuity_safe_reorder(511u^(1u<<i)));

    struct visual_click_sequence c={7,1000,1000,VISUAL_CLICK_FIRST_DOWN,42,100,200,100,200,1.0,1.0,.5};
    assert(visual_click_next_stage(&c,2,1,42,101,200,1.01,.5,1010)==VISUAL_CLICK_FIRST_UP);
    c.stage=VISUAL_CLICK_FIRST_UP;c.last_time=1.01;c.last_ms=1010;
    assert(visual_click_next_stage(&c,1,2,42,101,200,1.11,.5,1110)==VISUAL_CLICK_SECOND_DOWN);
    assert(!visual_click_next_stage(&c,1,2,43,101,200,1.11,.5,1110));
    assert(!visual_click_next_stage(&c,1,2,42,103,200,1.11,.5,1110));
    assert(!visual_click_next_stage(&c,1,2,42,101,200,1.001,.5,1110));
    assert(!visual_click_next_stage(&c,1,2,42,101,200,1.51,.5,1110));
    assert(!visual_click_next_stage(&c,1,2,42,101,200,1.11,.05,1110));
    assert(!visual_click_next_stage(&c,1,2,42,NAN,200,1.11,.5,1110));
    assert(!visual_click_next_stage(&c,1,2,42,101,200,1.11,.5,1510));
    assert(!visual_click_next_stage(&c,1,1,42,101,200,1.11,.5,1110));
    assert(!visual_click_next_stage(&c,2,2,42,101,200,1.11,.5,1110));
    assert(!strcmp(visual_click_pair_failure(&c,1,2,43,101,200),"origin-native-window-mismatch"));
    assert(!strcmp(visual_click_pair_failure(&c,1,2,42,103,200),"origin-click-tolerance"));
    c.stage=VISUAL_CLICK_SECOND_DOWN;c.last_time=1.11;c.last_ms=1110;
    assert(visual_click_next_stage(&c,2,2,42,100,200,1.12,.5,1120)==VISUAL_CLICK_FINISHED);
    c.stage=VISUAL_CLICK_NONE;
    assert(!visual_click_next_stage(&c,2,2,42,100,200,1.12,.5,1120));
    c.stage=VISUAL_CLICK_FIRST_UP;
    assert(visual_click_origin_age(&c,1139));
    assert(!visual_click_origin_age(&c,1140));
    assert(visual_click_hold_in_deadline(1000,1139));
    assert(!visual_click_hold_in_deadline(1000,1140));
    assert(!visual_click_hold_in_deadline(1000,999));
    assert(visual_click_outside_bounds(2100,100,3,74,2018,1233));
    assert(!visual_click_outside_bounds(100,100,3,74,2018,1233));
    assert(!visual_click_outside_bounds(2025,100,3,74,2018,1233));
    assert(visual_click_outside_bounds(2026,100,3,74,2018,1233));
    assert(!visual_click_outside_bounds(NAN,100,3,74,2018,1233));
    puts("PASS observed binder pattern, HOME/unknown negatives, independent caps,"
         " saturation/deadline, nine-bit reorder, exact paired-click and outside-canvas guards.");
    return 0;
}
'''
out.mkdir(mode=0o700)
src = out / "policy-test.c"
exe = out / "policy-test"
src.write_text(test)
subprocess.run(["/usr/bin/cc", "-std=c11", "-Wall", "-Wextra", "-Werror", str(src), "-lm", "-o", str(exe)], check=True)
subprocess.run([str(exe)], check=True)
print("PASS ordered 61-patch source list; ordinary build default-off; isolated tile/continuity gates; no GUI.")
