// Stand-in for nedmalloc.h (src/pub/nedmalloc, a git submodule absent from the fork's tree).
// stl_ext/replace_alloc.h routes TWK_ALLOCATE* through nedmalloc on PLATFORM_LINUX; mapping it
// onto the system allocator lets ASan intercept those allocations (a custom allocator would hide
// heap overflows in frame buffers from it).
#pragma once
#include <malloc.h>
#include <stdlib.h>
#define nedmalloc(n) malloc(n)
#define nedcalloc(n, s) calloc(n, s)
#define nedrealloc(p, n) realloc(p, n)
#define nedmemalign(a, n) memalign(a, n)
#define nedfree(p) free(p)
