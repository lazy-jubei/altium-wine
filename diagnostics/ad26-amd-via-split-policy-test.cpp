#include "amd_depth_transition_policy.h"
#include <cassert>
using namespace dxvk::addepth;
int main(){
  assert(eligible(0x1002,0x73bf,true)); assert(!eligible(0x1002,0x73bf,false));assert(!eligible(0x1002,0x73be,true));assert(!eligible(0x106b,0x73bf,true));
  History a,b; auto w=DrawRole::TestedWrite,o=DrawRole::DisabledOverlay,u=DrawRole::Unsafe;
  a.commit(1,2,o);assert(!a.before(1,2,true,w,true));a.commit(1,2,w);a.commit(1,2,o);
  assert(!b.before(1,2,true,w,true)); assert(!a.before(1,2,true,w,false));assert(a.before(1,2,true,w,true));
  a.reset();assert(!a.before(1,2,true,w,true));
  a.commit(1,2,w);a.commit(1,2,o);assert(!a.before(1,2,false,w,true));assert(!a.before(1,2,true,w,true));
  a.commit(1,2,w);a.commit(1,2,o);a.bind(3,2);assert(!a.before(3,2,true,w,true));
  a.commit(1,2,w);a.commit(1,2,o);a.commit(1,2,u);assert(!a.before(1,2,true,w,true));
  for(int i=0;i<200;++i){a.commit(1,2,w);a.commit(1,2,o);assert(a.before(1,2,true,w,true));a.reset();}
}
