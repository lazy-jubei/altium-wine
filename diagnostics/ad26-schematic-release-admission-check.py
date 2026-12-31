#!/usr/bin/env python3
"""Exact extracted native release admission and launcher policy; no GUI."""
import argparse, subprocess
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__)
p.add_argument("--source",required=True,type=Path);p.add_argument("--out",required=True,type=Path)
a=p.parse_args();repo=Path(__file__).resolve().parents[1];source=a.source.resolve(strict=True);out=a.out.resolve()
if out.exists() or out==repo or repo in out.parents or out==source or source in out.parents or (Path.home()/"AltiumWine") in out.parents:
    raise SystemExit("Use a new separate review output directory.")
out.mkdir(parents=True)
d=source/'dlls/winemac.drv'
c=(d/'cocoa_window.m').read_text();m=(d/'macdrv_main.c').read_text();w=(d/'window.c').read_text()
def extract(t,begin,end):
    start=t.index(begin);return t[start:t.index(end,start)]
admit=extract(c,"static unsigned int visual_continuity_take_token","bool macdrv_visual_continuity_pattern_log")
intel=extract(m,"static bool ad26_release_native_intel(void)","\n#endif\n\nint topmost_float")
guard=extract(c,'    if (visual_continuity_release_process && !strncmp(event, "visual-", 7)','    clock_gettime(CLOCK_REALTIME, &time);')
assert 'if (!request || now < request || now - request >= 140)' in c
assert 'pattern ? macdrv_visual_continuity_admit() : 0' in w
assert 'if (release_profile && !release_ready) tile_enabled = combined_review = false;' in m
f=out/'admit.c';f.write_text('''#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#define VISUAL_CONTINUITY_REQUEST_LIMIT 32u
#define CGRectZero 0
static unsigned int visual_continuity_requests;
static bool visual_continuity_release_process, handoff_client_process;
static bool marker;
static bool handoff_layer_ready(void) {return marker;}
static int cap_logs;
static void macdrv_handoff_trace(const char *event,void*a,void*b,void*c,int d,const char*reason,int value,int aux) { cap_logs++; }
'''+admit+'''
static void gated_log(const char *event,int *logs) {
'''+guard+'''
 ++*logs;
}
int main(void) {
    marker=false; handoff_client_process=false;
    assert(!macdrv_visual_continuity_ready());assert(!macdrv_visual_continuity_admit());
    visual_continuity_release_process=true;
    for (int i=1;i<=80;i++) {
       int logs=0;
       assert(macdrv_visual_continuity_ready());
       assert(macdrv_visual_continuity_admit()==(i<=32?i:33));
       gated_log("visual-continuity-release",&logs);
       assert(logs==(i<=32));
    }
    assert(cap_logs==1);
    visual_continuity_release_process=false; visual_continuity_requests=0;cap_logs=0;
    marker=true;handoff_client_process=true;
    for(int i=1;i<=32;i++) assert(macdrv_visual_continuity_admit()==i);
    assert(!macdrv_visual_continuity_admit());assert(cap_logs==1);
}
''')
subprocess.run(["/usr/bin/clang",str(f),"-o",str(out/"admit")],check=True)
subprocess.run([str(out/"admit")],check=True)
f=out/'intel.c';f.write_text('''#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <assert.h>
static int arm=0,translated=0,armerr=0,transerr=0,badsize=0,vendorerr=0;
static const char *cpu="GenuineIntel";
static int sysctlbyname(const char *name,void *dst,size_t *size,void*n,size_t s) {
 if (!strcmp(name,"machdep.cpu.vendor")) {
   if (vendorerr) return -1;
   *size=strlen(cpu)+1; memcpy(dst,cpu,*size); return 0;
 }
 int err=!strcmp(name,"hw.optional.arm64")?armerr:transerr;
 if(err) {errno=err;return -1;}
 *(int*)dst=!strcmp(name,"hw.optional.arm64")?arm:translated; *size=badsize?1:sizeof(int);return 0;
}
'''+intel+'''
int main(void) {
 assert(ad26_release_native_intel());
 arm=1;assert(!ad26_release_native_intel());arm=0;
 translated=1;assert(!ad26_release_native_intel());translated=0;
 armerr=ENOENT;transerr=ENOENT;assert(ad26_release_native_intel());
 armerr=EPERM;assert(!ad26_release_native_intel());armerr=0;
 transerr=EPERM;assert(!ad26_release_native_intel());transerr=0;
 badsize=1;assert(!ad26_release_native_intel());badsize=0;
 cpu="AuthenticAMD";assert(!ad26_release_native_intel());cpu="GenuineIntel";
 vendorerr=1;assert(!ad26_release_native_intel());
}
''')
subprocess.run(["/usr/bin/clang",str(f),"-o",str(out/"intel")],check=True)
subprocess.run([str(out/"intel")],check=True)
script='''set -eu
. "$1"
set -- 1 x86_64 "" "" GenuineIntel dxvk 0 0 "$AD26_SCHEMATIC_PROFILE_SHA256" "$AD26_SCHEMATIC_WINEMAC_SHA256"
ad26_schematic_profile_allowed "$@"
for n in 1 2 3 4 5 6 7 8 9 10; do
    args=("$@"); args[$((n-1))]=unknown
    if ad26_schematic_profile_allowed "${args[@]}"; then exit 1; fi
done
deny() { if ad26_schematic_profile_allowed "$@"; then exit 1; fi; }
deny 0 x86_64 "" "" GenuineIntel dxvk 0 0 "$AD26_SCHEMATIC_PROFILE_SHA256" "$AD26_SCHEMATIC_WINEMAC_SHA256"
deny 1 arm64 1 0 GenuineIntel dxvk 0 0 "$AD26_SCHEMATIC_PROFILE_SHA256" "$AD26_SCHEMATIC_WINEMAC_SHA256"
deny 1 x86_64 1 1 GenuineIntel dxvk 0 0 "$AD26_SCHEMATIC_PROFILE_SHA256" "$AD26_SCHEMATIC_WINEMAC_SHA256"
deny 1 x86_64 "" "" GenuineIntel dxmt 0 0 "$AD26_SCHEMATIC_PROFILE_SHA256" "$AD26_SCHEMATIC_WINEMAC_SHA256"
export AD26_GDI_TILE=1 AD26_VISUAL_BINDER_CONTINUITY=1 AD26_TILE_CONTINUITY_COEXISTENCE=1 AD26_VISUAL_CONTINUITY_RELEASE_PROFILE=bad
AD26_SCHEMATIC_IMPROVEMENTS=0 ad26_schematic_profile_configure /missing
[ -z "${AD26_GDI_TILE:-}${AD26_VISUAL_BINDER_CONTINUITY:-}${AD26_TILE_CONTINUITY_COEXISTENCE:-}${AD26_VISUAL_CONTINUITY_RELEASE_PROFILE:-}" ]
'''
subprocess.run(["/bin/bash","-c",script,"test",str(repo/"tools/ad26-schematic-profile.sh")],check=True)
print("PASS 80 ongoing release admissions with no trace marker, first32-only visual logging, unchanged QA cap; exact native and launcher off/unknown/arm/Rosetta/renderer/hash guards.")
