#include "ad_via_semantic_policy.h"
#include <cassert>
#include <iostream>
using namespace adviasem;
int main(){using F=Family;using P=Phase;
 auto p=P::Start;auto add=[&](F f){assert(!ready(p,f));p=advance(p,f);assert(p!=P::Idle);};
 add(F::BackgroundA);add(F::BackgroundB);add(F::FailedGs);add(F::FailedGs);add(F::Depth3);
 for(int i=0;i<389;i++)add(i%2?F::Depth1:F::Depth2);
 add(F::Overlay4);add(F::Depth2);add(F::Depth1);add(F::Overlay4);add(F::Depth3);add(F::Depth2);add(F::Depth3);add(F::Overlay5);add(F::Overlay5);add(F::Depth2);add(F::Overlay4);for(int i=0;i<24;i++)add(F::Overlay4);
 assert(ready(p,F::Depth2));assert(!ready(p,F::Depth1)&&!ready(p,F::Overlay4));
 assert(advance(p,F::Depth2)==P::Idle);assert(advance(P::Idle,F::Depth2)==P::Idle);
 assert(advance(P::EarlyOverlay,F::Overlay5)==P::Idle);assert(advance(P::SecondOverlay,F::Depth2)==P::Idle);
 assert(advance(P::MainDepth,F::Unknown)==P::Idle);assert(advance(P::TargetOverlay,F::Unknown)==P::Idle);
 assert(advance(P::Start,F::Depth2)==P::Idle);assert(advance(P::BackgroundB,F::FailedGs)==P::BackgroundB);
 assert(advance(P::LateDepth,F::FailedGs)==P::Idle);assert(!ready(P::EarlyOverlay,F::Depth2));assert(!ready(P::SecondOverlay,F::Depth2));assert(!ready(P::AfterDistinctDepth,F::Depth2));
 assert(carryEarly(P::BackgroundB,false,true,true,true));assert(!carryEarly(P::BackgroundB,true,true,true,true));assert(!carryEarly(P::BackgroundB,false,false,true,true));assert(!carryEarly(P::BackgroundB,false,true,false,true));assert(!carryEarly(P::BackgroundB,false,true,true,false));assert(!carryEarly(P::MainDepth,false,true,true,true));assert(resumeEarly(P::BackgroundB,true,true,true,true));assert(!resumeEarly(P::BackgroundB,false,true,true,true));assert(!resumeEarly(P::BackgroundB,true,false,true,true));assert(!resumeEarly(P::BackgroundB,true,true,false,true));assert(!resumeEarly(P::BackgroundB,true,true,true,false));assert(topologyAllowed(F::Depth1,2));assert(topologyAllowed(F::Depth1,3));assert(!topologyAllowed(F::Depth2,2));assert(!topologyAllowed(F::Overlay4,2));assert(!topologyAllowed(F::Unknown,2));assert(!topologyAllowed(F::Depth1,1));assert(adapterEligible(true,true,0x1002,0x73bf,14,10400));assert(!adapterEligible(false,true,0x1002,0x73bf,14,10400));assert(!adapterEligible(true,false,0x1002,0x73bf,14,10400));assert(!adapterEligible(true,true,0x1002,0x73bf,14,10401));assert(!adapterEligible(true,true,0x1002,0x73be,14,10400));assert(!adapterEligible(true,true,0x1002,0x73bf,13,10400));std::cout<<"semantic sequence, repetitions, wrong phases, reset/refusal passed\n";
}
