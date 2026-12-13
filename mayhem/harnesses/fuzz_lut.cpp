// Fuzz LUT::readFile (src/lib/files/LUT): it picks a parser from the file extension
// (the list ReadLUT.cpp dispatches on), then resamples the
// result. The first input byte selects the extension; the rest is the file content.
#include "tempfile.h"
#include <LUT/ReadLUT.h>
#include <exception>

static const char* kExts[] = {"rv3dlut", "rvchlut", "cube", "a3d", "mga", "vf",
                              "3dl",     "csp",     "cub",  "txt", "lt",  "shakelt"};

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 1)
        return -1;
    std::string ext = kExts[data[0] % (sizeof(kExts) / sizeof(kExts[0]))];
    std::string path = writeTemp(data + 1, size - 1, ext);
    if (path.empty())
        return 0;
    try
    {
        LUT::LUTData lut;
        LUT::readFile(path, lut);
    }
    catch (const std::exception&)
    {
        // readers report malformed files by throwing
    }
    unlink(path.c_str());
    return 0;
}
