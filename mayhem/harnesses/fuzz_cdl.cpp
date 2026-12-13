// Fuzz CDL::readCDL (src/lib/files/CDL): ASC CDL colour-correction XML (.cdl/.cc/.ccc).
// The first input byte selects the extension; the rest is the file content.
#include "tempfile.h"
#include <CDL/cdl_utils.h>
#include <exception>

static const char* kExts[] = {"cdl", "cc", "ccc"};

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    if (size < 1)
        return -1;
    std::string ext = kExts[data[0] % 3];
    std::string path = writeTemp(data + 1, size - 1, ext);
    if (path.empty())
        return 0;
    try
    {
        if (CDL::isCDLFile(path))
            CDL::readCDL(path);
    }
    catch (const std::exception&)
    {
        // malformed XML / values are reported by throwing
    }
    unlink(path.c_str());
    return 0;
}
