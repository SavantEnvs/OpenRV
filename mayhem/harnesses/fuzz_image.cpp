// Fuzz one of RV's in-house image readers (src/lib/image/IO<fmt>) through the public
// TwkFB::FrameBufferIO interface the player uses: getImageInfo(path) then readImages(path).
// build.sh compiles this once per reader with -DIO_HEADER/-DIO_CLASS/-DIO_EXT.
#include "tempfile.h"
#include <TwkFB/FrameBuffer.h>
#include <TwkFB/IO.h>
#include IO_HEADER
#include <exception>
#include <set>

// Several readers (e.g. IOrla::getImageInfo/readImage on a short header) throw without
// fclose()ing the FILE* they opened. In a persistent fuzzer that leaks one fd + stdio
// buffer per input until fopen() fails for every input and coverage freezes (0 edges in
// Mayhem). build.sh links these targets with -Wl,--wrap=fopen,--wrap=fclose so the
// harness can close whatever the reader left open after each input.
static std::set<FILE*> g_open;
extern "C" FILE* __real_fopen(const char*, const char*);
extern "C" int __real_fclose(FILE*);
extern "C" FILE* __wrap_fopen(const char* p, const char* m)
{
    FILE* f = __real_fopen(p, m);
    if (f)
        g_open.insert(f);
    return f;
}
extern "C" int __wrap_fclose(FILE* f)
{
    g_open.erase(f);
    return __real_fclose(f);
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::string path = writeTemp(data, size, IO_EXT);
    if (path.empty())
        return 0;
    IO_CLASS io;
    TwkFB::FrameBufferIO::FrameBufferVector fbs;
    try
    {
        TwkFB::FBInfo info;
        io.getImageInfo(path, info);
        io.readImages(fbs, path, TwkFB::FrameBufferIO::ReadRequest());
    }
    catch (const std::exception&)
    {
        // readers report malformed files by throwing
    }
    for (auto* fb : fbs)
        delete fb;
    for (FILE* f : g_open)
        __real_fclose(f);
    g_open.clear();
    unlink(path.c_str());
    return 0;
}
