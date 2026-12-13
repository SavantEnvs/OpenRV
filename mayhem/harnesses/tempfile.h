// Write the fuzz input to a scratch file under $TMPDIR (default /tmp) with a given
// extension: the LUT/CDL readers take a path and dispatch on its extension.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

static std::string writeTemp(const uint8_t* data, size_t size, const std::string& ext)
{
    const char* dir = getenv("TMPDIR");
    std::string tmpl = std::string(dir && *dir ? dir : "/tmp") + "/rvfuzzXXXXXX." + ext;
    int fd = mkstemps(&tmpl[0], (int)ext.size() + 1);
    if (fd < 0)
        return std::string();
    size_t off = 0;
    while (off < size)
    {
        ssize_t n = write(fd, data + off, size - off);
        if (n <= 0)
            break;
        off += (size_t)n;
    }
    close(fd);
    return tmpl;
}
