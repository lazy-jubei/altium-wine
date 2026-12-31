#include <stdbool.h>
#include <stddef.h>
#include <errno.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#ifdef MOCK
static int t, a, calls;
static int mock_sysctl(const char *name,void *out,size_t *len,void *in,size_t ilen) {
  (void)in;(void)ilen;++calls;
  int val=!strcmp(name,"sysctl.proc_translated")?t:a;
  if(val==-1){errno=ENOENT;return -1;}
  if(val==-2){errno=EPERM;return -1;}
  if(val==-3){*len=1;return 0;}
  if(val==-4){*len=8;return 0;}
  *(int*)out=val;*len=sizeof(int);return 0;
}
#define sysctlbyname mock_sysctl
#endif
/* Shutdown-lag mitigation is native Intel macOS only. An unavailable
 * capability OID (ENOENT) is normal on native Intel; every other error,
 * unexpected value/size, or positive ARM/translation report disables it. */
#if defined(__APPLE__) && defined(__x86_64__)
static bool absent_or_zero_sysctl( const char *name )
{
    int value = -1;
    size_t size = sizeof(value);

    if (sysctlbyname( name, &value, &size, NULL, 0 ) == -1) return errno == ENOENT;
    return size == sizeof(value) && value == 0;
}
#endif

static bool native_intel_mapping_host(void)
{
#if defined(__APPLE__) && defined(__x86_64__)
    static int native = -1;

    if (native == -1)
        native = absent_or_zero_sysctl( "sysctl.proc_translated" ) &&
                 absent_or_zero_sysctl( "hw.optional.arm64" );
    return native;
#else
    return false;
#endif
}


int main(int argc,char **argv) {
#ifdef MOCK
 assert(argc==4);t=atoi(argv[1]);a=atoi(argv[2]);bool expect=atoi(argv[3]);
 assert(native_intel_mapping_host()==expect);int n=calls;
 t=a=1;assert(native_intel_mapping_host()==expect && calls==n);
#else
 assert(argc==2);
 printf("native Intel policy=%d\n",native_intel_mapping_host());
 assert(native_intel_mapping_host()==(bool)atoi(argv[1]));
#endif
}
