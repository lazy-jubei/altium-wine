#include <assert.h>
#include <stdio.h>
#include "ad26_popup_policy.h"
int main(void)
{
    struct ad26_popup_presentation p={0};
    // Three exact runtime class names map to the menu role; style and direct owner gate identical.
    assert(ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000000,8,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    assert(ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x96000000,8,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    assert(ad26_popup_matches(1,1,1,1,1,1,0,0,1,0x84000000,0x80008,0x86000000,8,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(ad26_popup_matches(1,1,1,1,1,1,0,0,1,0x94000000,0x80008,0x96000000,8,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    for (int n=0;n<8;n++)
    {
        bool a[8]={1,1,1,1,1,1,0,1};a[n]=!a[n];
        assert(!ad26_popup_matches(a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7],0,
            0x86000000,8,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    }
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000000,8,0,0,AD26_POPUP_UNKNOWN,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000000,8,0,0,AD26_POPUP_MENU,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000000,8,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_UNKNOWN));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000001,8,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,1,0,0x86000000,0x80008,0,0,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,0,0,0x94000000,0x80008,0x96000000,8,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,0,1,0x94000000,0x80008,0x86000001,8,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,0,1,0x94000000,0x80008,0x96000000,0x80008,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(!ad26_popup_matches(1,1,1,1,1,1,0,0,1,0x94000000,8,0x96000000,8,AD26_POPUP_SHADOW,AD26_POPUP_MENU,AD26_POPUP_DOCUMENT));
    assert(ad26_popup_foreground(1,1,123,123));
    assert(!ad26_popup_foreground(1,1,456,123));
    assert(!ad26_popup_foreground(0,1,123,123));
    assert(!ad26_popup_foreground(1,0,123,123));
    assert(!ad26_popup_foreground(1,1,0,123));
    assert(!ad26_popup_foreground(1,1,0,0));
    assert(!ad26_popup_foreground(1,1,-1,-1));
    assert(ad26_popup_transition(&p,false,false,1,false)==AD26_POPUP_UNCHANGED);
    assert(ad26_popup_requested_alpha(&p,.42)==.42);
    assert(!ad26_popup_requested_ignores(&p,false));
    assert(ad26_popup_transition(&p,true,true,.42,false)==AD26_POPUP_UNCHANGED);
    assert(ad26_popup_transition(&p,true,false,.42,false)==AD26_POPUP_SUPPRESS);
    assert(p.suppressed && p.requested_alpha==.42 && !p.requested_ignores_mouse);
    assert(ad26_popup_transition(&p,true,false,0,true)==AD26_POPUP_UNCHANGED);
    assert(p.requested_alpha==.42 && !p.requested_ignores_mouse);
    assert(ad26_popup_requested_alpha(&p,.25)==0);
    assert(ad26_popup_requested_ignores(&p,false));
    assert(ad26_popup_transition(&p,true,true,0,true)==AD26_POPUP_RESTORE);
    assert(!p.suppressed && p.requested_alpha==.25 && !p.requested_ignores_mouse);
    assert(ad26_popup_transition(&p,true,true,.25,false)==AD26_POPUP_UNCHANGED);
    assert(ad26_popup_transition(&p,true,false,0,true)==AD26_POPUP_SUPPRESS);
    assert(p.requested_alpha==0 && p.requested_ignores_mouse);
    assert(ad26_popup_requested_alpha(&p,.8)==0);
    assert(ad26_popup_requested_ignores(&p,true));
    assert(ad26_popup_transition(&p,false,false,0,true)==AD26_POPUP_RESTORE);
    assert(!p.suppressed && p.requested_alpha==.8 && p.requested_ignores_mouse);
    assert(ad26_popup_transition(&p,false,false,.8,true)==AD26_POPUP_UNCHANGED);
    assert(ad26_popup_requested_alpha(&p,1)==1);
    assert(!ad26_popup_requested_ignores(&p,false));
    puts("PASS exact observed styles/roles, foreground PID mismatch/refusals, suppression/update/restore/declassification");
}
